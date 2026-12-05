#requires -Version 7.2
# HELD: reviewed hosted Windows validation only. Do not dot-source or auto-dispatch.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OwnedRoot,[Parameter(Mandatory)][string]$Exe,
      [Parameter(Mandatory)][string]$ExeSha256)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if (!$IsWindows -or ![Environment]::Is64BitProcess -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    $env:DTD_CORE01_HELD_THREE_CHILD -cne 'approved' -or !$env:RUNNER_TEMP -or $MyInvocation.InvocationName -eq '.') {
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
$seal=Join-Path $root 'native-pair-proof.json'
foreach($dir in 'project','control','renders'){
  $d=Join-Path $root $dir
  Assert-Owned $d $true
  if(Get-ChildItem -Force -LiteralPath $d | Select-Object -First 1){throw 'core01_contaminated_lane'}
}
foreach($p in $adjacent,$seal){Assert-Absent $p}
# Do not inherit any previously armed diagnostics, reduced pipeline switches, or fixture traces.
if (Get-ChildItem Env: | Where-Object { $_.Name -like 'DTD_*' -and $_.Name -cne 'DTD_CORE01_HELD_THREE_CHILD' }) {
  throw 'core01_inherited_dtd_switch'
}
foreach($type in 'Core01OwnedNative','DtdCpuWindow','DtdPublicWindow','DtdMultiVmdUiFrame41','UvColorNative','Core01ReadOnlyMenu'){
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
  'UvColorNative.cs'='107adcf3bdb35452b6e34256cbb2fb86cb37aa8afa47e939f9da99e3a1e2a3ca'
  'core01-picker.ps1'='eed37932e60ee0308438b6398eb45dcba08046eb173d402b433e2aa8d0295638'
  'core01-reducer.py'='5ba79f3fc5178a2cb54ead0c73b47b18307ca2e71a32f190e84a2af7e81c5b36'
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

  function Invoke-Phase([ValidateSet('save','positive','negative')][string]$Phase) {
    if ((Get-Sha $Exe) -cne $ExeSha256) {throw 'core01_exe_pin'}
    Assert-Absent $adjacent
    $App=$null;$birth=0
    try {
      $App=Start-Process -FilePath $Exe -WorkingDirectory (Split-Path -Parent $Exe) -PassThru
      $birth=$App.StartTime.ToFileTimeUtc()
      [uint32]$id=$App.Id
      if(!$generations.Add("$id/$birth")){throw 'core01_reused_process'}
      $watch=[Diagnostics.Stopwatch]::StartNew()
      $sound=$false;$focused=$false;$h=[IntPtr]::Zero;[uint32]$thread=0
      do {
        $App.Refresh()
        if($App.HasExited -or $App.StartTime.ToFileTimeUtc() -ne $birth -or
           $App.MainModule.FileName -ine $Exe){throw 'core01_startup_actor'}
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
      function Verify-Identity([string]$Step) {
        $App.Refresh()
        if($App.HasExited){throw "core01_actor/$Phase/$Step/process_exit"}
        if($App.StartTime.ToFileTimeUtc() -ne $birth){throw "core01_actor/$Phase/$Step/process_birth"}
        if($App.MainModule.FileName -ine $Exe){throw "core01_actor/$Phase/$Step/process_exe"}
        # Process.MainWindowHandle is an owner/visibility heuristic, not identity.
        # Keep both native checks plus the original, fixed HWND/TID and launch fingerprint.
        if(!$thread -or $h -eq [IntPtr]::Zero -or [DtdPublicWindow]::FindEditor($id) -ne $h){
          throw "core01_actor/$Phase/$Step/editor_hwnd"
        }
        if([Core01OwnedNative]::Thread($h,$id) -ne $thread){throw "core01_actor/$Phase/$Step/editor_tid"}
      }
      function Readiness {
        if(![DtdMultiVmdUiFrame41]::NoOwnedModal($h,$id)){return 'owned_modal'}
        if(![DtdPublicWindow]::IsWindowEnabled($h)){return 'disabled'}
        if(![DtdMultiVmdUiFrame41]::EditorForeground($h)){return 'foreground'}
        return 'ready'
      }
      function Verify-Actor([string]$Step) {
        Verify-Identity $Step
        $state=Readiness
        if($state -cne 'ready'){throw "core01_actor/$Phase/$Step/$state"}
        if([DtdCpuWindow]::PlayState($h)){throw "core01_actor/$Phase/$Step/playback"}
      }
      function Wait-AfterExport([string]$Label) {
        $step="after_export_$Label"
        $settle=[Diagnostics.Stopwatch]::StartNew()
        do {
          Verify-Identity $step
          $state=Readiness
          if($state -ceq 'ready'){Verify-Actor $step;return}
          # The exact picker driver already posted IDOK and waited for its picker to vanish.
          # Its close is asynchronous; observe only. Never activate a window or acknowledge a modal.
          Start-Sleep -Milliseconds 25
        } while($settle.ElapsedMilliseconds -lt 1800)
        throw "core01_actor/$Phase/$step/$state"
      }
      Verify-Actor 'startup'
      $ui=[UvColorNative]::new($h,$id)
      function Snap([string]$Label){
        Verify-Actor "before_export_$Label"
        $p=Join-Path $renders "$Label.png"
        Assert-Absent $p
        $ui.Export($p)
        Wait-AfterExport $Label
        $watch.Restart()
        while($watch.ElapsedMilliseconds -lt 10000){
          Verify-Actor "png_wait_$Label"
          if(Test-Path -LiteralPath $p -PathType Leaf){
            Assert-Owned $p $false
            try {
              $s=[IO.File]::Open($p,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
              try {
                if($s.Length -ge 32 -and $s.Length -le 16777216){
                  $null=$s.Seek(-8,[IO.SeekOrigin]::End)
                  $b=[byte[]]::new(8)
                  if($s.Read($b,0,8) -eq 8 -and [Text.Encoding]::ASCII.GetString($b,0,4) -ceq 'IEND'){
                    $ui.FrameZero();return
                  }
                }
              } finally {$s.Dispose()}
            } catch [IO.IOException] {}
          }
          Start-Sleep -Milliseconds 50
        }
        throw 'core01_no_closed_native_png'
      }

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
        Verify-Actor 'after_model_info'
        $ui.Model()
        Snap 'unmapped'
        $ui.Map($fx,$false)
        Snap 'mapped'
        Verify-Actor 'before_save'
        if(![Core01ReadOnlyMenu]::Checked($h)){throw 'core01_autosave_changed'}
        Invoke-OwnedCore01FreshProjectPicker -App $App -Editor $h -Thread $thread -OwnedRoot $root -Project $project -Save
        $watch.Restart()
        $pair=$null
        do {
          Verify-Actor 'await_autosave'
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
        Verify-Actor 'after_open'
        $ui.Model() # verifies/selects the exact loaded scene model; never maps or loads it here.
        if($Phase -eq 'positive'){Snap 'reopened'}else{Snap 'negative'}
      }

      Verify-Actor 'before_close'
      if(![DtdPublicWindow]::PostPoseClose($h,$id)){throw 'core01_graceful_close_not_posted'}
      # No Save/discard confirmation is posted: an unexpected modal is a HOLD.
      if(!$App.WaitForExit(12000) -or $App.ExitCode -ne 0){throw 'core01_no_graceful_exit'}
      if($Phase -eq 'save'){
        if((Get-ClosedSha $project 128 16777216) -cne $pair[0] -or
           (Get-ClosedSha $emm 20 32768) -cne $pair[1]){throw 'core01_pair_changed_during_close'}
        return $pair
      }
    } finally{
      if($null -ne $App){
        if($birth -ne 0 -and !$App.HasExited -and $App.StartTime.ToFileTimeUtc() -eq $birth){
          # Failed lane cleanup only; no qualification can survive a forced exit.
          $App.Kill()
          $null=$App.WaitForExit(5000)
        }
        $App.Dispose()
      }
    }
  }

  $closedPair=@(Invoke-Phase 'save')
  if($closedPair.Count -ne 2){throw 'core01_saved_pair_receipt'}
  $closedPm=$closedPair[0];$closedEm=$closedPair[1]
  Invoke-Phase 'positive'
  Assert-Absent $negative
  Assert-Absent $negativeEmm
  [IO.File]::Copy($project,$negative,$false)
  if((Get-ClosedSha $negative 128 16777216) -cne $closedPm){throw 'core01_control_copy'}
  Invoke-Phase 'negative'
  Assert-Absent $negativeEmm
  Assert-Absent $adjacent
  if($generations.Count -ne 3 -or (Get-ClosedSha $project 128 16777216) -cne $closedPm -or
     (Get-ClosedSha $emm 20 32768) -cne $closedEm -or (Get-ClosedSha $negative 128 16777216) -cne $closedPm){
    throw 'core01_final_pair_changed'
  }
  foreach($p in $inputPins.Keys){if((Get-Sha $p) -cne $inputPins[$p]){throw 'core01_final_input_pin'}}
  $py=(Get-Command -Name python -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
  $result=@(& $py (Join-Path $PSScriptRoot 'core01-reducer.py') $root)
  if($LASTEXITCODE -ne 0 -or $result.Count -ne 1){throw 'core01_reducer_failed'}
  $result=$result[0]|ConvertFrom-Json
  if($result.status -cne 'owned_pair_file_and_raster_checks' -or $result.exactMapping -ne $true -or
     $result.byteIdenticalNoSidecarControl -ne $true -or $result.right_signature_pixels -lt 128){throw 'core01_reducer_result'}
  Assert-Absent $seal
  $proof=[ordered]@{kind='core01-owned-normal-autosave-reopen-v1';synthetic=$true;nativeReopen=$true;
    exactMapping=$true;exeSha256=$ExeSha256;closedPairSha256=@{pmm=$closedPm;emm=$closedEm};
    right_signature_pixels=$result.right_signature_pixels}
  $bytes=[Text.Encoding]::UTF8.GetBytes(($proof|ConvertTo-Json -Depth 4 -Compress))
  $out=[IO.File]::Open($seal,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
  try{$out.Write($bytes,0,$bytes.Length)}finally{$out.Dispose()}
  Write-Host '{"status":"core01_owned_native_autopair_and_reopen_verified"}'
} finally {
  foreach($s in $heldStreams){$s.Dispose()}
}
