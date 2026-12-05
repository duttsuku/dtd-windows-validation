#requires -Version 7.2
# Dot-source only on an explicitly isolated disposable Windows desktop.
if (-not ('DtdOwnedResetInput' -as [type])) {
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class DtdOwnedResetInput {
 [StructLayout(LayoutKind.Sequential)] struct GUITHREADINFO { public uint cbSize,flags; public IntPtr active,focus,capture,menuOwner,moveSize,caret; public int l,t,r,b; }
 [StructLayout(LayoutKind.Sequential)] struct Mouse { public int dx,dy; public uint data,flags,time; public UIntPtr extra; }
 [StructLayout(LayoutKind.Sequential)] struct Key { public ushort vk,scan; public uint flags,time; public UIntPtr extra; }
 [StructLayout(LayoutKind.Explicit)] struct InputData { [FieldOffset(0)] public Mouse mouse; [FieldOffset(0)] public Key key; }
 [StructLayout(LayoutKind.Sequential)] struct Input { public uint type; public InputData data; }
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint t, ref GUITHREADINFO i);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32.dll")] static extern uint GetMenuState(IntPtr m,uint id,uint flags);
 [DllImport("user32.dll",EntryPoint="GetWindowLongW")] static extern int Style(IntPtr h,int n);
 [DllImport("user32.dll",EntryPoint="PostMessageW")] static extern bool Post(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder value,int cap);
 [DllImport("user32.dll")] static extern short GetAsyncKeyState(int v);
 [DllImport("user32.dll",SetLastError=true)] static extern uint SendInput(uint n,Input[] i,int size);
 public static string MonitorIdentity(IntPtr w,uint pid,uint tid) {
  if(w==IntPtr.Zero || !IsWindow(w))return "hwnd_not_window";
  uint actualPid;
  uint actualTid=GetWindowThreadProcessId(w,out actualPid);
  if(actualTid==0 || actualTid!=tid || actualPid!=pid)return "hwnd_owner_changed";
  var b=new StringBuilder(96);
  if(GetClassName(w,b,b.Capacity)<=0)return "hwnd_class_unreadable";
  if(b.ToString()!="Polygon Movie Maker")return "hwnd_class_changed";
  if(!IsWindowVisible(w))return "hwnd_hidden";
  if(!IsWindowEnabled(w))return "hwnd_disabled";
  return "identity_ready";
 }
 public static bool Owned(IntPtr w,uint pid,uint tid) {
  uint p; var t=GetWindowThreadProcessId(w,out p);var b=new StringBuilder(96);
  return w!=IntPtr.Zero && t==tid && p==pid && t!=0 && IsWindowVisible(w) &&
   IsWindowEnabled(w) && GetClassName(w,b,b.Capacity)>0 && b.ToString()=="Polygon Movie Maker";
 }
 public static bool Focus(IntPtr w,uint p,uint t) {
  if (!Owned(w,p,t) || GetForegroundWindow()!=w) return false;
  var g=new GUITHREADINFO();g.cbSize=(uint)Marshal.SizeOf(typeof(GUITHREADINFO));
  return GetGUIThreadInfo(t,ref g) && g.active==w && g.focus==w &&
         g.capture==IntPtr.Zero && g.menuOwner==IntPtr.Zero && g.moveSize==IntPtr.Zero;
 }
 public static bool Full(IntPtr w,uint p,uint t) {
  return Owned(w,p,t) && GetMenu(w)==IntPtr.Zero && (unchecked((uint)Style(w,-16))&0x80000000u)!=0;
 }
 public static bool Normal(IntPtr w,uint p,uint t) {
  if(!Owned(w,p,t))return false;
  var menu=GetMenu(w);uint flags=GetMenuState(menu,290,0);
  return menu!=IntPtr.Zero && flags!=uint.MaxValue && (flags&3)==0;
 }
 public static bool Enter(IntPtr w,uint p,uint t) {
  return Focus(w,p,t)&&Normal(w,p,t)&&Post(w,0x111,(IntPtr)290,IntPtr.Zero);
 }
 static bool Escape(bool up) {
  var i=new Input();i.type=1;i.data.key.vk=27;i.data.key.flags=up?2u:0u;
  return SendInput(1,new Input[]{i},Marshal.SizeOf(typeof(Input)))==1;
 }
 public static bool EscapeDown(IntPtr w,uint p,uint t) {
  if(!Full(w,p,t)||!Focus(w,p,t))return false;
  foreach(int key in new[]{27,0x10,0x11,0x12,0x5b,0x5c})
   if((GetAsyncKeyState(key)&0x8000)!=0)return false;
  return Escape(false);
 }
 public static bool ReleaseEscape(){ return Escape(true); }
}
'@
}
function Invoke-DtdOwnedFullscreenObserver {
 [CmdletBinding()]
 param(
  [Parameter(Mandatory)][Diagnostics.Process]$Editor,
  [Parameter(Mandatory)][IntPtr]$Window,
  [Parameter(Mandatory)][uint32]$UiTid,
  [Parameter(Mandatory)][string]$OwnedCase,
  [Parameter(Mandatory)][string]$Exe,
  [Parameter(Mandatory)][string]$Fixture,
  [Parameter(Mandatory)][string]$ExeSha256,
  [Parameter(Mandatory)][string]$FixtureSha256,
  [Parameter(Mandatory)][int]$Frame,
  [Parameter(Mandatory)][scriptblock]$ReadPresentBoundRaster
 )
 if (!$IsWindows -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_ACTIONS -cne 'true' -or
     !$env:RUNNER_TEMP -or $env:DTD_OWNED_ISOLATED_DESKTOP -cne '1' -or $Frame -lt 0) {
    throw 'exclusive-test-requires-disposable-isolated-desktop'
 }
 $base=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 $case=[IO.Path]::GetFullPath($OwnedCase)
 $dir=Get-Item -LiteralPath $case
 if (-not $case.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -or $dir -isnot [IO.DirectoryInfo] -or
     @(Get-ChildItem -LiteralPath $case -Force).Count -ne 0) {throw 'fresh-owned-case-required'}
 for ($it=$dir; $null -ne $it; $it=$it.Parent) {
    if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'owned-case-reparse'}
 }
 $Exe=(Get-Item -LiteralPath $Exe).FullName
 $Fixture=(Get-Item -LiteralPath $Fixture).FullName
 foreach($f in @($Exe,$Fixture)) {
    $v=Get-Item -LiteralPath $f
    if ($v -isnot [IO.FileInfo] -or $v.LinkType -or -not $f.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)) {throw 'invalid-owned-witness-input'}
 }
 $heldPe=[IO.File]::Open($Exe,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
 try {
 if ((Get-FileHash -LiteralPath $Exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $ExeSha256 -or
     (Get-FileHash -LiteralPath $Fixture -Algorithm SHA256).Hash.ToLowerInvariant() -cne $FixtureSha256) {throw 'owned-input-sha'}
 $p=[uint32]$Editor.Id
 $generation=$Editor.StartTime.ToUniversalTime().ToFileTimeUtc()
 $tape=Join-Path $case 'reset-observer.private'
 if ($tape.Length -ge 260) {throw 'tape-path-length'}
 $monitor=@{stage='windowed_baseline';visibility='identity_ready';hiddenSeen=$false;disabledSeen=$false}
 function Native-SafeRoute {
    $out=[Collections.Generic.List[string]]::new()
    try {
        $item=Get-Item -LiteralPath $tape -ErrorAction Stop
        if($item -isnot [IO.FileInfo] -or $item.LinkType -or $item.Length -gt 16384){return $out.ToArray()}
        $shared=[IO.File]::Open($tape,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
        try {
            $buf=[byte[]]::new(16385)
            $n=$shared.Read($buf,0,$buf.Length)
            if($n -gt 16384){return $out.ToArray()}
            $txt=[Text.Encoding]::ASCII.GetString($buf,0,$n)
        } finally {$shared.Dispose()}
        $route='^[0-9]+ ([12]) [0-9]+ '+$p+' '+$UiTid+' ([a-z_0-9]+) ([a-f0-9]{8}) [0-9]+ [0-9]+$'
        foreach($line in $txt.Split([char]10)) {
            $m=[regex]::Match($line.TrimEnd([char]13),$route)
            if(!$m.Success){continue}
            $phase=$m.Groups[1].Value
            $evt=$m.Groups[2].Value
            $ok=$m.Groups[3].Value -ceq '00000000'
            $k=switch -CaseSensitive ($evt) {
                'enter_menu_290' {'menu_290_reached'}
                'exit_viewport_escape' {'native_escape_reached'}
                'reset_call' {'reset_called'}
                'reset_result' {if($ok){'reset_d3d_ok'}else{'reset_not_d3d_ok'}}
                'swapchain_mode' {if($ok){'swapchain_query_d3d_ok'}else{'swapchain_query_not_d3d_ok'}}
                'present_result' {if($ok){'present_d3d_ok'}else{'present_not_d3d_ok'}}
            }
            if($k) {
                $token='phase_'+$phase+'_'+$k
                if(!$out.Contains($token) -and $out.Count -lt 16){$out.Add($token)}
            }
        }
    } catch {}
    return $out.ToArray()
 }
 function Stop-Monitor([string]$Reason,[string]$ExitHex='') {
    $safe=@{reason=$Reason;stage=$monitor.stage;stock_events=@(Native-SafeRoute);
            temporary_hidden=$monitor.hiddenSeen;temporary_disabled=$monitor.disabledSeen}
    if($ExitHex -cmatch '^[0-9a-f]{8}$'){$safe.process_exit_hex=$ExitHex}
    Write-Host ($safe | ConvertTo-Json -Depth 4 -Compress)
    throw ('owned_'+$monitor.stage+'_'+$Reason)
 }
 function Assert-Owned([switch]$Passive) {
    try {
        $Editor.Refresh()
        $exited=$Editor.HasExited
        if(!$exited) {
            $currentGeneration=$Editor.StartTime.ToUniversalTime().ToFileTimeUtc()
            $currentExe=$Editor.Path
        }
    } catch {
        $exited=$false
        try {$exited=$Editor.HasExited} catch {}
        if(!$exited){Stop-Monitor 'process_readback_unavailable'}
    }
    if($exited){
        $hex=''
        try {$hex=$Editor.ExitCode.ToString('x8',[Globalization.CultureInfo]::InvariantCulture)} catch {}
        Stop-Monitor 'process_exited' $hex
    }
    if($currentGeneration -ne $generation -or $Editor.Id -ne $p){Stop-Monitor 'process_generation_changed'}
    if([string]::IsNullOrWhiteSpace($currentExe)){Stop-Monitor 'process_image_unreadable'}
    if(-not [string]::Equals($currentExe,$Exe,[StringComparison]::OrdinalIgnoreCase)){Stop-Monitor 'process_image_changed'}
    $windowState=[DtdOwnedResetInput]::MonitorIdentity($Window,$p,$UiTid)
    $monitor.visibility=$windowState
    if($windowState -ceq 'identity_ready'){return $true}
    if($Passive -and $windowState -cin @('hwnd_hidden','hwnd_disabled')) {
        if($windowState -ceq 'hwnd_hidden'){$monitor.hiddenSeen=$true}else{$monitor.disabledSeen=$true}
        return $false
    }
    Stop-Monitor $windowState
 }
 function Wait-Owned($Probe,[int]$Limit=10000,[switch]$Passive) {
    $sw=[Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $Limit) {
        if(Assert-Owned -Passive:$Passive) {
            $v=& $Probe
            if($v){return $v}
        }
        Start-Sleep -Milliseconds 55
    }
    Stop-Monitor ('timeout_'+$monitor.visibility)
 }
 function Check-TapePhase([int]$Phase) {
    if (!(Test-Path -LiteralPath $tape -PathType Leaf)) {return $false}
    try {$lines=@(Get-Content -LiteralPath $tape -ErrorAction Stop)} catch [System.IO.IOException] {return $false}
    if ($lines.Count -lt 1 -or $lines.Count -gt 127){return $false}
    $want=if($Phase -eq 1){0}else{1}
    $marker=if($Phase -eq 1){'enter_menu_290'}else{'exit_viewport_escape'}
    $previous=0L;$sequence=0L;$marked=$false;$inReset=$false
    $same=$false;$mode=$false;$called=$false;$ok=$false;$chain=$false;$paint=$false;$present=$false
    foreach($line in $lines) {
      if($line -cnotmatch '^(\d+) ([12]) (\d+) (\d+) (\d+) ([a-z0-9_]+) ([a-f0-9]{8}) (\d+) (\d+)$'){return $false}
      $sequence++
      if([long]$Matches[1] -ne $sequence -or [uint64]$Matches[4] -ne $p -or [uint64]$Matches[5] -ne $UiTid -or
         [long]$Matches[3] -le 0 -or [long]$Matches[3] -lt $previous){return $false}
      $previous=[long]$Matches[3]
      if([int]$Matches[2] -ne $Phase){continue}
      $what=$Matches[6];$success=$Matches[7] -ceq '00000000';$x=[uint64]$Matches[8];$y=[uint64]$Matches[9]
      if(!$marked) {
         if($what -cne $marker){return $false}
         $marked=$true;continue
      }
      switch -CaseSensitive ($what) {
        'reset_enter' {
          if($inReset){return $false}
          $inReset=$true;$same=$false;$mode=$false;$called=$false;$ok=$false;$chain=$false;$paint=$false;$present=$false
        }
        'route_identity' { $same=$inReset -and !$called -and $success -and $x -eq 1 -and $y -eq 1 }
        'reset_mode' { $mode=$inReset -and $same -and !$called -and $success -and $x -eq $want }
        'reset_call' { $called=$inReset -and $mode -and $same -and $success }
        'reset_result' {
          if(!$success){Stop-Monitor 'real_reset_failed_hold'}
          $ok=$inReset -and $called
        }
        'swapchain_mode' { $chain=$inReset -and $ok -and $success -and $x -eq $want -and $y -eq 1 }
        'refresh_viewport' { $paint=$inReset -and $chain -and $success;$inReset=$false }
        'present_result' { $present=!$inReset -and $paint -and $success }
      }
    }
    return ($marked -and !$inReset -and $present)
 }
 function Read-Pair($Label) {
    $a=@()
    foreach ($n in 1,2) {
        $null=Assert-Owned
        if (-not [DtdOwnedResetInput]::Normal($Window,$p,$UiTid)) {throw 'baseline-capture-not-windowed'}
        # Callback must bind actual fresh Present at held frame and actual render viewport origin/dims,
        # provide same-scene digest from native held state, and return packed 24-bit private bytes.
        $s=& $ReadPresentBoundRaster $Editor $Window $Frame $UiTid
        if ($null -eq $s -or $s.Bytes -isnot [byte[]] -or $s.ProcessCreated -ne $generation -or
            $s.Tid -ne $UiTid -or $s.Frame -ne $Frame -or $s.Paused -cne $true -or $s.Viewport.Count -ne 4 -or
            $s.SceneStateSha256 -cnotmatch '^[a-f0-9]{64}$') {throw 'unqualified-native-frame-witness'}
        $dest=Join-Path $case ($Label+$n+'.rgb.private')
        $out=[IO.File]::Open($dest,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {$out.Write($s.Bytes,0,$s.Bytes.Length)} finally {$out.Dispose()}
        $a+=@{process_created=$generation;tid=$UiTid;frame=$Frame;paused=$true;qpc=$s.Qpc;viewport=@($s.Viewport);scene_state=$s.SceneStateSha256}
    }
    return $a
 }
 # Parent binds DTD_OWNED_FULLSCREEN_RESET_TAPE exactly to $tape in fresh child.
 $null=Assert-Owned
 $before=@(Read-Pair 'before')
 $monitor.stage='menu_290_enter'
 if (-not [DtdOwnedResetInput]::Enter($Window,$p,$UiTid)) {throw 'owned-menu-290-not-posted'}
 $monitor.stage='exclusive_present'
 $null=Wait-Owned { [DtdOwnedResetInput]::Full($Window,$p,$UiTid) -and (Check-TapePhase 1) } -Passive
 $null=Assert-Owned
 $fullscreenQpc=[Diagnostics.Stopwatch]::GetTimestamp()
 $monitor.stage='escape_admission'
 if (-not [DtdOwnedResetInput]::EscapeDown($Window,$p,$UiTid)) {throw 'owned-viewport-escape-cannot-be-guaranteed'}
 try {
    $monitor.stage='escape_restore_visibility'
    $null=Wait-Owned { [DtdOwnedResetInput]::Normal($Window,$p,$UiTid) } 700 -Passive
 } finally {
    if (-not [DtdOwnedResetInput]::ReleaseEscape()) {throw 'owned-escape-release'}
 }
 $monitor.stage='restored_present'
 $null=Wait-Owned { [DtdOwnedResetInput]::Normal($Window,$p,$UiTid) -and (Check-TapePhase 2) } -Passive
 $monitor.stage='restored_capture'
 $after=@(Read-Pair 'after')
 $manifest=@{pid=$p;tid=$UiTid;process_created=$generation;frame=$Frame;exe_sha256=$ExeSha256;
             monitor_saw_hidden=$monitor.hiddenSeen;monitor_saw_disabled=$monitor.disabledSeen;
             fixture_sha256=$FixtureSha256;fullscreen_observed=$true;fullscreen_qpc=$fullscreenQpc;before=$before;after=$after}
 $m=[IO.File]::Open((Join-Path $case 'manifest.private.json'),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
 try {
    $bytes=[Text.Encoding]::UTF8.GetBytes(($manifest | ConvertTo-Json -Depth 7 -Compress))
    $m.Write($bytes,0,$bytes.Length)
 } finally {$m.Dispose()}
 } finally {$heldPe.Dispose()}
}
