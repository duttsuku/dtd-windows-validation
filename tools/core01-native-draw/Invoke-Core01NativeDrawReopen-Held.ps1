#requires -Version 7.2
# HELD: reviewed hosted Windows validation only. Do not dot-source or auto-dispatch.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OwnedRoot,[Parameter(Mandatory)][string]$Exe,
      [Parameter(Mandatory)][string]$ExeSha256)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false # local: inspect reducer exit status explicitly
Set-StrictMode -Version Latest
if (!$IsWindows -or ![Environment]::Is64BitProcess -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    $env:DTD_CORE01_HELD_NATIVE_DRAW -cne 'approved' -or !$env:RUNNER_TEMP -or $MyInvocation.InvocationName -eq '.') {
  throw 'core01_hosted_review_required'
}
$parent=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')
$root=[IO.Path]::GetFullPath($OwnedRoot).TrimEnd('\')
if (!$root.StartsWith($parent+'\',[StringComparison]::OrdinalIgnoreCase) -or
    $root -cnotmatch '^[A-Za-z]:\\[\x20-\x7e]+\\core01-native-pair-[0-9a-f]{32}$' -or
    $ExeSha256 -cnotmatch '^[0-9a-f]{64}$') { throw 'core01_runner_scope' }
function Assert-Owned([string]$Path,[bool]$Directory) {
  $pathFull=[IO.Path]::GetFullPath($Path)
  if ($pathFull.Length -ge 239 -or !($pathFull -eq $root -or
      $pathFull.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase))) { throw 'core01_path_escape' }
  $item=Get-Item -LiteralPath $pathFull -Force
  if ($item.PSIsContainer -ne $Directory) { throw 'core01_path_type' }
  for($q=$item; $null -ne $q; $q=($q | ForEach-Object {if($_ -is [IO.FileInfo]){$_.Directory}else{$_.Parent}})) {
    if ($q.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'core01_reparse' }
  }
}
function Get-Sha([string]$Path) {
  (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Get-ClosedSha([string]$Path,[long]$Minimum,[long]$Maximum) {
  Assert-Owned $Path $false
  $s=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
  try {
    if ($s.Length -lt $Minimum -or $s.Length -gt $Maximum) { throw 'core01_output_bounds' }
    $sha=[Security.Cryptography.SHA256]::Create()
    try { [Convert]::ToHexString($sha.ComputeHash($s)).ToLowerInvariant() } finally {$sha.Dispose()}
  } finally {$s.Dispose()}
}
function Assert-Absent([string]$Path) {
  # Enumerate instead of Test-Path so a broken reparse entry is still rejected.
  $p=[IO.Path]::GetDirectoryName($Path)
  Assert-Owned $p $true
  if (Get-ChildItem -Force -LiteralPath $p | Where-Object Name -eq ([IO.Path]::GetFileName($Path))) {
    throw 'core01_target_not_fresh'
  }
}

Assert-Owned $root $true
$Exe=[IO.Path]::GetFullPath($Exe)
Assert-Owned $Exe $false
if (!(Split-Path -Parent $Exe).StartsWith((Join-Path $root 'app')+'\',[StringComparison]::OrdinalIgnoreCase) -and
    (Split-Path -Parent $Exe) -ine (Join-Path $root 'app')) { throw 'core01_exact_install' }
$model=Join-Path $root 'model/UvColorProbe.pmx'
$fx=Join-Path $root 'effect/UvColorProbe.fx'
$project=Join-Path $root 'project/positive.pmm'
$emm=Join-Path $root 'project/positive.emm'
$negative=Join-Path $root 'control/positive.pmm'
$negativeEmm=Join-Path $root 'control/positive.emm'
$renders=Join-Path $root 'renders'
$adjacent=[IO.Path]::ChangeExtension($model,'.fx')
$seal=Join-Path $root 'native-reopen-draw-proof.json'
foreach($dir in 'project','control','renders'){
  $d=Join-Path $root $dir
  Assert-Owned $d $true
  if(Get-ChildItem -Force -LiteralPath $d | Select-Object -First 1){throw 'core01_contaminated_lane'}
}
foreach($p in $adjacent,$seal){Assert-Absent $p}
# Do not inherit any previously armed diagnostics, reduced pipeline switches, or fixture traces.
if (Get-ChildItem Env: | Where-Object { $_.Name -like 'DTD_*' -and $_.Name -cne 'DTD_CORE01_HELD_NATIVE_DRAW' }) {
  throw 'core01_inherited_dtd_switch'
}
foreach($type in 'Core01OwnedNative','DtdCpuWindow','DtdPublicWindow','DtdMultiVmdUiFrame41','UvColorNative','Core01ReadOnlyMenu','Core01ProcessImage'){
  if($type -as [type]){throw 'core01_unfresh_powershell'}
}

$inputPins=@{}
$inputPins[$Exe]=$ExeSha256
$inputPins[$model]='5d586c951e75c80fde661719efaf75ac139323cfcf5cc44664f291e41ca619c9'
$inputPins[$fx]='cd493888d161240b91bcdf0c5840f5fde5979ebc95c50e6d5a941594b6452852'
$helperPins=[ordered]@{
  'dtd-core01-owned-save-route.ps1'='259c674e9924d833554432dfcaf19a968088965f17df9f009dec92e4ef02fc82'
  'DtdCpuWindow.owned-vmd.cs'='1f9d774152993fcb15628323bf441da74916224f815a94b9b3e56c244fdeb871'
  'DtdPublicWindow.multi.cs'='14a4110c22d6f26415da3fa7021dc1d88d8c1d7b4cda64a2ab11a3b5f8bbf39a'
  'DtdMultiVmdUi.Frame41.cs'='02531bf930ed2ba0e9aecd067088b21c2b8d6b7321ee9d710166228c2d20c7dd'
  'UvColorNative.cs'='b1c5c8a052db645ea60e28d4aef180dee1705a254417c5d3a47ec80626e92665'
  'core01-picker.ps1'='eed37932e60ee0308438b6398eb45dcba08046eb173d402b433e2aa8d0295638'
  'core01-native-reducer.py'='45dc4e224d8c8455103e10adac13b6c0bc9b96cfa8b04d09597675107f398949'
}
foreach($n in $helperPins.Keys){$inputPins[(Join-Path $PSScriptRoot $n)]=$helperPins[$n]}
$heldStreams=[Collections.Generic.List[IO.FileStream]]::new()
$generations=[Collections.Generic.HashSet[string]]::new()
$closedPm='';$closedEm=''
try {
  foreach($p in $inputPins.Keys){
    Assert-Owned $p $false
    $heldStreams.Add([IO.File]::Open($p,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
    if ((Get-Sha $p) -cne $inputPins[$p]) {throw 'core01_input_pin'}
  }
  . (Join-Path $PSScriptRoot 'dtd-core01-owned-save-route.ps1')
  foreach($n in 'DtdCpuWindow.owned-vmd.cs','DtdPublicWindow.multi.cs','DtdMultiVmdUi.Frame41.cs','UvColorNative.cs'){
    Add-Type -Path (Join-Path $PSScriptRoot $n)
  }
  . (Join-Path $PSScriptRoot 'core01-picker.ps1')
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Core01ProcessImage {
 [DllImport("kernel32", ExactSpelling=true, CharSet=CharSet.Unicode)]
 static extern bool QueryFullProcessImageNameW(Microsoft.Win32.SafeHandles.SafeProcessHandle p,uint f,
     System.Text.StringBuilder b,ref uint n);
 [DllImport("kernel32", ExactSpelling=true)]
 static extern uint GetProcessId(Microsoft.Win32.SafeHandles.SafeProcessHandle p);
 public static bool Matches(Microsoft.Win32.SafeHandles.SafeProcessHandle p,uint pid,string exe) {
   if(p==null||p.IsInvalid||p.IsClosed||GetProcessId(p)!=pid) return false;
   var b=new System.Text.StringBuilder(32768);uint n=(uint)b.Capacity;
   return QueryFullProcessImageNameW(p,0,b,ref n)&&n>0&&n<32768&&
       String.Equals(b.ToString(),exe,StringComparison.OrdinalIgnoreCase);
 }
}
public static class Core01ReadOnlyMenu {
 [DllImport("user32")] static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32")] static extern int GetMenuItemCount(IntPtr h);
 [DllImport("user32")] static extern IntPtr GetSubMenu(IntPtr h,int index);
 [DllImport("user32")] static extern uint GetMenuItemID(IntPtr h,int index);
 [DllImport("user32")] static extern uint GetMenuState(IntPtr h,uint index,uint flag);
 static void Scan(IntPtr m,int depth,ref int found,ref bool active) {
   int count=GetMenuItemCount(m);
   if(depth>8 || count<0 || count>256) throw new InvalidOperationException("core01_unbounded_menu");
   for(int j=0;j<count;j++) {
     IntPtr sub=GetSubMenu(m,j);
     if(sub!=IntPtr.Zero) { Scan(sub,depth+1,ref found,ref active); continue; }
     if(GetMenuItemID(m,j)!=40022) continue;
     found++;
     uint state=GetMenuState(m,(uint)j,0x400);
     active=state!=uint.MaxValue && (state&11u)==8u;
   }
 }
 public static bool Checked(IntPtr editor) {
   var menu=GetMenu(editor);
   if(menu==IntPtr.Zero) return false;
   int found=0;bool active=false;
   Scan(menu,0,ref found,ref active);
   return found==1&&active;
 }
}
'@

  $py=(Get-Command -Name python -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
  function Invoke-Phase([ValidateSet('save','positive','negative')][string]$Phase) {
    if ((Get-Sha $Exe) -cne $ExeSha256) {throw 'core01_exe_pin'}
    Assert-Absent $adjacent
    $App=$null;$birth=0
    $nonce=$null;$receipt=$null
    if($Phase -ne 'save'){
      $nonce=[guid]::NewGuid().ToString('N')
      $receipt=Join-Path $renders ("native-"+$nonce+".json")
      Assert-Absent $receipt
    }
    try {
      # No expected label or sidecar outcome enters either child.
      try {
        if($nonce){
          $env:DTD_CORE01_REOPEN_ROOT=$root
          $env:DTD_CORE01_REOPEN_NONCE=$nonce
        }
        $App=Start-Process -FilePath $Exe -WorkingDirectory (Split-Path -Parent $Exe) -PassThru
      } finally {
        [Environment]::SetEnvironmentVariable('DTD_CORE01_REOPEN_ROOT',$null,'Process')
        [Environment]::SetEnvironmentVariable('DTD_CORE01_REOPEN_NONCE',$null,'Process')
      }
      $birth=$App.StartTime.ToFileTimeUtc()
      [uint32]$id=$App.Id
      if(!$generations.Add("$id/$birth")){throw 'core01_reused_process'}
      $watch=[Diagnostics.Stopwatch]::StartNew()
      $sound=$false;$focused=$false;$h=[IntPtr]::Zero;[uint32]$thread=0
      do {
        $App.Refresh()
        if($App.HasExited -or $App.StartTime.ToFileTimeUtc() -ne $birth -or
           ![Core01ProcessImage]::Matches($App.SafeHandle,$id,$Exe)){throw 'core01_startup_actor'}
        if(!$sound){$sound=[DtdPublicWindow]::AcknowledgeNoAudio($id)}
        $h=[DtdPublicWindow]::FindEditor($id)
        if($h -ne [IntPtr]::Zero){
          $thread=[Core01OwnedNative]::Thread($h,$id)
          if($thread -and !$focused){
            $null=[DtdPublicWindow]::ShowWindowAsync($h,9)
            $null=[DtdPublicWindow]::SetForegroundWindow($h)
            $focused=$true
          }
          if($thread -and [DtdMultiVmdUiFrame41]::EditorForeground($h) -and
             [DtdMultiVmdUiFrame41]::NoOwnedModal($h,$id)){break}
        }
        Start-Sleep -Milliseconds 30
      } while($watch.ElapsedMilliseconds -lt 12000)
      function Verify-Actor {
        $App.Refresh()
        if($App.HasExited -or $App.StartTime.ToFileTimeUtc() -ne $birth -or ![Core01ProcessImage]::Matches($App.SafeHandle,$id,$Exe) -or
           !$thread -or [DtdPublicWindow]::FindEditor($id) -ne $h -or
           [Core01OwnedNative]::Thread($h,$id) -ne $thread -or ![DtdMultiVmdUiFrame41]::EditorForeground($h) -or
           ![DtdMultiVmdUiFrame41]::NoOwnedModal($h,$id) -or [DtdCpuWindow]::PlayState($h)){
          throw 'core01_actor_changed'
        }
      }
      Verify-Actor
      $ui=[UvColorNative]::new($h,$id)
      if($Phase -eq 'save'){
        if(![Core01ReadOnlyMenu]::Checked($h)){throw 'core01_autosave_not_already_checked'}
        if(![DtdPublicWindow]::OpenModelPicker($h,$id)){throw 'core01_model_command'}
        $picker=[IntPtr]::Zero;$watch.Restart()
        do{
          $App.Refresh();if($App.HasExited -or $App.StartTime.ToFileTimeUtc() -ne $birth){throw 'core01_picker_actor'}
          $picker=[DtdPublicWindow]::FindModelPicker($h,$id)
          if($picker -ne [IntPtr]::Zero -and [DtdMultiVmdUiFrame41]::PickerForeground($picker,$h,$id)){break}
          Start-Sleep -Milliseconds 30
        }while($watch.ElapsedMilliseconds -lt 6000)
        if($picker -eq [IntPtr]::Zero -or ![DtdMultiVmdUiFrame41]::PickerForeground($picker,$h,$id)){throw 'core01_model_picker'}
        [DtdPublicWindow]::SubmitModelPicker($h,$id,$picker,$model)
        $ok=$false;$watch.Restart()
        do{
          $App.Refresh();if($App.HasExited -or $App.StartTime.ToFileTimeUtc() -ne $birth){throw 'core01_model_actor'}
          if(!$ok){$ok=[DtdPublicWindow]::ConfirmFixtureDialog($id,'Source-owned diagnostic only')}
          if($ok -and [DtdMultiVmdUiFrame41]::EditorForeground($h) -and
             [DtdMultiVmdUiFrame41]::NoOwnedModal($h,$id)){break}
          Start-Sleep -Milliseconds 30
        }while($watch.ElapsedMilliseconds -lt 10000)
        if(!$ok){throw 'core01_fixture_info_not_seen'}
        Verify-Actor
        $ui.Model()
        $ui.Map($fx,$false)
        Verify-Actor
        if(![Core01ReadOnlyMenu]::Checked($h)){throw 'core01_autosave_changed'}
        Invoke-OwnedCore01FreshProjectPicker -App $App -Editor $h -Thread $thread -OwnedRoot $root -Project $project -Save
        $watch.Restart()
        $pair=$null
        do {
          Verify-Actor
          if((Test-Path -LiteralPath $project -PathType Leaf) -and (Test-Path -LiteralPath $emm -PathType Leaf)){
            try {$pair=@((Get-ClosedSha $project 128 16777216),(Get-ClosedSha $emm 20 32768));break}
            catch [IO.IOException] {}
          }
          Start-Sleep -Milliseconds 50
        }while($watch.ElapsedMilliseconds -lt 12000)
        if(!$pair){throw 'core01_no_auto_pair_before_close'}
      }else{
        $target=if($Phase -eq 'positive'){$project}else{$negative}
        if($Phase -eq 'negative'){Assert-Absent $negativeEmm}
        Invoke-OwnedCore01FreshProjectPicker -App $App -Editor $h -Thread $thread -OwnedRoot $root -Project $target
        Verify-Actor
        $watch.Restart()
        $receiptHash=$null
        do {
          Verify-Actor
          if(Test-Path -LiteralPath $receipt -PathType Leaf){
            try {$receiptHash=Get-ClosedSha $receipt 32 4096;break} catch [IO.IOException] {}
          }
          Start-Sleep -Milliseconds 40
        } while($watch.ElapsedMilliseconds -lt 12000)
        if(!$receiptHash){throw "core01_native_draw_receipt_missing/$Phase"}
      }

      Verify-Actor
      if(![DtdPublicWindow]::PostPoseClose($h,$id)){throw 'core01_graceful_close_not_posted'}
      # No Save/discard confirmation is posted: an unexpected modal is a HOLD.
      if(!$App.WaitForExit(12000) -or $App.ExitCode -ne 0){throw 'core01_no_graceful_exit'}
      if($Phase -eq 'save'){
        if((Get-ClosedSha $project 128 16777216) -cne $pair[0] -or
           (Get-ClosedSha $emm 20 32768) -cne $pair[1]){throw 'core01_pair_changed_during_close'}
        return $pair
      }
      if((Get-ClosedSha $receipt 32 4096) -cne $receiptHash){throw 'core01_native_receipt_changed_during_close'}
      return [pscustomobject]@{Nonce=$nonce;Pid=$id;Tid=$thread;Birth=$birth;Path=$receipt;Sha=$receiptHash}
    } catch {
      # Pass through the original ErrorRecord unchanged; log only fixed phase/type/line, not a path or raw exception.
      $failure=$_
      try {
        $logLine=if($null -ne $failure.InvocationInfo){$failure.InvocationInfo.ScriptLineNumber}else{0}
        Write-Host ('core01_lane_error phase={0} type={1} line={2}' -f $Phase,
            $failure.Exception.GetType().Name,$logLine)
      } catch { }
      throw
    } finally{
      if($null -ne $App){
        try{
          if($birth -ne 0 -and !$App.HasExited -and $App.StartTime.ToFileTimeUtc() -eq $birth){
            # Failed lane cleanup only; no qualification can survive a forced exit.
            $App.Kill()
            $null=$App.WaitForExit(5000)
          }
        } catch {Write-Host 'core01_lane_cleanup_failed'}
        finally {try {$App.Dispose()} catch {Write-Host 'core01_lane_handle_cleanup_failed'}}
      }
    }
  }

  $closedPair=@(Invoke-Phase 'save')
  if($closedPair.Count -ne 2){throw 'core01_saved_pair_receipt'}
  $closedPm=$closedPair[0];$closedEm=$closedPair[1]
  $pairCheck=@(& $py (Join-Path $PSScriptRoot 'core01-native-reducer.py') pair $root)
  if($LASTEXITCODE -ne 0 -or $pairCheck.Count -ne 1 -or
     ($pairCheck[0]|ConvertFrom-Json).status -cne 'core01_exact_saved_pair'){throw 'core01_exact_saved_pair_missing'}
  $yes=Invoke-Phase 'positive'
  Assert-Absent $negative
  Assert-Absent $negativeEmm
  [IO.File]::Copy($project,$negative,$false)
  if((Get-ClosedSha $negative 128 16777216) -cne $closedPm){throw 'core01_control_copy'}
  $no=Invoke-Phase 'negative'
  Assert-Absent $negativeEmm
  Assert-Absent $adjacent
  if($generations.Count -ne 3 -or (Get-ClosedSha $project 128 16777216) -cne $closedPm -or
     (Get-ClosedSha $emm 20 32768) -cne $closedEm -or (Get-ClosedSha $negative 128 16777216) -cne $closedPm){
    throw 'core01_final_pair_changed'
  }
  foreach($p in $inputPins.Keys){if((Get-Sha $p) -cne $inputPins[$p]){throw 'core01_final_input_pin'}}
  foreach($child in $yes,$no){
    if((Get-ClosedSha $child.Path 32 4096) -cne $child.Sha){throw 'core01_final_native_receipt_pin'}
  }
  $joinArgs=@((Join-Path $PSScriptRoot 'core01-native-reducer.py'),'join',$root,
    $yes.Nonce,$yes.Pid.ToString(),$yes.Tid.ToString(),$yes.Birth.ToString(),
    $no.Nonce,$no.Pid.ToString(),$no.Tid.ToString(),$no.Birth.ToString())
  $result=@(& $py @joinArgs)
  if($LASTEXITCODE -ne 0 -or $result.Count -ne 1){throw 'core01_native_reducer_failed'}
  $result=$result[0]|ConvertFrom-Json
  if($result.status -cne 'core01_native_reopen_draw_join' -or $result.authored_ok -lt 1 -or
     $result.default_ok -lt 1){throw 'core01_native_reducer_result'}
  Assert-Absent $seal
  $proof=[ordered]@{kind='core01-owned-normal-autosave-reopen-native-draw-v1';synthetic=$true;nativeReopen=$true;
    exactMapping=$true;exeSha256=$ExeSha256;closedPairSha256=@{pmm=$closedPm;emm=$closedEm};
    authored_d3d_ok=$result.authored_ok;control_default_d3d_ok=$result.default_ok;pixel_equivalence_measured=$false}
  $bytes=[Text.Encoding]::UTF8.GetBytes(($proof|ConvertTo-Json -Depth 4 -Compress))
  $out=[IO.File]::Open($seal,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
  try{$out.Write($bytes,0,$bytes.Length)}finally{$out.Dispose()}
  Write-Host '{"status":"core01_owned_native_autopair_and_draw_reopen_verified"}'
} finally {
  foreach($s in $heldStreams){$s.Dispose()}
}
