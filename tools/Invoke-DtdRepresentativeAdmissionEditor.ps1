# Dot-source only; exact disposable hosted runner.
function Invoke-DtdRepresentativeAdmissionEditor {
 param([Parameter(Mandatory)][Collections.IDictionary]$Context,[switch]$CreateSeed,[switch]$ProbeSeed)
 if($CreateSeed -and $ProbeSeed){throw 'representative_seed_role_conflict'}
 $stack=@(Get-PSCallStack)
 if($stack.Count -lt 2 -or $stack[1].FunctionName -cne 'Invoke-DtdRepresentativeAdmission'){throw 'representative_runner_required'}
 Set-StrictMode -Off
 $ErrorActionPreference='Stop'
 if(!$IsWindows -or ![Environment]::Is64BitProcess -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP){throw 'Disposable hosted Windows only.'}
 $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 foreach($k in 'directory','seed','pmx','vmd','exe'){
   if(![IO.Path]::GetFullPath($Context[$k]).StartsWith($root,[StringComparison]::OrdinalIgnoreCase)){throw 'Path escaped owned runner temp.'}
 }
 if([IO.Path]::GetFileName($Context.seed) -cne 'owned-ui-representative-seed.pmm' -or $Context.seed.Length -ge 240){throw 'Wrong owned seed name/path.'}
 if(!$CreateSeed -and !$ProbeSeed -and ([IO.Path]::GetFileName($Context.vmd) -cne 'owned-diverse-18k-motion.vmd' -or
    $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT -cne [string]$Context.mode -or
    $env:DTD_VMD_GENERIC_RECEIPT_OUTPUT -cne (Join-Path $Context.directory 'vmd-representative-route.bin') -or
    $env:DTD_VMD_GENERIC_RECEIPT_VMD -cne $Context.vmd -or
    $env:DTD_VMD_GENERIC_RECEIPT_NONCE -cne $Context.nonce -or
    $env:DTD_VMD_GENERIC_RECEIPT_CASE_SHA256 -cne '734e5c865f782b29fd0c0ec09136cfbd64fcd95223d7d910c714a7317457af61' -or
    $env:DTD_VMD_GENERIC_HISTORY_TAPE -or $env:DTD_VMD_GENERIC_HISTORY_OUTPUT)){
     throw 'unexpected_unowned_admission_case'
 }
 if($ProbeSeed -and ($env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT -or $env:DTD_VMD_GENERIC_RECEIPT_OUTPUT -or $env:DTD_VMD_GENERIC_HISTORY_TAPE)){throw 'representative_seed_probe_not_stock'}
 if(!('Core01OwnedNative' -as [type])){. (Join-Path $PSScriptRoot 'dtd-core01-owned-save-route.ps1');Set-StrictMode -Off}
 if(!('DtdRepresentWindow' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdRepresentWindow.cs')}
 if(!('DtdPublicWindow' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdPublicWindow.multi.cs')}
 if(!('DtdMultiVmdUiFrame41' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdMultiVmdUi.Frame41.cs')}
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
            if (![DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id) -or [DtdRepresentWindow]::PlayState($hwnd)) {
                throw 'Owned editor is not stopped and modal-free.'
            }
        }
        function Wait-Picker([bool]$model) {
            $clock=[Diagnostics.Stopwatch]::StartNew()
            do {
                $app.Refresh(); if($app.HasExited){throw 'Editor closed before picker.'}
                $p=if($model){[DtdPublicWindow]::FindModelPicker($hwnd,$id)}
                   else {[DtdRepresentWindow]::FindMotionPicker($hwnd,$id)}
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
                   else {[DtdRepresentWindow]::FindMotionPicker($hwnd,$id)}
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
        function Check-History([bool]$undo,[bool]$redo,[string]$gate,[bool]$warmWait=$true){
           $proof=[Diagnostics.Stopwatch]::StartNew()
           do {
              Assert-Model
              $actualUndo=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,400)
              $actualRedo=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,401)
              if($actualUndo -eq $undo -and $actualRedo -eq $redo){return}
              if(!$warmWait){break}
              Start-Sleep -Milliseconds 12
           } while($proof.ElapsedMilliseconds -lt 700)
           throw ('representative_history_'+$gate+'_undo_'+([int]$actualUndo)+'_redo_'+([int]$actualRedo))
        }
        function Read-Outcome([int]$tag,[long]$begin,[int]$before,[int]$want,[bool]$undo,[bool]$redo){
           $actual=Read-Frame
           Check-History $undo $redo 'outcome' $false
           if($actual -ne $want){throw 'Wrong actual post-action frame.'}
           $end=[Diagnostics.Stopwatch]::GetTimestamp()
           return @{tag=$tag;begin=$begin;end=$end;before_frame=$before;after_frame=$actual;
                    undo_enabled=$undo;redo_enabled=$redo;owned_editor=$true;modal_free=$true}
        }
        function Import-OwnedMotion {
           Assert-Model
           [DtdRepresentWindow]::OpenMotionPicker($hwnd)
           $p=Wait-Picker $false
           $begin=[DtdRepresentWindow]::SubmitMotionPicker($hwnd,$id,$tid,$p,$Context.vmd)
           if($CreateSeed){Wait-PickerClose $false $p;return $begin}
           do {
               $app.Refresh()
               if($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth -or
                  [DtdPublicWindow]::FindEditor($id) -ne $hwnd){throw 'timed_editor_generation_lost'}
               $q=[DtdRepresentWindow]::FindMotionPicker($hwnd,$id)
               if($q -ne [IntPtr]::Zero -and $q -ne $p){throw 'timed_owned_picker_replaced'}
               if($q -eq [IntPtr]::Zero) {
                   if(![DtdMultiVmdUiFrame41]::NoOwnedModal($hwnd,$id)){throw 'timed_unexpected_owned_modal'}
                   if([DtdMultiVmdUiFrame41]::EditorForeground($hwnd) -and
                      [DtdRepresentWindow]::ReadyPing($hwnd,$id,$tid)){
                       Assert-Model
                       if((Read-Frame) -ne 41){throw 'timed_engine_frame_changed'}
                       if([DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,400)){
                           Check-History $true $false 'ready' $false
                           return @{begin=$begin;ready=[Diagnostics.Stopwatch]::GetTimestamp();actual_frame=41}
                       }
                   }
               }
               Start-Sleep -Milliseconds 12
           } while([Diagnostics.Stopwatch]::GetTimestamp()-$begin -lt 150*$hz)
           throw 'timed_native_editor_not_ready'
        }
        function Read-Lift([int]$frame,[double]$wanted) {
            Seek $frame
            foreach($control in @(@(519,'ComboBox'),@(521,'Edit'))){
                if(![DtdRepresentWindow]::VisibleOwnedControl($hwnd,$id,$tid,$control[0],$control[1])){
                   throw 'fixture_lift_control_not_visible'
                }
            }
            [DtdMultiVmdUiFrame41]::RequireWritableComboItem($hwnd,$id,$tid,519,'Lift')
            if((Read-Frame) -ne $frame){throw 'fixture_lift_frame'}
            $actual=[DtdMultiVmdUiFrame41]::LiftValue($hwnd)
            if([Math]::Abs($actual-$wanted) -gt .00051){throw 'fixture_lift_visible_value'}
            return $actual
        }
        function Read-Goal([int]$frame,[bool]$wantedVisible,[bool]$wantedOn) {
            Seek $frame
            if(![DtdRepresentWindow]::VisibleOwnedControl($hwnd,$id,$tid,443,'ComboBox')){
                throw 'fixture_ik_control_not_visible'
            }
            [DtdMultiVmdUiFrame41]::RequireWritableComboItem($hwnd,$id,$tid,443,'Goal')
            foreach($control in 439,444,445){
                if(![DtdRepresentWindow]::VisibleOwnedControl($hwnd,$id,$tid,$control,'Button')){
                   throw 'fixture_ik_radio_not_visible'
                }
            }
            if((Read-Frame) -ne $frame){throw 'fixture_ik_frame'}
            $vis=[DtdMultiVmdUiFrame41]::CheckState($hwnd,439)
            $on=[DtdMultiVmdUiFrame41]::CheckState($hwnd,444)
            $off=[DtdMultiVmdUiFrame41]::CheckState($hwnd,445)
            if($vis -ne $wantedVisible -or $on -ne $wantedOn -or $off -eq $on){
                throw 'fixture_goal_visible_value'
            }
            return @{visible=$vis;goal_on=$on}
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
           Check-History $false $false 'seed_model'
           Seek 37
           $null=Import-OwnedMotion
           if((Read-Frame) -ne 37){throw 'Seed import changed frame.'}
           Check-History $true $false 'seed_import'
           Invoke-OwnedScenePicker $true
           if((Read-Frame) -ne 37){throw 'Save As changed seed frame.'}
        } else {
           if([Core01OwnedNative]::Caption($hwnd).Contains('[')){throw 'Fresh editor already has project identity.'}
           Invoke-OwnedScenePicker $false
           [DtdMultiVmdUiFrame41]::SelectOwnedGrid($hwnd,$id,$tid)
           $reopened=Read-Frame
           if($reopened -ne 37){throw 'Native reopened PMM did not remember frame 37.'}
           Check-History $false $false 'after_reopen'
           $u0=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,400)
           $r0=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,401)
           if($ProbeSeed){
              $probeBegin=[Diagnostics.Stopwatch]::GetTimestamp()
              $beforeLift=Read-Lift 45 .875
              $beforeGoal=Read-Goal 42 $true $false
              $postUndo=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,400)
              $postRedo=[DtdMultiVmdUiFrame41]::ButtonEnabled($hwnd,401)
              $probeEnd=[Diagnostics.Stopwatch]::GetTimestamp()
           } else {
           Seek 41
           # Stock frame refresh enables UI Undo on seek; not evidence of a history entry.
           Check-History $true $false 'seek_ui_state'
           $action=Import-OwnedMotion
           # Action QPC binds the native route to this ordinary GUI action only.
           if(!$env:DTD_VMD_REP_ROOT_WITNESS){Seek 46}
           [DtdMultiVmdUiFrame41]::InvokeFrame41History($hwnd,$id,$tid,400)
           if((Read-Frame) -ne 41){throw 'representative_undo_frame'}
           Check-History $false $true 'after_undo'
           [DtdMultiVmdUiFrame41]::InvokeFrame41History($hwnd,$id,$tid,401)
           if((Read-Frame) -ne 41){throw 'representative_redo_frame'}
           Check-History $true $false 'after_redo'
           $earlyLift=Read-Lift 45 .625
           $earlyGoal=Read-Goal 42 $true $true
           $lateLift=Read-Lift 6881 .875
           $lateGoal=Read-Goal 6881 $true $false
           }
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
        if($app.ExitCode -ne 0 -or (!$CreateSeed -and !$ProbeSeed -and !$confirmed)){throw 'Normal appropriate dirty/clean exit not observed.'}
        $success=$true
        if($ProbeSeed){return @{pid=$id;tid=$tid;birth=$birth;frequency=$hz;begin=$probeBegin;end=$probeEnd;
                                  exit_end=$exit;reopened_frame=$reopened;initial_undo=$u0;initial_redo=$r0;
                                  post_undo=$postUndo;post_redo=$postRedo;seed_lift=$beforeLift;seed_goal=$beforeGoal;
                                  exit_kind=$(if($confirmed){'owned_dirty_discard'}else{'clean_exit'})}}
        if(!$CreateSeed){return @{pid=$id;tid=$tid;birth=$birth;frequency=$hz;reopened_frame=$reopened;initial_undo=$u0;
             initial_redo=$r0;undo_redo_followup=$true;action=$action;exit_end=$exit;
             visible=@{early_lift=$earlyLift;early_goal=$earlyGoal;
                        late_lift=$lateLift;late_goal=$lateGoal}}}
    } finally {
        if(!$success -and $app -and !$app.HasExited) {$app.Kill();$null=$app.WaitForExit(3000)}
    }
}
