#requires -Version 7.2
param([Parameter(Mandatory)][string]$OwnedRoot,[Parameter(Mandatory)][string]$Exe,[Parameter(Mandatory)][string]$SameExeSha)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
Set-StrictMode -Version Latest
if(!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:DTD_CORE01_HELD_EMM_SHARE -cne 'approved_after_native_positive' -or
    $MyInvocation.InvocationName -eq '.'){throw 'core01_share_supervisor_host'}
if(Get-ChildItem Env:|Where-Object {$_.Name -like 'DTD_*' -and $_.Name -cne 'DTD_CORE01_HELD_EMM_SHARE'}){
    throw 'core01_share_supervisor_environment'
}
$inputPins=[ordered]@{
 'DtdCpuWindow.owned-vmd.cs'='1f9d774152993fcb15628323bf441da74916224f815a94b9b3e56c244fdeb871'
 'DtdMultiVmdUi.Frame41.cs'='02531bf930ed2ba0e9aecd067088b21c2b8d6b7321ee9d710166228c2d20c7dd'
 'DtdPublicWindow.multi.cs'='14a4110c22d6f26415da3fa7021dc1d88d8c1d7b4cda64a2ab11a3b5f8bbf39a'
 'UvColorNative.cs'='b1c5c8a052db645ea60e28d4aef180dee1705a254417c5d3a47ec80626e92665'
 'dtd-core01-owned-save-route.ps1'='259c674e9924d833554432dfcaf19a968088965f17df9f009dec92e4ef02fc82'
 'OwnedCore01EmmShare-Held.ps1'='926de944a34031cd66b8ce0b16be4c5d0c085bf8bc99fc2235fdc917a52efc1c'
 'core01-share-picker.ps1'='4ba74f7cbb8ccd3e37dc818eb4dc5680b7ea30d1a6a261cda020eb08325940ce'
 'share_receipt.py'='59fc20debc0ac58ec4fb14e4582f6900ab14d1a0856efbe19408a9b709623b0f'
}
function Hash([string]$path){(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
$held=[Collections.Generic.List[IO.FileStream]]::new()
try {
 foreach($n in $inputPins.Keys){
    $path=Join-Path $PSScriptRoot $n
    $held.Add([IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
    if((Hash $path) -cne $inputPins[$n]){throw 'core01_share_helper_pin'}
 }
 . (Join-Path $PSScriptRoot 'OwnedCore01EmmShare-Held.ps1')
 $root=Assert-Core01LockRoot $OwnedRoot
 if([IO.Path]::GetFullPath($PSScriptRoot) -cne (Join-Path $root 'tools') -or
    [IO.Path]::GetFullPath($Exe) -cne (Join-Path $root 'app/MikuDanceStudio.exe')){
     throw 'core01_share_supervisor_scope'
 }
 Read-Core01SharePrerequisite $root $SameExeSha
 foreach($type in 'Core01OwnedNative','DtdCpuWindow','DtdPublicWindow','DtdMultiVmdUiFrame41','UvColorNative','Core01ReadOnlyMenu','Core01ProcessImage','Core01ShareModal'){
    if($type -as [type]){throw 'core01_share_fresh_pwsh_required'}
 }
 $model=Join-Path $root 'model/UvColorProbe.pmx'
 $fx=Join-Path $root 'effect/UvColorProbe.fx'
 $assets=@{}
 $assets[$Exe]=$SameExeSha
 $assets[$model]='5d586c951e75c80fde661719efaf75ac139323cfcf5cc44664f291e41ca619c9'
 $assets[$fx]='cd493888d161240b91bcdf0c5840f5fde5979ebc95c50e6d5a941594b6452852'
 foreach($path in $assets.Keys){
    for($q=Get-Item -LiteralPath $path -Force;$null -ne $q; $q=($q|ForEach-Object{if($_ -is [IO.FileInfo]){$_.Directory}else{$_.Parent}})){
      if($q.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'core01_share_input_link'}
    }
    $held.Add([IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
    if((Hash $path) -cne $assets[$path]){throw 'core01_share_asset_pin'}
 }
 $foreignFx=[IO.Path]::ChangeExtension($model,'.fx')
 if(Test-Path -LiteralPath $foreignFx){throw 'core01_share_adjacent_fx'}
 . (Join-Path $PSScriptRoot 'dtd-core01-owned-save-route.ps1')
 . (Join-Path $PSScriptRoot 'core01-share-picker.ps1')
 foreach($n in 'DtdCpuWindow.owned-vmd.cs','DtdPublicWindow.multi.cs','DtdMultiVmdUi.Frame41.cs','UvColorNative.cs'){
    Add-Type -Path (Join-Path $PSScriptRoot $n)
 }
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
 [DllImport("user32",ExactSpelling=true,CharSet=CharSet.Unicode)]
 static extern int GetMenuStringW(IntPtr h,uint index,System.Text.StringBuilder label,int cap,uint flag);
 static bool Scan(IntPtr m,int depth,ref int found,ref string observed) {
   if(depth>8) return false;
   int count=GetMenuItemCount(m);
   if(count<0||count>256) return false;
   for(int j=0;j<count;j++){
     IntPtr sub=GetSubMenu(m,j);
     if(sub!=IntPtr.Zero){if(!Scan(sub,depth+1,ref found,ref observed))return false;continue;}
     if(GetMenuItemID(m,j)!=40022)continue;
     found++;
     uint state=GetMenuState(m,(uint)j,0x400);
     var label=new System.Text.StringBuilder(96);
     if(state==uint.MaxValue||GetMenuStringW(m,(uint)j,label,label.Capacity,0x400)<=0){
       observed="autosave_unreadable"; continue;
     }
     string text=label.ToString();
     string language;
     if(text=="Save assignments automatically")language="en";
     else if(text=="\u5272\u308A\u5F53\u3066\u3092\u81EA\u52D5\u4FDD\u5B58\u3059\u308B")language="ja";
     else {observed="autosave_wrong_label";continue;}
     observed=(state&3u)!=0?"autosave_disabled":(state&8u)==0?"autosave_unchecked":"checked_"+language;
   }
   return true;
 }
 public static string Observe(IntPtr editor) {
   var menu=GetMenu(editor);
   if(menu==IntPtr.Zero)return "menubar_missing";
   int found=0;string state="autosave_missing";
   if(!Scan(menu,0,ref found,ref state))return "menus_unreadable";
   return found>1?"autosave_duplicate":state;
 }
}
'@
 Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class Core01ShareModal {
 delegate bool Scan(IntPtr h,IntPtr n);
 [DllImport("user32")] static extern bool EnumChildWindows(IntPtr d,Scan cb,IntPtr n);
 [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32")] static extern int GetDlgCtrlID(IntPtr h);
 [DllImport("user32")] static extern IntPtr GetDlgItem(IntPtr h,int id);
 [DllImport("user32")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32")] static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder name,int size);
 public static string ObserveOwnedButtons(IntPtr d,uint pid,uint tid) {
   uint p;
   if(d==IntPtr.Zero||GetWindowThreadProcessId(d,out p)!=tid||p!=pid)return "identity_unknown";
   var controls=new List<IntPtr>();
   EnumChildWindows(d,(h,n)=>{
      if(GetWindowThreadProcessId(h,out uint childPid)!=tid||childPid!=pid||
         !IsWindowVisible(h)||!IsWindowEnabled(h))return true;
      var name=new StringBuilder(32);
      if(GetClassName(h,name,name.Capacity)>0&&name.ToString()=="Button")controls.Add(h);
      return controls.Count<2; // capped at two; read-only count
   },IntPtr.Zero);
   if(controls.Count==0)return "no_enabled_owned_button";
   if(controls.Count!=1)return "multiple_enabled_owned_buttons";
   return GetDlgCtrlID(controls[0])==1&&GetDlgItem(d,1)==controls[0]?"unique_idok":"different_button";
 }
}
'@
 $py=(Get-Command -Name python -CommandType Application|Select-Object -First 1).Source
 $reducer=Join-Path $PSScriptRoot 'share_receipt.py'
 $generations=[Collections.Generic.HashSet[string]]::new()
 function Closed([string]$path,[long]$maximum) {
    $node=Get-Item -LiteralPath $path -Force
    if($node.PSIsContainer -or $node.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'core01_share_output_type'}
    $f=[IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
    try{
      if($f.Length -lt 20 -or $f.Length -gt $maximum){throw 'core01_share_output_size'}
      $sha=[Security.Cryptography.SHA256]::Create()
      try{[Convert]::ToHexString($sha.ComputeHash($f)).ToLowerInvariant()}finally{$sha.Dispose()}
    }finally{$f.Dispose()}
 }
 function Invoke-Arm([ValidateSet('seed','unlocked','locked')][string]$Arm,[pscustomobject]$HeldWitness=$null) {
    $lane=@{seed=1;unlocked=2;locked=3}[$Arm]
    if(($lane -eq 3) -ne ($null -ne $HeldWitness)){throw 'core01_boundary_witness_scope'}
    $stem=if($lane -eq 1){'unmapped'}else{'save-as'}
    $project=Join-Path $root ($Arm+'/'+$stem+'.pmm')
    $side=[IO.Path]::ChangeExtension($project,'.emm')
    $null=Assert-Core01SharePath $root $Arm $true
    if(Test-Path -LiteralPath $project){throw 'core01_share_existing_pmm'}
    $nonce=[guid]::NewGuid().ToString('N')
    $attempt=Join-Path $root ("proof/attempt-"+$nonce+".json")
    $returned=Join-Path $root ("proof/return-"+$nonce+".json")
    if((Test-Path -LiteralPath $attempt) -or (Test-Path -LiteralPath $returned)){throw 'core01_share_nonce_reuse'}
    $app=$null;$birth=0
    try{
      try{
        $env:DTD_CORE01_SHARE_ROOT=$root
        $env:DTD_CORE01_SHARE_NONCE=$nonce
        $app=Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $Exe -Parent) -PassThru
      }finally{
        [Environment]::SetEnvironmentVariable('DTD_CORE01_SHARE_ROOT',$null,'Process')
        [Environment]::SetEnvironmentVariable('DTD_CORE01_SHARE_NONCE',$null,'Process')
      }
      $birth=$app.StartTime.ToFileTimeUtc()
      [uint32]$id=$app.Id
      if(!$generations.Add("$id/$birth")){throw 'core01_share_reused_actor'}
      $watch=[Diagnostics.Stopwatch]::StartNew()
      $h=[IntPtr]::Zero;[uint32]$thread=0
      $sound=$false;$raised=$false
      function Process-Guard {
        $app.Refresh()
        if($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth -or
           ![Core01ProcessImage]::Matches($app.SafeHandle,$id,$Exe)){throw 'core01_share_process'}
      }
      function Window-Guard {
        Process-Guard
        if(!$thread -or [DtdPublicWindow]::FindEditor($id) -ne $h -or
           [Core01OwnedNative]::Thread($h,$id) -ne $thread){throw 'core01_share_window'}
      }
      function Ready {
        return [DtdMultiVmdUiFrame41]::EditorForeground($h) -and
               [DtdMultiVmdUiFrame41]::NoOwnedModal($h,$id) -and [DtdPublicWindow]::IsWindowEnabled($h)
      }
      do {
        Process-Guard
        if(!$sound){$sound=[DtdPublicWindow]::AcknowledgeNoAudio($id)}
        $h=[DtdPublicWindow]::FindEditor($id)
        if($h -ne [IntPtr]::Zero){
          $thread=[Core01OwnedNative]::Thread($h,$id)
          if($thread -and !$raised){
             $null=[DtdPublicWindow]::ShowWindowAsync($h,9)
             $null=[DtdPublicWindow]::SetForegroundWindow($h)
             $raised=$true
          }
          if($thread -and (Ready)){break}
        }
        Start-Sleep -Milliseconds 30
      }while($watch.ElapsedMilliseconds -lt 12000)
      Window-Guard
      # MME registration may insert and sync its menu after the first ready main window.
      $modeClock=[Diagnostics.Stopwatch]::StartNew()
      $previousMode='';$initialMode=''
      do{
        Window-Guard
        if(![DtdMultiVmdUiFrame41]::NoOwnedModal($h,$id)){$mode='editor_owned_modal'}
        elseif(![DtdPublicWindow]::IsWindowEnabled($h)){$mode='editor_disabled'}
        elseif(![DtdMultiVmdUiFrame41]::EditorForeground($h)){$mode='editor_not_foreground'}
        else{$mode=[Core01ReadOnlyMenu]::Observe($h)}
        if($mode -cin @('autosave_duplicate','autosave_wrong_label')){
           throw "core01_share_initial_mode/$Arm/$mode"
        }
        if($mode -cin @('checked_en','checked_ja') -and $mode -ceq $previousMode){
           $initialMode=$mode
           break
        }
        $previousMode=$mode
        Start-Sleep -Milliseconds 35
      }while($modeClock.ElapsedMilliseconds -lt 1800)
      if(!$initialMode){
         $reason=if($mode -cin @('checked_en','checked_ja')){'checked_but_unstable'}else{$mode}
         throw "core01_share_initial_mode/$Arm/$reason"
      }
      Window-Guard
      if(!(Ready)){throw "core01_share_initial_mode/$Arm/editor_changed_after_read"}
      $ui=[UvColorNative]::new($h,$id)
      if(![DtdPublicWindow]::OpenModelPicker($h,$id)){throw 'core01_share_model_command'}
      $pick=[IntPtr]::Zero;$watch.Restart()
      do {
         Window-Guard
         $pick=[DtdPublicWindow]::FindModelPicker($h,$id)
         if($pick -ne [IntPtr]::Zero -and [DtdMultiVmdUiFrame41]::PickerForeground($pick,$h,$id)){break}
         Start-Sleep -Milliseconds 25
      }while($watch.ElapsedMilliseconds -lt 6000)
      if($pick -eq [IntPtr]::Zero -or ![DtdMultiVmdUiFrame41]::PickerForeground($pick,$h,$id)){
         throw 'core01_share_model_picker'
      }
      [DtdPublicWindow]::SubmitModelPicker($h,$id,$pick,$model)
      $seen=$false;$watch.Restart()
      do{
         Window-Guard
         if(!$seen){$seen=[DtdPublicWindow]::ConfirmFixtureDialog($id,'Source-owned diagnostic only')}
         if($seen -and (Ready)){break}
         Start-Sleep -Milliseconds 30
      }while($watch.ElapsedMilliseconds -lt 10000)
      if(!$seen -or !(Ready)){throw 'core01_share_model_info'}
      $ui.Model()
      if($lane -ne 1){$ui.Map($fx,$false)}
      $ui.FrameZero()
      $saveMode=[Core01ReadOnlyMenu]::Observe($h)
      if($saveMode -cne $initialMode){throw "core01_share_before_save_mode/$Arm/$saveMode"}
      $submitted=Submit-OwnedCore01ShareSaveAs -App $app -Editor $h -Thread $thread -OwnedRoot $root -Project $project
      $wanted='MikuDanceStudio ['+$project+']'
      $watch.Restart()
      $pmmHash=$null;$attemptHash=$null;$returnHash=$null
      do{
         Window-Guard
         $chooser=[Core01OwnedNative]::Dialog($h,$h,$id,$thread,$submitted.Caption)
         if($chooser -ne [IntPtr]::Zero -and $chooser -ne $submitted.Chooser){throw 'core01_share_chooser_changed'}
         if($chooser -eq [IntPtr]::Zero -and [Core01OwnedNative]::Caption($h) -ceq $wanted -and
            (Test-Path -LiteralPath $project -PathType Leaf) -and (Test-Path -LiteralPath $attempt -PathType Leaf)){
           if(!$pmmHash -or !$attemptHash){
             try{$pmmHash=Closed $project 16777216;$attemptHash=Closed $attempt 4096}catch [IO.IOException]{}
             if($pmmHash -and $attemptHash){
               & $py $reducer attempt $root $lane $nonce $id $thread $birth
               if($LASTEXITCODE -ne 0){throw 'core01_share_native_attempt_failed_gate'}
             }
           }
           if($pmmHash -and $attemptHash -and $lane -eq 3){
             # Validate and reuse the original retained read-share fence, never open a replacement witness.
             Window-Guard
             $heldSha=Get-Core01ShareHash $HeldWitness.ReadFence
             $probe=Test-OwnedCore01EmmWriteOpen $root locked
             $boundaryArgs=@($reducer,'boundary',$root,'3',$nonce,$id.ToString(),$thread.ToString(),$birth.ToString(),
               $pmmHash,$attemptHash,$heldSha,$HeldWitness.OriginalSha,$probe.ToString())
             $witness=@(& $py @boundaryArgs)
             if($LASTEXITCODE -ne 0 -or $witness.Count -ne 1 -or
                $witness[0] -cne 'core01_boundary_bytes_and_native_attempt_verified'){
                throw 'core01_share_boundary_bytes_or_native_proof'
             }
             # Optional diagnostic only. No input regardless of observed state.
             $modalWatch=[Diagnostics.Stopwatch]::StartNew()
             $mode='not_observed';$buttons='not_observed';$body='not_observed';$front='not_observed'
             $firstModal=[IntPtr]::Zero
             try{
               do{
                 Window-Guard
                 $modal=[Core01OwnedNative]::Dialog($h,$h,$id,$thread,'MikuMikuEffect')
                 if($modal -ne [IntPtr]::Zero){
                    if($firstModal -ne [IntPtr]::Zero -and $modal -ne $firstModal){$mode='identity_changed';break}
                    $firstModal=$modal
                    $front=if([DtdMultiVmdUiFrame41]::PickerForeground($modal,$h,$id)){'yes'}else{'no'}
                    $buttons=[Core01ShareModal]::ObserveOwnedButtons($modal,$id,$thread)
                    $body=if([Core01OwnedNative]::StaticEquals($modal,$id,$thread,('Error: failed to open file '+$side))){'exact'}else{'not_exact'}
                    Window-Guard
                    if([Core01OwnedNative]::Dialog($h,$h,$id,$thread,'MikuMikuEffect') -ne $modal){
                       $mode='identity_changed';break
                    }
                    $mode='owned_visible'
                    if($front -ceq 'yes' -and $buttons -ceq 'unique_idok' -and $body -ceq 'exact'){break}
                 } elseif($firstModal -ne [IntPtr]::Zero){$mode='identity_changed';break}
                 Start-Sleep -Milliseconds 25
               }while($modalWatch.ElapsedMilliseconds -lt 800)
             }catch{$mode='observation_unavailable'}
             if($mode -cne 'owned_visible'){$front='unknown';$buttons='unknown';$body='unknown'}
             # The whole verified result is emitted before forced containment.
             Write-Host ([ordered]@{status='core01_locked_partial_boundary_observed';ordinary_queue_attempt=$true;
                exact_pmm_closed_and_magic=$true;dos=32;emm_opened=$false;old_emm_same_on_held_handle=$true;
                lock_probe_held=32;stock_return_observed=$false;modal_acknowledged=$false;
                dialog=$mode;foreground=$front;buttons=$buttons;body_match=$body;press='not_attempted'}|
                ConvertTo-Json -Compress)
             # Leaving this scope triggers owned process containment, not graceful stock return.
             return 'partial_boundary_only'
           }
           if($pmmHash -and $attemptHash -and $lane -ne 3 -and (Ready) -and
              (Test-Path -LiteralPath $returned -PathType Leaf)){
             try{$returnHash=Closed $returned 4096;break}catch [IO.IOException]{}
           }
         }
         Start-Sleep -Milliseconds 25
      }while($watch.ElapsedMilliseconds -lt 16000)
      if(!$pmmHash -or !$attemptHash -or !$returnHash){throw "core01_share_incomplete_stock_return/$Arm"}
      & $py $reducer return $root $lane $nonce $id $thread $birth
      if($LASTEXITCODE -ne 0){throw 'core01_share_native_return_failed_gate'}
      Window-Guard
      if(!(Ready) -or ![DtdPublicWindow]::PostPoseClose($h,$id)){throw 'core01_share_close_owner'}
      if(!$app.WaitForExit(12000) -or $app.ExitCode -ne 0){throw 'core01_share_close_incomplete'}
      if((Closed $project 16777216) -cne $pmmHash -or (Closed $attempt 4096) -cne $attemptHash -or
         (Closed $returned 4096) -cne $returnHash){throw 'core01_share_receipt_changed'}
      $r=@(& $py $reducer bytes $root $lane)
      if($LASTEXITCODE -ne 0 -or $r.Count -ne 1 -or $r[0] -cnotmatch '^[0-9a-f]{64}$'){
         throw 'core01_share_emm_bytes_failed_gate'
      }
      return $r[0]
    }catch{
      Write-Host ('core01_share_held_'+$Arm)
      throw
    }finally{
      if($null -ne $app){
        try{
          if($birth -ne 0 -and !$app.HasExited -and $app.StartTime.ToFileTimeUtc() -eq $birth){
             $app.Kill();$null=$app.WaitForExit(5000)
          }
        }catch{Write-Host 'core01_share_cleanup_failed'}
        finally{try{$app.Dispose()}catch{}}
      }
    }
 }
 $seed=Invoke-Arm 'seed'
 Initialize-OwnedCore01ShareArms -OwnedRoot $root -SameExeSha $SameExeSha -StockUnmappedSeedSha $seed
 if((Test-OwnedCore01EmmWriteOpen $root unlocked) -ne 0){throw 'core01_share_unlocked_preflight'}
 $new=Invoke-Arm 'unlocked'
 if($new -ceq $seed){throw 'core01_share_unlocked_stale'}
 $lock=Open-OwnedCore01EmmReadFence -OwnedRoot $root -SameExeSha $SameExeSha -StockUnmappedSeedSha $seed
 try{
    $partial=Invoke-Arm -Arm 'locked' -HeldWitness $lock
    if($partial -cne 'partial_boundary_only'){throw 'core01_share_boundary_status_missing'}
 }finally{$lock.ReadFence.Dispose()}
 if($generations.Count -ne 3){throw 'core01_share_boundary_generations'}
 foreach($path in $assets.Keys){if((Hash $path) -cne $assets[$path]){throw 'core01_share_final_asset_pin'}}
 if(Test-Path -LiteralPath $foreignFx){throw 'core01_share_adjacent_fx_after'}
}finally{
 foreach($f in $held){$f.Dispose()}
}
