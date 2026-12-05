. (Join-Path $PSScriptRoot 'Measure-PublicDtdCpu.ps1')
. (Join-Path $PSScriptRoot 'Observe-PublicDtdViewport.ps1')

function Invoke-PublicDtdCpuAba {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][Diagnostics.Process]$Editor,
        [Parameter(Mandatory)][IntPtr]$Window,
        [Parameter(Mandatory)][string]$Motion,
        [ValidateRange(8,20)][int]$Seconds=12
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
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string windowClass, string title);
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
  public static void SubmitMotionPicker(IntPtr picker, string path) {
    IntPtr edit=GetDlgItem(picker, 0x480);
    if (edit == IntPtr.Zero) {
      IntPtr combo=GetDlgItem(picker, 0x47c);
      if (combo != IntPtr.Zero) edit=FindWindowEx(combo, IntPtr.Zero, "Edit", null);
    }
    IntPtr ok=GetDlgItem(picker, 1);
    IntPtr result;
    if (ok == IntPtr.Zero || edit == IntPtr.Zero ||
        SendText(edit, 12, IntPtr.Zero, path, 0x22, 1500, out result) == IntPtr.Zero || result == IntPtr.Zero)
      throw new InvalidOperationException("The native motion picker did not accept the known fixture.");
    if (!PostMessage(picker, 0x0111, new IntPtr(1), ok))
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
        $view=Read-PublicDtdViewport -Window $Window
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
    } while (!$picker -and $pickerWait.Elapsed.TotalSeconds -lt 10)
    if (!$picker) { throw 'The owned motion picker was not found.' }
    [DtdCpuWindow]::SubmitMotionPicker($picker,$motionItem.FullName)
    $pickerWait.Restart()
    do {
        Start-Sleep -Milliseconds 150
        $picker=[DtdCpuWindow]::FindMotionPicker($Window,[uint32]$Editor.Id)
    } while ($picker -and $pickerWait.Elapsed.TotalSeconds -lt 10)
    if ($picker) { throw 'The motion picker did not close.' }
    try {
        foreach ($phase in 'ray-off-play-a','ray-off-stopped','ray-off-play-b') {
            $null=[DtdCpuWindow]::EditorThread($Window,[uint32]$Editor.Id)
            [DtdCpuWindow]::SetPlayState($Window,($phase -ne 'ray-off-stopped'))
            Start-Sleep -Seconds 1
            Measure-PublicDtdCpu -Editor $Editor -EditorThread $tid -ReadState $read -Label $phase -Seconds $Seconds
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
