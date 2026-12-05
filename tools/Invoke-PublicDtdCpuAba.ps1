. (Join-Path $PSScriptRoot 'Measure-PublicDtdCpu.ps1')
. (Join-Path $PSScriptRoot 'Observe-PublicDtdViewport.ps1')
. (Join-Path $PSScriptRoot 'Observe-OwnedPlanarViewport.ps1')

function Invoke-PublicDtdCpuAba {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][Diagnostics.Process]$Editor,
        [Parameter(Mandatory)][IntPtr]$Window,
        [Parameter(Mandatory)][string]$Motion,
        [ValidateRange(8,20)][int]$Seconds=12,
        [Threading.EventWaitHandle]$DrawGateArm,
        [hashtable]$DrawGateParity
    )
    if (!$env:RUNNER_TEMP -or !$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
        throw 'Requires the hosted Windows smoke-test runner.'
    }
    if (!('DtdCpuWindow' -as [type])) {
        Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class DtdCpuWindow {
  private delegate bool EnumProc(IntPtr h, IntPtr data);
  [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc callback, IntPtr data);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder text, int size);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder text, int size);
  [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr h, EnumProc callback, IntPtr data);
  [DllImport("user32.dll")] private static extern int GetDlgCtrlID(IntPtr h);
  [DllImport("user32.dll")] private static extern IntPtr GetParent(IntPtr h);
  [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr h);
  [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW", CharSet=CharSet.Unicode)] private static extern IntPtr ReadText(IntPtr h, uint msg, UIntPtr w, [Out] StringBuilder text, uint flags, uint ms, out UIntPtr result);
  [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr h, uint command);
  [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW", CharSet=CharSet.Unicode)] private static extern IntPtr SendText(IntPtr h, uint msg, IntPtr w, string l, uint flags, uint ms, out IntPtr result);
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] private static extern IntPtr GetDlgItem(IntPtr h, int id);
  [DllImport("user32.dll")] private static extern IntPtr GetMenu(IntPtr window);
  [DllImport("user32.dll")] private static extern uint GetMenuState(IntPtr menu, uint id, uint flags);
  [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW")] private static extern IntPtr SendMessageTimeout(IntPtr h, uint msg, UIntPtr w, IntPtr l, uint flags, uint ms, out UIntPtr result);
  [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  private static UIntPtr Send(IntPtr h, uint msg, uint w) {
    UIntPtr result;
    if (h == IntPtr.Zero || SendMessageTimeout(h, msg, new UIntPtr(w), IntPtr.Zero, 0x22, 1500, out result) == IntPtr.Zero)
      throw new InvalidOperationException("Timed out reading or setting the editor control.");
    return result;
  }
  public static uint EditorThread(IntPtr h, uint pid) {
    uint owner;
    uint tid=GetWindowThreadProcessId(h, out owner);
    if (tid == 0 || owner != pid || !IsWindowVisible(h))
      throw new InvalidOperationException("The original editor window is no longer visible.");
    return tid;
  }
  public static bool PlayState(IntPtr h) {
    ulong value=Send(GetDlgItem(h, 408), 0xF0, 0).ToUInt64();
    if (value > 1) throw new InvalidOperationException("Invalid play checkbox state.");
    return value == 1;
  }
  public static void SetPlayState(IntPtr h, bool play) {
    if (PlayState(h) == play) return;
    IntPtr button=GetDlgItem(h, 408);
    Send(button, 0xF1, play ? 1u : 0u);
    if (!PostMessage(h, 0x0111, new IntPtr(408), button))
      throw new InvalidOperationException("Could not dispatch the play checkbox.");
  }
  public static void ToggleMme(IntPtr h) {
    if (!PostMessage(h, 0x0111, new IntPtr(40006), IntPtr.Zero))
      throw new InvalidOperationException("Could not dispatch the native MME command.");
  }
  public static void OpenMotionPicker(IntPtr h) {
    if (!PostMessage(h, 0x0111, new IntPtr(209), IntPtr.Zero))
      throw new InvalidOperationException("Could not invoke the native Load Motion command.");
  }
  public static IntPtr FindMotionPicker(IntPtr editor, uint pid) {
    IntPtr picker=IntPtr.Zero;
    EnumWindows((h, unused) => {
      uint owner;
      GetWindowThreadProcessId(h, out owner);
      if (owner != pid || !IsWindowVisible(h) || GetWindow(h, 4) != editor) return true;
      var kind=new StringBuilder(32);
      var title=new StringBuilder(128);
      GetClassName(h, kind, kind.Capacity);
      GetWindowText(h, title, title.Capacity);
      if (kind.ToString() != "#32770" ||
          (title.ToString() != "load motion data" &&
           title.ToString() != "\u30E2\u30FC\u30B7\u30E7\u30F3\u30C7\u30FC\u30BF\u8AAD\u8FBC")) return true;
      picker=h;
      return false;
    }, IntPtr.Zero);
    return picker;
  }
  public static void SubmitMotionPicker(IntPtr editor, uint pid, IntPtr picker, string path) {
    if (picker == IntPtr.Zero || FindMotionPicker(editor, pid) != picker)
      throw new InvalidOperationException("The owned motion picker changed before input.");
    IntPtr edit=IntPtr.Zero, namedEdit=IntPtr.Zero;
    int edits=0, namedEdits=0;
    var controls=new StringBuilder();
    EnumChildWindows(picker, (h, unused) => {
      uint owner;
      GetWindowThreadProcessId(h, out owner);
      if (owner != pid || !IsWindowVisible(h) || !IsWindowEnabled(h)) return true;
      var cls=new StringBuilder(64);
      GetClassName(h, cls, cls.Capacity);
      int id=GetDlgCtrlID(h);
      // Inspect only native class names and control IDs, never UI text or paths.
      if (controls.Length < 400) controls.AppendFormat("{0}:{1:x} ", cls, id);
      if (!String.Equals(cls.ToString(), "Edit", StringComparison.OrdinalIgnoreCase)) return true;
      ++edits;
      edit=h;
      // Classic edt1 or an Edit below the Explorer filename combo (cmb13).
      bool named=id == 0x480;
      for (IntPtr parent=GetParent(h); parent!=IntPtr.Zero && parent!=picker; parent=GetParent(parent)) {
        if (GetDlgCtrlID(parent) == 0x47c) { named=true; break; }
      }
      if (named) { ++namedEdits; namedEdit=h; }
      return true;
    }, IntPtr.Zero);
    if (namedEdits == 1) edit=namedEdit;
    else if (namedEdits != 0 || edits != 1) edit=IntPtr.Zero;
    IntPtr ok=GetDlgItem(picker, 1);
    uint okOwner=0;
    if (ok != IntPtr.Zero) GetWindowThreadProcessId(ok, out okOwner);
    if (ok == IntPtr.Zero || okOwner != pid || edit == IntPtr.Zero)
      throw new InvalidOperationException("Could not identify unique filename input and Open button. Controls: " + controls);
    IntPtr result;
    if (SendText(edit, 12, IntPtr.Zero, path, 0x22, 1500, out result) == IntPtr.Zero || result == IntPtr.Zero)
      throw new InvalidOperationException("The native filename input rejected WM_SETTEXT.");
    var echoed=new StringBuilder(path.Length + 2);
    UIntPtr length;
    if (ReadText(edit, 13, new UIntPtr((uint)echoed.Capacity), echoed, 0x22, 1500, out length) == IntPtr.Zero ||
        length.ToUInt64() != (ulong)path.Length || !String.Equals(path, echoed.ToString(), StringComparison.Ordinal))
      throw new InvalidOperationException("The native filename input did not echo the fixture path.");
    if (FindMotionPicker(editor, pid) != picker || !IsWindowEnabled(ok) ||
        !PostMessage(picker, 0x0111, new IntPtr(1), ok))
      throw new InvalidOperationException("Could not confirm the native motion picker.");
  }
  public static bool MenuChecked(IntPtr h, uint id, uint fallback) {
    IntPtr menu=GetMenu(h);
    if (menu == IntPtr.Zero) throw new InvalidOperationException("Editor menu unavailable.");
    uint state=GetMenuState(menu, id, 0);
    if (state == UInt32.MaxValue && fallback != 0) state=GetMenuState(menu, fallback, 0);
    if (state == UInt32.MaxValue) throw new InvalidOperationException("Expected effect or mode menu was not found.");
    return (state & 8) != 0;
  }
}
'@
    }
    $tid = [DtdCpuWindow]::EditorThread($Window,[uint32]$Editor.Id)
    $motionItem = Get-Item -LiteralPath $Motion
    $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if ($motionItem -isnot [IO.FileInfo] -or $motionItem.Name -cne 'shared-loop.vmd' -or
        $motionItem.Length -ne 407 -or $motionItem.LinkType -or
        !$motionItem.FullName.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Expected the generated VMD fixture under the disposable runner directory.'
    }
    $read = {
        if ([DtdCpuWindow]::EditorThread($Window,[uint32]$Editor.Id) -ne $tid) {
            throw 'Editor changed during the measurement.'
        }
        if ($DrawGateArm) {
            $r=[DtdPublicWindow+R]::new()
            if (![DtdPublicWindow]::GetClientRect($Window,[ref]$r) -or $r.Right-$r.Left -lt 640 -or $r.Bottom-$r.Top -lt 420) {
                throw 'Cannot confirm owned editor layout.'
            }
            # The raw native playback cursor is validated by the sealed gate tape,
            # and not by post-treatment screen capture in the timed phase.
            $view=[pscustomobject]@{Layout="$($r.Left),$($r.Top),$($r.Right),$($r.Bottom)"}
        } else {
            $view=Read-PublicDtdViewport -Window $Window
        }
        [pscustomobject]@{
            Playing=[DtdCpuWindow]::PlayState($Window)
            NormalMode=![DtdCpuWindow]::MenuChecked($Window,299,0)
            MmeEnabled=[DtdCpuWindow]::MenuChecked($Window,40006,40020)
            CursorProxy=$view.CursorProxy
            Layout=$view.Layout
        }
    }
    $before = & $read
    if (!$before.NormalMode -or $before.Playing) {
        throw 'Requires the owned model loaded in a stopped editor, normal mode.'
    }
    if ($before.MmeEnabled) {
        [DtdCpuWindow]::ToggleMme($Window)
        Start-Sleep -Milliseconds 800
        $check = & $read
        if ($check.MmeEnabled -or !$check.NormalMode -or $check.Playing) {
            throw 'Could not confirm MME off without changing normal mode.'
        }
    }
    [DtdCpuWindow]::OpenMotionPicker($Window)
    $pickerWait=[Diagnostics.Stopwatch]::StartNew()
    do {
        Start-Sleep -Milliseconds 150
        $null=[DtdCpuWindow]::EditorThread($Window,[uint32]$Editor.Id)
        $picker=[DtdCpuWindow]::FindMotionPicker($Window,[uint32]$Editor.Id)
    } while ($picker -eq [IntPtr]::Zero -and $pickerWait.Elapsed.TotalSeconds -lt 10)
    if ($picker -eq [IntPtr]::Zero) { throw 'The owned motion picker was not found.' }
    Write-Host 'Found the motion picker owned by the test editor.'
    [DtdCpuWindow]::SubmitMotionPicker($Window,[uint32]$Editor.Id,$picker,$motionItem.FullName)
    $pickerWait.Restart()
    do {
        Start-Sleep -Milliseconds 150
        $picker=[DtdCpuWindow]::FindMotionPicker($Window,[uint32]$Editor.Id)
    } while ($picker -ne [IntPtr]::Zero -and $pickerWait.Elapsed.TotalSeconds -lt 10)
    if ($picker -ne [IntPtr]::Zero) { throw 'The motion picker did not close or a motion error dialog appeared.' }
    if ($DrawGateArm) {
        $armState=& $read
        if ($armState.Playing -or !$armState.NormalMode -or $armState.MmeEnabled -or $null -eq $DrawGateParity) {
            throw 'Could not prepare stopped, normal, MME-off planar parity check.'
        }
        $DrawGateParity.pre=@(Read-OwnedStablePlanarViewport -Window $Window)
        $DrawGateParity.arm_before=[Diagnostics.Stopwatch]::GetTimestamp()
        if (!$DrawGateArm.Set()) { throw 'Could not arm owned planar probe.' }
        $DrawGateParity.arm_after=[Diagnostics.Stopwatch]::GetTimestamp()
        Start-Sleep -Milliseconds 450
        $DrawGateParity.post=@(Read-OwnedStablePlanarViewport -Window $Window)
        $finalState=& $read
        if ($finalState.Playing -or !$finalState.NormalMode -or $finalState.MmeEnabled -or
            $finalState.Layout -cne $armState.Layout -or
            $DrawGateParity.pre[0].hash -cne $DrawGateParity.post[0].hash) {
            throw 'Stationary central viewport RGB changed in separately armed planar diagnostic.'
        }
    }
    try {
        foreach ($phase in 'ray-off-play-a','ray-off-stopped','ray-off-play-b') {
            $null=[DtdCpuWindow]::EditorThread($Window,[uint32]$Editor.Id)
            [DtdCpuWindow]::SetPlayState($Window,($phase -ne 'ray-off-stopped'))
            Start-Sleep -Seconds 1
            Measure-PublicDtdCpu -Editor $Editor -EditorThread $tid -ReadState $read -Label $phase -Seconds $Seconds -DrawGateObservation:([bool]$DrawGateArm)
        }
    } finally {
        try {
            $null=[DtdCpuWindow]::EditorThread($Window,[uint32]$Editor.Id)
            [DtdCpuWindow]::SetPlayState($Window,$false)
        } catch {
            Write-Verbose 'The original editor was unavailable during play-state cleanup.'
        }
    }
}
