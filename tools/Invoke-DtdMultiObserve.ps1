# Standalone owned UI adapter: ordinary Load Model/Load Motion and real readbacks.
function Invoke-DtdMultiObserve {
    param([Parameter(Mandatory)][Collections.IDictionary]$Context)
    $ErrorActionPreference='Stop'
    if (!$IsWindows -or !$env:RUNNER_TEMP -or $env:GITHUB_ACTIONS -cne 'true' -or
        $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:DTD_VMD_MULTI_TAPE -cne '1') {
        throw 'Owned hosted Windows multi-section UI only.'
    }
    $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd([IO.Path]::DirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar
    $sameRoot={param($p) ([IO.Path]::GetFullPath($p)).StartsWith($root,[StringComparison]::OrdinalIgnoreCase)}
    foreach($field in 'directory','pmx','vmd','exe') {
        if(!(& $sameRoot $Context[$field])) {throw 'Untrusted Windows observation path.'}
    }
    if($Context.nonce -cne $env:DTD_VMD_MULTI_NONCE -or
       $Context.vmd -cne $env:DTD_VMD_MULTI_VMD -or
       (Join-Path $Context.directory 'vmd-multisection.bin') -cne $env:DTD_VMD_MULTI_OUTPUT) {
         throw 'Unexpected multi-section launch envelope.'
    }
    if(!('DtdCpuWindow' -as [type])) {$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdCpuWindow.owned-vmd.cs')}
    if(!('DtdPublicWindow' -as [type])) {$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdPublicWindow.multi.cs')}
    if(!('DtdMultiVmdUi' -as [type])) {$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdMultiVmdUi.cs')}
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
               if([DtdMultiVmdUi]::EditorForeground($hwnd) -and [DtdMultiVmdUi]::NoOwnedModal($hwnd,$id)){return}
               Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 2500)
            throw 'No modal-free exported editor foreground.'
        }
        function Assert-Editor {
            $app.Refresh()
            if ($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth -or
                [DtdPublicWindow]::FindEditor($id) -ne $hwnd) {throw 'Editor generation changed.'}
            [DtdMultiVmdUi]::Verify($hwnd,$id,$tid)
            if (![DtdMultiVmdUi]::NoOwnedModal($hwnd,$id) -or [DtdCpuWindow]::PlayState($hwnd)) {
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
                    if (![DtdMultiVmdUi]::PickerForeground($p,$hwnd,$id)) {throw 'Owned picker lost foreground.'}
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
                    if ($model) {
                        if (!$fixtureInfo.confirmed) {
                            if ([DtdPublicWindow]::ConfirmFixtureDialog($id,'DTD-owned geometry and handoff fixture') -or
                                [DtdPublicWindow]::ConfirmFixtureDialog($id,'DTD-owned diagnostic')) { $fixtureInfo.confirmed=$true }
                            # Picker disappearance may precede the model dialog, and this can be briefly
                            # visible before its static text children are constructed. No other dialog is clicked.
                            Start-Sleep -Milliseconds 35
                            continue
                        }
                        if ([DtdMultiVmdUi]::NoOwnedModal($hwnd,$id) -and [DtdMultiVmdUi]::EditorForeground($hwnd)) {
                            Assert-Editor
                            try { [DtdMultiVmdUi]::VerifySelectedGrid($hwnd,$id,$tid); return } catch [System.Management.Automation.MethodInvocationException] {}
                        }
                    } else {
                        if(![DtdMultiVmdUi]::NoOwnedModal($hwnd,$id)){throw 'Unexpected import modal.'}
                        if([DtdMultiVmdUi]::EditorForeground($hwnd)){Assert-Editor;return}
                    }
                }
                Start-Sleep -Milliseconds 20
            } until($clock.ElapsedMilliseconds -ge 10000)
            if ($model -and !$fixtureInfo.confirmed) { throw 'Exact fixture information did not complete before timeout.' }
            throw 'Owned editor did not complete picker action.'
        }
        function Assert-Model {
            Assert-Editor
            [DtdMultiVmdUi]::VerifySelectedGrid($hwnd,$id,$tid)
            if([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready'){throw 'Normal mode or MME-off changed.'}
        }
        function Read-Frame {
            Assert-Model
            return [DtdMultiVmdUi]::EngineFrameEcho($hwnd,$id,$tid)
        }
        function Seek([int]$k){
            Assert-Model
            [DtdMultiVmdUi]::Seek($hwnd,$id,$tid,$k)
            if((Read-Frame) -ne $k -or [DtdMultiVmdUi]::CurrentFrame($hwnd) -ne $k){
                throw 'Actual engine and GUI frame differ.'
            }
        }
        function Observe-Display([int]$k,[bool]$wantVis,[bool]$wantIk) {
            Seek $k
            [DtdMultiVmdUi]::RequireWritableComboItem($hwnd,$id,$tid,443,'Goal')
            $v=[DtdMultiVmdUi]::CheckState($hwnd,439)
            $on=[DtdMultiVmdUi]::CheckState($hwnd,444)
            $off=[DtdMultiVmdUi]::CheckState($hwnd,445)
            if($v -ne $wantVis -or $on -ne $wantIk -or $off -eq $wantIk -or (Read-Frame) -ne $k){
                throw 'Wrong actual visibility or Goal IK state.'
            }
            return @{frame=$k;visible=[int]$v;goal_ik=[int]$on}
        }

        Wait-OwnedForeground
        Assert-Editor
        if (![DtdPublicWindow]::EmptyModeValid($hwnd,$id,$true)){throw 'Unable to preserve normal mode and disable MME.'}
        $wait.Restart()
        while([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready' -and $wait.ElapsedMilliseconds -lt 2500){
            Start-Sleep -Milliseconds 25
        }
        if([DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready'){throw 'Actual normal/MME state did not settle.'}
        if (![DtdPublicWindow]::OpenModelPicker($hwnd,$id)){throw 'Native Load Model control unavailable.'}
        $p=Wait-Picker $true
        [DtdPublicWindow]::SubmitModelPicker($hwnd,$id,$p,$Context.pmx)
        Wait-PickerClose $true $p
        if(!$fixtureInfo.confirmed){throw 'Exact fixture information was not observed.'}
        [DtdMultiVmdUi]::SelectOwnedGrid($hwnd,$id,$tid)
        if((Read-Frame) -ne 0 -or [DtdMultiVmdUi]::ButtonEnabled($hwnd,400) -or
            [DtdMultiVmdUi]::ButtonEnabled($hwnd,401)){throw 'Owned editor is not pristine.'}
        Seek 37
        [DtdCpuWindow]::OpenMotionPicker($hwnd)
        $p=Wait-Picker $false
        $begin=[Diagnostics.Stopwatch]::GetTimestamp()
        [DtdCpuWindow]::SubmitMotionPicker($hwnd,$id,$p,$Context.vmd)
        Wait-PickerClose $false $p
        if((Read-Frame) -ne 37 -or ![DtdMultiVmdUi]::ButtonEnabled($hwnd,400) -or
            [DtdMultiVmdUi]::ButtonEnabled($hwnd,401)){throw 'Wrong observed post-import frame or history.'}
        $end=[Diagnostics.Stopwatch]::GetTimestamp()
        if($end -le $begin -or $end-$begin -gt 12*$hz){throw 'Unexpected import QPC bounds.'}
        $uiBegin=[Diagnostics.Stopwatch]::GetTimestamp()
        $ui=@(Observe-Display 42 $true $false)
        Seek 45
        [DtdMultiVmdUi]::RequireWritableComboItem($hwnd,$id,$tid,519,'Lift')
        $lift=[DtdMultiVmdUi]::LiftValue($hwnd)
        if([math]::Abs($lift-.875) -gt .0001 -or (Read-Frame) -ne 45){throw 'Wrong actual Lift morph value.'}
        $ui+=@{frame=45;lift=$lift}
        $ui+=@(Observe-Display 46 $false $true)
        $uiEnd=[Diagnostics.Stopwatch]::GetTimestamp()
        Assert-Model
        if(![DtdPublicWindow]::PostPoseClose($hwnd,$id)){throw 'Owned graceful close unavailable.'}
        $wait.Restart()
        $confirmed=$false
        while(!$app.WaitForExit(70)) {
            if($wait.ElapsedMilliseconds -gt 8500){throw 'Owned graceful close did not finish.'}
            if(!$confirmed){$confirmed=[DtdPublicWindow]::ConfirmOwnedPoseQuit($hwnd,$id)}
        }
        $exit=[Diagnostics.Stopwatch]::GetTimestamp()
        if(!$confirmed -or $app.ExitCode -ne 0){throw 'Owned editor did not acknowledge unsaved normal shutdown.'}
        $success=$true
        return @{pid=$id;tid=$tid;birth=$birth;frequency=$hz;import_begin=$begin;import_end=$end;
                 ui_begin=$uiBegin;ui_end=$uiEnd;exit_end=$exit;ui_witnesses=$ui;
                 dirty_quit_confirmed=$confirmed}
    } finally {
        if(!$success -and $app -and !$app.HasExited) {$app.Kill();$null=$app.WaitForExit(3000)}
    }
}
