# Dot-source only; exact disposable hosted runner.
function Invoke-DtdGenericSameChildEditor {
 param([Parameter(Mandatory)][Collections.IDictionary]$Context,[switch]$CreateSeed)
 $call=@(Get-PSCallStack)
 if($call.Count -lt 2 -or $call[1].FunctionName -cne 'Invoke-DtdGenericSameChild'){
    throw 'generic_editor_requires_owned_supervisor'
 }
 Set-StrictMode -Off
 $ErrorActionPreference='Stop'
 if(!$IsWindows -or ![Environment]::Is64BitProcess -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP){throw 'Disposable hosted Windows only.'}
 $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 foreach($k in 'directory','seed','pmx','vmd_a','vmd','exe'){
   if(![IO.Path]::GetFullPath($Context[$k]).StartsWith($root,[StringComparison]::OrdinalIgnoreCase)){throw 'Path escaped owned runner temp.'}
 }
 if($Context.seedFrame -ne 37 -or $Context.frame -ne 41 -or
     [IO.Path]::GetFileName($Context.seed) -cne 'owned-model-only.pmm' -or
     $Context.seed.Length -ge 240){throw 'Wrong owned profile or seed.'}
 if(!$CreateSeed -and ([IO.Path]::GetFileName($Context.vmd_a) -cne 'canonical-a.vmd' -or
    [IO.Path]::GetFileName($Context.vmd) -cne 'canonical-b.vmd' -or
    $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT -cne [string]$Context.mode -or
    $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256 -cne '4a730aeb1fbe02e8999c8678b232a8ec885aec3853ed956c9a3792b2850b602f' -or
    $env:DTD_VMD_GENERIC_RECEIPT_CASE_SHA256 -cne 'a8ab1a5f78a28ebefa3b83cb5e7fc6936911caacb5b45bc59559d55be439fb94' -or
    $env:DTD_VMD_GENERIC_HISTORY_CASE_SHA256 -cne $env:DTD_VMD_GENERIC_RECEIPT_CASE_SHA256 -or
    $env:DTD_VMD_GENERIC_HISTORY_VMD -cne $Context.vmd -or $env:DTD_VMD_GENERIC_HISTORY_NONCE -cne $Context.nonce -or
    $Context.nonce -cne $env:DTD_VMD_GENERIC_RECEIPT_NONCE -or
    $Context.vmd -cne $env:DTD_VMD_GENERIC_RECEIPT_VMD -or
    (Join-Path $Context.directory 'vmd-generic-route.bin') -cne $env:DTD_VMD_GENERIC_RECEIPT_OUTPUT -or
    $env:DTD_VMD_GENERIC_HISTORY_TAPE -cne '1' -or
    $Context.historyProfile -cne $env:DTD_VMD_GENERIC_HISTORY_PROFILE -or
    (Join-Path $Context.directory 'vmd-generic-history.bin') -cne $env:DTD_VMD_GENERIC_HISTORY_OUTPUT)){
      throw 'Wrong generic child scope.'
 }
 if(!('Core01OwnedNative' -as [type])){. (Join-Path $PSScriptRoot 'dtd-core01-owned-save-route.ps1');Set-StrictMode -Off}
 if(!('DtdCpuWindow' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdCpuWindow.owned-vmd.cs')}
 if(!('DtdPublicWindow' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdPublicWindow.multi.cs')}
 if(!('DtdMultiVmdUiFrame41' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdMultiVmdUi.Frame41.cs')}
 if(!('DtdSameChildControls' -as [type])){
 Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class DtdSameChildControls {
 [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr w,int id);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w,out uint p);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr w,StringBuilder s,int n);
 public static bool Readable(IntPtr editor,uint pid,uint tid,int id,string cls){
  if(id!=439&&id!=443&&id!=444&&id!=445&&id!=519&&id!=521)return false;
  var h=GetDlgItem(editor,id);uint p;var c=new StringBuilder(64);
  return h!=IntPtr.Zero&&GetWindowThreadProcessId(h,out p)==tid&&p==pid&&IsWindowVisible(h)&&
         GetClassName(h,c,c.Capacity)>0&&String.Equals(cls,c.ToString(),StringComparison.OrdinalIgnoreCase);
 }
}
'@
 }
    $app=$null;$success=$false
    try {
        $app=Start-Process -FilePath $Context.exe -WorkingDirectory (Split-Path $Context.exe -Parent) -PassThru
        $id=[uint32]$app.Id
        $birth=$app.StartTime.ToFileTimeUtc()
        $hz=[Diagnostics.Stopwatch]::Frequency
        $wait=[Diagnostics.Stopwatch]::StartNew()
        $audioNotice=$false;$tid=0;$fixtureInfo=@{confirmed=$false}
        do {
            Start-Sleep -Milliseconds 30
            $app.Refresh()
            if ($app.HasExited) {throw 'Editor exited before owned UI.'}
            if(!$audioNotice){$audioNotice=[DtdPublicWindow]::AcknowledgeNoAudio($id)}
            $hwnd=[DtdPublicWindow]::FindEditor($id)
            if($hwnd -ne [IntPtr]::Zero){$tid=[DtdPublicWindow]::EditorThread($hwnd,$id)}
        } until ($tid -ne 0 -or $wait.ElapsedMilliseconds -ge 7000)
        if($hwnd -eq [IntPtr]::Zero -or !$app.MainModule.FileName.Equals($Context.exe,[StringComparison]::OrdinalIgnoreCase)){
            throw 'Could not bind owned editor executable and window.'
        }
        $tid=[DtdPublicWindow]::EditorThread($hwnd,$id)
        if (!$tid) {throw 'Owned HWND did not become ready.'}
        $null=[DtdPublicWindow]::ShowWindowAsync($hwnd,9)
        $null=[DtdPublicWindow]::SetForegroundWindow($hwnd)
        function Wait-OwnedForeground {
            $clock=[Diagnostics.Stopwatch]::StartNew()
            do {
               $app.Refresh()
               if($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth) {throw 'Editor generation changed.'}
               if([DtdMultiVmdUiFrame41]::EditorForeground($hwnd) -and [DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id)){return}
               Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 2500)
            throw 'No modal-free exported editor foreground.'
        }
        function Assert-Editor {
            $app.Refresh()
            if ($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth -or
                [DtdPublicWindow]::FindEditor($id) -ne $hwnd) {throw 'Editor generation changed.'}
            [DtdMultiVmdUiFrame41]::Verify($hwnd,$id,$tid)
            if (![DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id) -or [DtdCpuWindow]::PlayState($hwnd)) {
                throw 'Owned editor is not stopped and modal-free.'
            }
        }
        function Wait-Picker([bool]$model) {
            $clock=[Diagnostics.Stopwatch]::StartNew()
            do {
                $app.Refresh(); if($app.HasExited){throw 'Editor closed before picker.'}
                $p=if($model){[DtdPublicWindow]::FindModelPicker($hwnd,$id)}
                   else {[DtdCpuWindow]::FindMotionPicker($hwnd,$id)}
                if($p -ne [IntPtr]::Zero) {
                    if (![DtdMultiVmdUiFrame41]::PickerForeground($p,$hwnd,$id)) {throw 'Owned picker lost foreground.'}
                    return $p
                }
                Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 3500)
            throw 'Expected owned picker missing.'
        }
        function Wait-PickerClose([bool]$model,[IntPtr]$expected) {
            $clock=[Diagnostics.Stopwatch]::StartNew()
            do {
                $app.Refresh(); if($app.HasExited){throw 'Editor closed during import.'}
                $p=if($model){[DtdPublicWindow]::FindModelPicker($hwnd,$id)}
                   else {[DtdCpuWindow]::FindMotionPicker($hwnd,$id)}
                if($p -ne [IntPtr]::Zero -and $p -ne $expected){throw 'Owned picker replaced.'}
                if($p -eq [IntPtr]::Zero) {
                    if($model -and !$fixtureInfo.confirmed -and
                       ([DtdPublicWindow]::ConfirmFixtureDialog($id,'DTD-owned geometry and handoff fixture') -or [DtdPublicWindow]::ConfirmFixtureDialog($id,'DTD-owned diagnostic'))) {
                        $fixtureInfo.confirmed=$true
                        Start-Sleep -Milliseconds 30
                        continue
                    }
                    if($model -and !$fixtureInfo.confirmed){Start-Sleep -Milliseconds 30;continue}
                    if(![DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id)){throw 'Unexpected import modal.'}
                    if((!$model -or $fixtureInfo.confirmed) -and [DtdMultiVmdUiFrame41]::EditorForeground($hwnd)){Assert-Editor;return}
                }
                Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 10000)
            throw 'Owned editor did not complete picker action.'
        }
        function Assert-Model {
            Assert-Editor
            [DtdMultiVmdUiFrame41]::VerifySelectedGrid($hwnd,$id,$tid)
            if([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready'){throw 'Normal mode or MME-off changed.'}
        }
        function Read-Frame {
            Assert-Model
            return [DtdMultiVmdUiFrame41]::EngineFrameEcho($hwnd,$id,$tid)
        }
        function Seek([int]$k){
            Assert-Model
            [DtdMultiVmdUiFrame41]::Seek($hwnd,$id,$tid,$k)
            if((Read-Frame) -ne $k -or [DtdMultiVmdUiFrame41]::CurrentFrame($hwnd) -ne $k){
                throw 'Actual engine and GUI frame differ.'
            }
        }

        function Invoke-OwnedScenePicker([bool]$save) {
          Assert-Editor
          $command=if($save){208}else{205}
          $captions=if($save){@('save file','ファイルを保存する')}else{@('open file data','ファイルを読込')}
          if($save -eq (Test-Path -LiteralPath $Context.seed)){throw 'Unexpected PMM existence.'}
          if(![Core01OwnedNative]::Command($hwnd,$id,$tid,$command)){throw 'Ordinary PMM menu command unavailable.'}
          $clock=[Diagnostics.Stopwatch]::StartNew()
          $observed=$false
          $usable=$false
          $caption=$null
          $p=[IntPtr]::Zero
          do {
             $app.Refresh(); if($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth){throw 'Editor generation changed.'}
             $found=@(foreach($label in $captions) {
                 $candidate=[Core01OwnedNative]::Dialog($hwnd,$hwnd,$id,$tid,$label)
                 if($candidate -ne [IntPtr]::Zero) {@{window=$candidate;label=$label}}
             })
             if($found.Count -gt 1){throw 'Ambiguous owned PMM chooser.'}
             if($found.Count -eq 1){
                 $observed=$true;$p=$found[0].window;$caption=$found[0].label
                 if([DtdMultiVmdUiFrame41]::PickerForeground($p,$hwnd,$id) -and [Core01OwnedNative]::HasFilename($p,$id,$tid)) {
                     $usable=$true;break
                 }
             }
             Start-Sleep -Milliseconds 25
          } while($clock.ElapsedMilliseconds -lt 6000)
          $step=if($save){'save'}else{'open'}
          if(!$observed){throw ('Exact owned PMM '+$step+' picker not observed.')}
          if(!$usable -or ![DtdMultiVmdUiFrame41]::PickerForeground($p,$hwnd,$id)){throw ('Owned PMM '+$step+' picker had no unique filename control: '+[Core01OwnedNative]::FilenameCounts($p,$id,$tid))}
          if(![Core01OwnedNative]::Filename($hwnd,$p,$id,$tid,$caption,$Context.seed)){throw ('Owned PMM '+$step+' path echo failed.')}
          if(![Core01OwnedNative]::Press($hwnd,$hwnd,$p,$id,$tid,$caption,1)){throw ('Owned PMM '+$step+' IDOK was not available.')}
          $clock.Restart()
          $want='MikuDanceStudio ['+$Context.seed+']'
          do {
             $app.Refresh(); if($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth){throw 'Editor generation changed.'}
             $q=[Core01OwnedNative]::Dialog($hwnd,$hwnd,$id,$tid,$caption)
             if($q -ne [IntPtr]::Zero -and $q -ne $p){throw 'Unexpected owned PMM modal.'}
             if($q -eq [IntPtr]::Zero -and [DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id) -and
                [DtdMultiVmdUiFrame41]::EditorForeground($hwnd) -and [Core01OwnedNative]::Caption($hwnd) -ceq $want){Assert-Editor;return}
             Start-Sleep -Milliseconds 20
          } while($clock.ElapsedMilliseconds -lt 12000)
          throw 'Normal PMM picker did not complete with exact caption.'
        }
        function Check-History([bool]$undo,[bool]$redo){
           Assert-Model
           if([DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,400) -ne $undo -or [DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,401) -ne $redo){throw 'Wrong actual history availability.'}
        }
        function Read-Outcome([int]$tag,[long]$begin,[int]$before,[int]$want,[bool]$undo,[bool]$redo){
           $actual=Read-Frame
           Check-History $undo $redo
           if($actual -ne $want){throw 'Wrong actual post-action frame.'}
           $end=[Diagnostics.Stopwatch]::GetTimestamp()
           return @{tag=$tag;begin=$begin;end=$end;before_frame=$before;after_frame=$actual;
                    undo_enabled=$undo;redo_enabled=$redo;owned_editor=$true;modal_free=$true}
        }
        function Import-OwnedMotion([string]$Motion) {
           Assert-Model
           [DtdCpuWindow]::OpenMotionPicker($hwnd)
           $p=Wait-Picker $false
           $begin=[Diagnostics.Stopwatch]::GetTimestamp()
           [DtdCpuWindow]::SubmitMotionPicker($hwnd,$id,$p,$Motion)
           Wait-PickerClose $false $p
           return $begin
        }

        function Read-Lift([int]$frame,[double]$expected){
           Seek $frame
           if(![DtdSameChildControls]::Readable($hwnd,$id,$tid,519,'ComboBox') -or
              ![DtdSameChildControls]::Readable($hwnd,$id,$tid,521,'Edit')){throw 'same_child_lift_control'}
           [DtdMultiVmdUiFrame41]::RequireWritableComboItem($hwnd,$id,$tid,519,'Lift')
           if((Read-Frame) -ne $frame){throw 'same_child_lift_frame'}
           $actual=[DtdMultiVmdUiFrame41]::LiftValue($hwnd)
           if([Math]::Abs($actual-$expected) -gt .00051){throw 'same_child_lift_value'}
           return $actual
        }
        function Read-Goal([int]$frame,[bool]$expected){
           Seek $frame
           if(![DtdSameChildControls]::Readable($hwnd,$id,$tid,443,'ComboBox')){throw 'same_child_goal_control'}
           [DtdMultiVmdUiFrame41]::RequireWritableComboItem($hwnd,$id,$tid,443,'Goal')
           foreach($ctl in 439,444,445) {
               if(![DtdSameChildControls]::Readable($hwnd,$id,$tid,$ctl,'Button')){throw 'same_child_goal_radio'}
           }
           if((Read-Frame) -ne $frame){throw 'same_child_goal_frame'}
           $actual=[DtdMultiVmdUiFrame41]::CheckState($hwnd,444)
           if(![DtdMultiVmdUiFrame41]::CheckState($hwnd,439) -or
              $actual -ne $expected -or [DtdMultiVmdUiFrame41]::CheckState($hwnd,445) -eq $actual){
              throw 'same_child_goal_value'
           }
           return $actual
        }
        Wait-OwnedForeground
        Assert-Editor
        if(![DtdPublicWindow]::EmptyModeValid($hwnd,$id,$true)){throw 'No known normal/MME-off configuration.'}
        $wait.Restart()
        while([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready' -and $wait.ElapsedMilliseconds -lt 2500){Start-Sleep -Milliseconds 25}
        if([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready'){throw 'Normal/MME state did not settle.'}
        if($CreateSeed){
           if(![DtdPublicWindow]::OpenModelPicker($hwnd,$id)){throw 'Native Model picker unavailable.'}
           $p=Wait-Picker $true
           [DtdPublicWindow]::SubmitModelPicker($hwnd,$id,$p,$Context.pmx)
           Wait-PickerClose $true $p
           [DtdMultiVmdUiFrame41]::SelectOwnedGrid($hwnd,$id,$tid)
           if((Read-Frame) -ne 0){throw 'Seed editor not at frame zero.'}
           Check-History $false $false
           # Force a genuine native model-only PMM, no VMD even in seed process.
           Seek $Context.seedFrame
           Invoke-OwnedScenePicker $true
           if((Read-Frame) -ne $Context.seedFrame){throw 'Save As changed seed frame.'}
        } else {
           if([Core01OwnedNative]::Caption($hwnd).Contains('[')){throw 'Fresh editor already has project identity.'}
           Invoke-OwnedScenePicker $false
           [DtdMultiVmdUiFrame41]::SelectOwnedGrid($hwnd,$id,$tid)
           $reopened=Read-Frame
           if($reopened -ne $Context.seedFrame){throw 'Native reopened PMM did not remember the seed frame.'}
           Check-History $false $false
           $u0=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,400)
           $r0=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,401)
           # Normal Seek makes the Undo widget appear enabled even without a ring
           # entry; do not re-demand 00 after any seek. Exact model-only state first.
           $initialLift=Read-Lift 45 0.
           Seek 37
           $aBefore=Read-Frame
           $aBegin=Import-OwnedMotion $Context.vmd_a
           $aAction=Read-Outcome 0 $aBegin $aBefore 37 $true $false
           $null=$aAction.Remove('tag')
           $aLift=Read-Lift 45 .875
           $aGoal=Read-Goal 49 $true
           foreach($leaf in 'vmd-generic-route.bin','vmd-generic-history.bin',
                              'vmd-generic-history.bin.caller','vmd-generic-history.bin.undo','vmd-generic-history.bin.redo') {
               if(Test-Path -LiteralPath (Join-Path $Context.directory $leaf)){throw 'same_child_b_receipt_before_b'}
           }
           Seek $Context.frame
           $before=Read-Frame
           $begin=Import-OwnedMotion $Context.vmd
           if($begin -le $aAction.end){throw 'same_child_action_order'}
           $actions=@(Read-Outcome 1 $begin $before $Context.frame $true $false)
           Seek ($Context.frame+5)
           $before=Read-Frame
           $begin=[Diagnostics.Stopwatch]::GetTimestamp()
           [DtdMultiVmdUiFrame41]::InvokeFrame41History($hwnd,$id,$tid,400)
           # B was undone, but A is still on the ring; never Seek before Redo.
           $actions+=@(Read-Outcome 2 $begin $before $Context.frame $true $true)
           $before=Read-Frame
           $begin=[Diagnostics.Stopwatch]::GetTimestamp()
           [DtdMultiVmdUiFrame41]::InvokeFrame41History($hwnd,$id,$tid,401)
           $actions+=@(Read-Outcome 3 $begin $before $Context.frame $true $false)
           $bLift=Read-Lift 45 1.
           $bGoal=Read-Goal 50 $false
        }
        Assert-Model
        if(![DtdPublicWindow]::PostPoseClose($hwnd,$id)){throw 'Owned graceful close unavailable.'}
        $wait.Restart()
        $confirmed=$false
        while(!$app.WaitForExit(70)){
          if($wait.ElapsedMilliseconds -gt 8500){throw 'Owned graceful close did not finish.'}
          if(!$CreateSeed -and !$confirmed){$confirmed=[DtdPublicWindow]::ConfirmOwnedPoseQuit($hwnd,$id)}
        }
        $exit=[Diagnostics.Stopwatch]::GetTimestamp()
        if($app.ExitCode -ne 0 -or (!$CreateSeed -and !$confirmed)){throw 'Normal appropriate dirty/clean exit not observed.'}
        $success=$true
        if(!$CreateSeed){return @{pid=$id;tid=$tid;birth=$birth;frequency=$hz;reopened_frame=$reopened;initial_undo=$u0;
                                 initial_redo=$r0;actions=$actions;a_action=$aAction;exit_end=$exit;
                                 visible=@{initial_lift=$initialLift;a_lift=$aLift;a_goal=$aGoal;
                                            b_lift=$bLift;b_goal=$bGoal;b_receipt_not_present_after_a=$true}}}
    } finally {
        if(!$success -and $app -and !$app.HasExited) {$app.Kill();$null=$app.WaitForExit(3000)}
    }
}

