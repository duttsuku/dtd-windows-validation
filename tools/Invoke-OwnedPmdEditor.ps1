# Dot-source only; exact disposable hosted runner.
function Invoke-DtdOwnedPmdEditor {
 param([Parameter(Mandatory)][Collections.IDictionary]$Context)
 $call=@(Get-PSCallStack)
 if($call.Count -lt 2 -or $call[1].FunctionName -cne 'Invoke-DtdOwnedPmdControl'){
    throw 'generic_editor_requires_owned_supervisor'
 }
 Set-StrictMode -Off
 $ErrorActionPreference='Stop'
 if(!$IsWindows -or ![Environment]::Is64BitProcess -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP){throw 'Disposable hosted Windows only.'}
 $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 foreach($k in 'directory','pmd','vmd','exe'){
   if(![IO.Path]::GetFullPath($Context[$k]).StartsWith($root,[StringComparison]::OrdinalIgnoreCase)){throw 'Path escaped owned runner temp.'}
 }
 if($Context.frame -ne 37 -or $Context.mode -notin 0,1 -or
    [IO.Path]::GetFileName($Context.pmd) -cne 'owned-pmd-control.pmd' -or
    [IO.Path]::GetFileName($Context.vmd) -cne 'owned-pmd-control.vmd' -or
    $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT -cne [string]$Context.mode -or
    $env:DTD_VMD_LEGACY_GENERIC_SNAPSHOT_OWNED_SHA256 -cne 'f13f04c3cba7f1efd2d2a316c064b10b5da2e8a65afa1ed083cd30882a5d0746' -or
    $Context.nonce -cne $env:DTD_VMD_GENERIC_RECEIPT_NONCE -or
    $Context.vmd -cne $env:DTD_VMD_GENERIC_RECEIPT_VMD -or
    $env:DTD_VMD_GENERIC_RECEIPT_CASE_SHA256 -cne 'f13f04c3cba7f1efd2d2a316c064b10b5da2e8a65afa1ed083cd30882a5d0746' -or
    (Join-Path $Context.directory 'vmd-generic-route.bin') -cne $env:DTD_VMD_GENERIC_RECEIPT_OUTPUT -or
    (Join-Path $Context.directory 'pmd-graph.bin') -cne $env:DTD_VMD_OWNED_PMD_GRAPH_OUT -or
    $env:DTD_VMD_GENERIC_HISTORY_TAPE){throw 'pmd_wrong_owned_scope'}
 if(!('DtdCpuWindow' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdCpuWindow.owned-vmd.cs')}
 if(!('DtdPublicWindow' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdPublicWindow.multi.cs')}
 if(!('DtdOwnedPmdUi' -as [type])){$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdOwnedPmdUi.cs')}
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
               if([DtdOwnedPmdUi]::EditorForeground($hwnd) -and [DtdOwnedPmdUi]::NoOwnedModal($hwnd,$id)){return}
               Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 2500)
            throw 'No modal-free exported editor foreground.'
        }
        function Assert-Editor {
            $app.Refresh()
            if ($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth -or
                [DtdPublicWindow]::FindEditor($id) -ne $hwnd) {throw 'Editor generation changed.'}
            [DtdOwnedPmdUi]::Verify($hwnd,$id,$tid)
            if (![DtdOwnedPmdUi]::NoOwnedModal($hwnd,$id) -or [DtdCpuWindow]::PlayState($hwnd)) {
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
                    if (![DtdOwnedPmdUi]::PickerForeground($p,$hwnd,$id)) {throw 'Owned picker lost foreground.'}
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
                       ([DtdOwnedPmdUi]::ConfirmPmdFixture($hwnd,$id,$tid))) {
                        $fixtureInfo.confirmed=$true
                        Start-Sleep -Milliseconds 30
                        continue
                    }
                    if($model -and !$fixtureInfo.confirmed){Start-Sleep -Milliseconds 30;continue}
                    if(![DtdOwnedPmdUi]::NoOwnedModal($hwnd,$id)){throw 'Unexpected import modal.'}
                    if((!$model -or $fixtureInfo.confirmed) -and [DtdOwnedPmdUi]::EditorForeground($hwnd)){Assert-Editor;return}
                }
                Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 10000)
            if($model -and !$fixtureInfo.confirmed){throw 'pmd_owned_lowercase_info_not_confirmed'}
            if($model){throw 'pmd_owned_editor_not_ready_after_info'}
            throw 'pmd_owned_vmd_picker_not_completed'
        }
        function Assert-Model {
            Assert-Editor
            [DtdOwnedPmdUi]::VerifySelectedGrid($hwnd,$id,$tid)
            if([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready'){throw 'Normal mode or MME-off changed.'}
        }
        function Read-Frame {
            Assert-Model
            return [DtdOwnedPmdUi]::EngineFrameEcho($hwnd,$id,$tid)
        }
        function Seek([int]$k){
            Assert-Model
            [DtdOwnedPmdUi]::Seek($hwnd,$id,$tid,$k)
            if((Read-Frame) -ne $k -or [DtdOwnedPmdUi]::CurrentFrame($hwnd) -ne $k){
                throw 'Actual engine and GUI frame differ.'
            }
        }

        function Check-History([bool]$undo,[bool]$redo){
           Assert-Model
           if([DtdOwnedPmdUi]::ButtonEnabled($hwnd,400) -ne $undo -or [DtdOwnedPmdUi]::ButtonEnabled($hwnd,401) -ne $redo){throw 'Wrong actual history availability.'}
        }
        function Read-Outcome([int]$tag,[long]$begin,[int]$before,[int]$want,[bool]$undo,[bool]$redo){
           $actual=Read-Frame
           Check-History $undo $redo
           if($actual -ne $want){throw 'Wrong actual post-action frame.'}
           $end=[Diagnostics.Stopwatch]::GetTimestamp()
           return @{tag=$tag;begin=$begin;end=$end;before_frame=$before;after_frame=$actual;
                    undo_enabled=$undo;redo_enabled=$redo;owned_editor=$true;modal_free=$true}
        }
        function Import-OwnedMotion {
           Assert-Model
           [DtdCpuWindow]::OpenMotionPicker($hwnd)
           $p=Wait-Picker $false
           $begin=[Diagnostics.Stopwatch]::GetTimestamp()
           [DtdCpuWindow]::SubmitMotionPicker($hwnd,$id,$p,$Context.vmd)
           Wait-PickerClose $false $p
           return $begin
        }

        Wait-OwnedForeground
        Assert-Editor
        if(![DtdPublicWindow]::EmptyModeValid($hwnd,$id,$true)){throw 'No known normal/MME-off configuration.'}
        $wait.Restart()
        while([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready' -and $wait.ElapsedMilliseconds -lt 2500){Start-Sleep -Milliseconds 25}
        if([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready'){throw 'Normal/MME state did not settle.'}
        if(![DtdPublicWindow]::OpenModelPicker($hwnd,$id)){throw 'pmd_native_model_picker'}
        $p=Wait-Picker $true
        [DtdPublicWindow]::SubmitModelPicker($hwnd,$id,$p,$Context.pmd)
        Wait-PickerClose $true $p
        [DtdOwnedPmdUi]::SelectOwnedGrid($hwnd,$id,$tid)
        if((Read-Frame) -ne 0){throw 'pmd_frame_zero'}
        Check-History $false $false
        Seek 37
        $before=Read-Frame
        $begin=Import-OwnedMotion
        $action=Read-Outcome 1 $begin $before 37 $true $false
        $frame_echo=@()
        foreach($f in 38,42,46){Seek $f;$frame_echo+=@(Read-Frame)}
        Assert-Model
        if(![DtdPublicWindow]::PostPoseClose($hwnd,$id)){throw 'Owned graceful close unavailable.'}
        $wait.Restart()
        $confirmed=$false
        while(!$app.WaitForExit(70)){
          if($wait.ElapsedMilliseconds -gt 8500){throw 'Owned graceful close did not finish.'}
          if(!$confirmed){$confirmed=[DtdPublicWindow]::ConfirmOwnedPoseQuit($hwnd,$id)}
        }
        $exit=[Diagnostics.Stopwatch]::GetTimestamp()
        if($app.ExitCode -ne 0 -or (!$confirmed)){throw 'Normal appropriate dirty/clean exit not observed.'}
        $success=$true
        return @{pid=$id;tid=$tid;birth=$birth;frequency=$hz;initial_undo=$false;initial_redo=$false;
                  action=$action;frame_echo=$frame_echo;exit_end=$exit}
    } finally {
        if(!$success -and $app -and !$app.HasExited) {$app.Kill();$null=$app.WaitForExit(3000)}
    }
}

