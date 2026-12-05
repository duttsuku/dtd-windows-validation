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
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32.dll")] static extern uint GetMenuState(IntPtr m,uint id,uint flags);
 [DllImport("user32.dll",EntryPoint="GetWindowLongW")] static extern int Style(IntPtr h,int n);
 [DllImport("user32.dll",EntryPoint="PostMessageW")] static extern bool Post(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder value,int cap);
 [DllImport("user32.dll")] static extern short GetAsyncKeyState(int v);
 [DllImport("user32.dll",SetLastError=true)] static extern uint SendInput(uint n,Input[] i,int size);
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
 if ((Get-FileHash -LiteralPath $Exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $ExeSha256 -or
     (Get-FileHash -LiteralPath $Fixture -Algorithm SHA256).Hash.ToLowerInvariant() -cne $FixtureSha256) {throw 'owned-input-sha'}
 $p=[uint32]$Editor.Id
 $generation=$Editor.StartTime.ToUniversalTime().ToFileTimeUtc()
 $tape=Join-Path $case 'reset-observer.private'
 if ($tape.Length -ge 260) {throw 'tape-path-length'}
 function Assert-Owned {
    $Editor.Refresh()
    if ($Editor.HasExited -or $Editor.StartTime.ToUniversalTime().ToFileTimeUtc() -ne $generation -or
        -not [string]::Equals($Editor.Path,$Exe,[StringComparison]::OrdinalIgnoreCase) -or
        -not [DtdOwnedResetInput]::Owned($Window,$p,$UiTid)) {throw 'owned-editor-lost'}
 }
 function Wait-Owned($Probe,[int]$Limit=10000) {
    $sw=[Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $Limit) {
        Assert-Owned
        $v=& $Probe
        if ($v) {return $v}
        Start-Sleep -Milliseconds 55
    }
    throw 'exclusive-transition-not-observed'
 }
 function Check-TapePhase([int]$Phase) {
    if (!(Test-Path -LiteralPath $tape -PathType Leaf)) {return $false}
    $prefix='^\d+ '+$Phase+' \d+ '+$p+' '+$UiTid+' '
    $log=@(Get-Content -LiteralPath $tape -ErrorAction Stop | Where-Object {$_ -cmatch $prefix})
    $joined=$log -join [char]10
    if ($joined -cmatch '(?m)\breset_result [89a-f][0-9a-f]{7} ') {throw 'real-reset-failed-hold'}
    $mode=if ($Phase -eq 1) {0} else {1}
    return ($joined -cmatch ("(?m)\bswapchain_mode 00000000 "+$mode+" 1$") -and
            $joined -cmatch '(?m)\bpresent_result 00000000 ')
 }
 function Read-Pair($Label) {
    $a=@()
    foreach ($n in 1,2) {
        Assert-Owned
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
 Assert-Owned
 $before=@(Read-Pair 'before')
 if (-not [DtdOwnedResetInput]::Enter($Window,$p,$UiTid)) {throw 'owned-menu-290-not-posted'}
 $null=Wait-Owned { [DtdOwnedResetInput]::Full($Window,$p,$UiTid) -and (Check-TapePhase 1) }
 $fullscreenQpc=[Diagnostics.Stopwatch]::GetTimestamp()
 if (-not [DtdOwnedResetInput]::EscapeDown($Window,$p,$UiTid)) {throw 'owned-viewport-escape-cannot-be-guaranteed'}
 try {
    $null=Wait-Owned { [DtdOwnedResetInput]::Normal($Window,$p,$UiTid) } 700
 } finally {
    if (-not [DtdOwnedResetInput]::ReleaseEscape()) {throw 'owned-escape-release'}
 }
 $null=Wait-Owned { [DtdOwnedResetInput]::Normal($Window,$p,$UiTid) -and (Check-TapePhase 2) }
 $after=@(Read-Pair 'after')
 $manifest=@{pid=$p;tid=$UiTid;process_created=$generation;frame=$Frame;exe_sha256=$ExeSha256;
             fixture_sha256=$FixtureSha256;fullscreen_observed=$true;fullscreen_qpc=$fullscreenQpc;before=$before;after=$after}
 $m=[IO.File]::Open((Join-Path $case 'manifest.private.json'),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
 try {
    $bytes=[Text.Encoding]::UTF8.GetBytes(($manifest | ConvertTo-Json -Depth 7 -Compress))
    $m.Write($bytes,0,$bytes.Length)
 } finally {$m.Dispose()}
}
