param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if(!$IsWindows -or !$env:RUNNER_TEMP -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted'){throw 'Owned hosted Windows only.'}
$w=(Resolve-Path -LiteralPath $Workspace).Path
$exe=Join-Path $w 'source/out/ci/build/Release/MikuDanceStudio.exe'
$exePin=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
$root=Join-Path $env:RUNNER_TEMP ('dtd-owned-zero8-'+[guid]::NewGuid().ToString('N'))
$keys=@('DTD_ZERO8_OBS_CASE','DTD_ZERO8_OBS_MODE','DTD_ZERO8_OBS_NONCE')
$saved=@{}; foreach($k in $keys){$saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
$hz=[Diagnostics.Stopwatch]::Frequency
$modes=@('4-cluster','4-spread','32-cluster','32-spread','dense')
$vmdPin=@(
 '48398951a668a483aaf49312754e7f61696c04bd91de909e01e95fd668219416',
 'd6227a9fd85c41f93f47ab8e6647fffabd3bfa0ab021442570970d679164e97f',
 'aa0588a045e385201a830f25b70d2333147bd80d35c5e8417f0e3c9b3c06d2ca',
 '07e36207a5aee28a5dbf8761f2912725d6934584645983ce12e781205a975235',
 'b311053f8b24ba040d8acef7761e382dc86003a2871eca972895d248b02f9a55')
$pmxPin='7e45daaaa458581b18ccb78f0c2cfb4cd51ec4b1d3745cd80c2d7f256e60a299'
foreach($f in 'DtdPublicWindow.multi.cs','DtdCpuWindow.owned-vmd.cs','DtdZero8ModelUi.cs','DtdZero8RangeUi.cs'){
    $null=Add-Type -Path (Join-Path $PSScriptRoot $f)
}
function Assert-Pin($path,$pin){
    $item=Get-Item -LiteralPath $path
    if($item -isnot [IO.FileInfo] -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
       (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -cne $pin){throw 'Pinned owned input changed.'}
}
$null=New-Item -ItemType Directory -Path $root
$lastBirth=0
$results=[Collections.Generic.List[object]]::new()
try {
    $fixture=Join-Path $root 'fixture'
    $null=& python (Join-Path $PSScriptRoot 'make_inactive_opportunity.py') $fixture
    for($mode=0;$mode -lt $modes.Count;++$mode){
        $case=Join-Path $root ('case-'+$mode)
        $null=New-Item -ItemType Directory -Path $case
        $leaf='opportunity-'+$modes[$mode]+'.vmd'
        $pmx=Join-Path $case 'pose-lab-256.pmx'
        $vmd=Join-Path $case $leaf
        Copy-Item -LiteralPath (Join-Path $fixture 'pose-lab-256.pmx') -Destination $pmx
        Copy-Item -LiteralPath (Join-Path $fixture $leaf) -Destination $vmd
        $hold=[Collections.Generic.List[IO.FileStream]]::new()
        $app=$null
        try {
            foreach($file in $pmx,$vmd){
                $pin=if($file -ceq $pmx){$pmxPin}else{$vmdPin[$mode]}
                Assert-Pin $file $pin
                $hold.Add([IO.File]::Open($file,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
                Assert-Pin $file $pin
            }
            Assert-Pin $exe ($exePin.ToLowerInvariant())
            # Dispose and reset generated build config OUTSIDE this script or launch
            # from an independently pristine build directory. No user project.
            $nonce=[guid]::NewGuid().ToString('N')
            $env:DTD_ZERO8_OBS_CASE=$case
            $env:DTD_ZERO8_OBS_MODE=[string]$mode
            $env:DTD_ZERO8_OBS_NONCE=$nonce
            $app=Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -PassThru
            $id=[uint32]$app.Id
            $birth=$app.StartTime.ToFileTimeUtc()
            if($birth -le $lastBirth){throw 'Nonfresh process.'};$lastBirth=$birth
            $clock=[Diagnostics.Stopwatch]::StartNew()
            $tid=0;$noaudio=$false;$menuAsked=$false
            do {
                $app.Refresh();if($app.HasExited){throw 'Premature startup exit.'}
                if(!$noaudio){$noaudio=[DtdPublicWindow]::AcknowledgeNoAudio($id)}
                $hwnd=[DtdPublicWindow]::FindEditor($id)
                $tid=[DtdPublicWindow]::EditorThread($hwnd,$id)
                if($tid){
                    $null=[DtdPublicWindow]::ShowWindowAsync($hwnd,9)
                    $null=[DtdPublicWindow]::SetForegroundWindow($hwnd)
                    if([DtdZero8ModelUi]::EditorForeground($hwnd) -and [DtdZero8ModelUi]::NoOwnedModal($hwnd,$id)){
                        $menu=[DtdPublicWindow]::PoseMenuState($hwnd,$id)
                        if($menu -ceq 'ready'){break}
                        if($menu -ceq 'mme-checked' -and !$menuAsked){
                            $menuAsked=$true
                            if(![DtdPublicWindow]::EmptyModeValid($hwnd,$id,$true)){throw 'Normal/MME mode unavailable.'}
                        }
                    }
                }
                Start-Sleep -Milliseconds 30
            } while($clock.ElapsedMilliseconds -lt 15000)
            function Assert-Identity {
                $app.Refresh()
                if($app.HasExited -or $app.StartTime.ToFileTimeUtc() -ne $birth -or [DtdPublicWindow]::FindEditor($id) -ne $hwnd){throw 'Editor generation changed.'}
            }
            function Assert-Editor {
                Assert-Identity
                [DtdZero8ModelUi]::Verify($hwnd,$id,$tid)
                if(![DtdZero8ModelUi]::NoOwnedModal($hwnd,$id) -or [DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready'){throw 'Owned modal or mode invariant failed.'}
            }
            function Assert-Selected {
                Assert-Editor
                [DtdZero8ModelUi]::VerifySelectedGrid($hwnd,$id,$tid)
            }
            function Invoke-PinnedPicker([bool]$model,[string]$file) {
                Assert-Editor
                if([DtdCpuWindow]::PlayState($hwnd)){throw 'Picker unexpectedly in playback.'}
                if($model){if(![DtdPublicWindow]::OpenModelPicker($hwnd,$id)){throw 'Owned model picker unavailable.'}}
                else {[DtdCpuWindow]::OpenMotionPicker($hwnd)}
                $find={if($model){[DtdPublicWindow]::FindModelPicker($hwnd,$id)}else{[DtdCpuWindow]::FindMotionPicker($hwnd,$id)}}
                $clock=[Diagnostics.Stopwatch]::StartNew()
                do{
                    Assert-Identity
                    $p=& $find
                    if($p -ne [IntPtr]::Zero){break}
                    Start-Sleep -Milliseconds 25
                }while($clock.ElapsedMilliseconds -lt 4500)
                if(![DtdZero8ModelUi]::PickerForeground($p,$hwnd,$id)){throw 'Expected exact owned picker unavailable.'}
                if($model){[DtdPublicWindow]::SubmitModelPicker($hwnd,$id,$p,$file)}
                else {[DtdCpuWindow]::SubmitMotionPicker($hwnd,$id,$p,$file)}
                $clock.Restart()
                $accepted=!$model
                do {
                    Assert-Identity
                    $next=& $find
                    if($next -ne [IntPtr]::Zero -and $next -ne $p){throw 'Owned picker changed.'}
                    if($next -eq [IntPtr]::Zero){
                        if(!$accepted){$accepted=[DtdPublicWindow]::ConfirmFixtureDialog($id,'DTD-owned pose fixture')}
                        if($accepted -and [DtdZero8ModelUi]::EditorForeground($hwnd) -and [DtdZero8ModelUi]::NoOwnedModal($hwnd,$id)){
                            Assert-Editor
                            return
                        }
                    }
                    Start-Sleep -Milliseconds 35
                }while($clock.ElapsedMilliseconds -lt 12000)
                throw 'Owned picker/import did not settle.'
            }
            Assert-Editor
            if(!$app.MainModule.FileName.Equals($exe,[StringComparison]::OrdinalIgnoreCase)){throw 'Wrong executable image.'}
            Invoke-PinnedPicker $true $pmx
            [DtdZero8ModelUi]::SelectOwnedGrid($hwnd,$id,$tid)
            Assert-Selected
            if([DtdZero8ModelUi]::ButtonEnabled($hwnd,400) -or [DtdZero8ModelUi]::ButtonEnabled($hwnd,401)){throw 'Non-pristine authored model history.'}
            [DtdZero8ModelUi]::Seek($hwnd,$id,$tid,0)
            if([DtdZero8ModelUi]::EngineFrameEcho($hwnd,$id,$tid) -ne 0){throw 'No initial zero frame.'}
            Invoke-PinnedPicker $false $vmd
            Assert-Selected
            if(![DtdZero8ModelUi]::ButtonEnabled($hwnd,400) -or [DtdZero8ModelUi]::ButtonEnabled($hwnd,401) -or
               [DtdCpuWindow]::PlayState($hwnd) -or [DtdZero8ModelUi]::EngineFrameEcho($hwnd,$id,$tid) -ne 0){throw 'Authored motion import/history/zero failed.'}
            [DtdZero8RangeUi]::SetRange($hwnd,$id,$tid)
            if(![DtdZero8RangeUi]::RangesEnabled($hwnd,$id,$tid)){throw 'Expected stopped range controls.'}
            [DtdCpuWindow]::SetPlayState($hwnd,$true)
            $clock.Restart()
            $activeWitness=$false
            do {
                Assert-Identity
                [DtdZero8ModelUi]::Verify($hwnd,$id,$tid)
                if(![DtdZero8ModelUi]::NoOwnedModal($hwnd,$id)){throw 'Unexpected owned modal during normal playback.'}
                $play=[DtdCpuWindow]::PlayState($hwnd)
                $enabled=[DtdZero8RangeUi]::RangesEnabled($hwnd,$id,$tid)
                if($play -and !$enabled){$activeWitness=$true}
                if($activeWitness -and !$play -and $enabled){break}
                Start-Sleep -Milliseconds 40
            }while($clock.ElapsedMilliseconds -lt 15000)
            if(!$activeWitness -or $play -or !$enabled){throw 'No actual native play then automatic stop across 0..130.'}
            Start-Sleep -Milliseconds 180
            Assert-Selected
            $heldFrame=[DtdZero8ModelUi]::EngineFrameEcho($hwnd,$id,$tid)
            if([DtdCpuWindow]::PlayState($hwnd)){throw 'Actual stop unavailable.'}
            $lo=[Diagnostics.Stopwatch]::GetTimestamp()
            Start-Sleep -Milliseconds 600
            $hi=[Diagnostics.Stopwatch]::GetTimestamp()
            Assert-Selected
            if([DtdCpuWindow]::PlayState($hwnd) -or [DtdZero8ModelUi]::EngineFrameEcho($hwnd,$id,$tid) -ne $heldFrame){throw 'Stopped frame changed.'}
            if(![DtdPublicWindow]::PostPoseClose($hwnd,$id)){throw 'Owned close unavailable.'}
            $clock.Restart();$confirmed=$false
            while(!$app.WaitForExit(70)){
                if($clock.ElapsedMilliseconds -gt 8500){throw 'Expected clean owned close timed out.'}
                if(!$confirmed){$confirmed=[DtdPublicWindow]::ConfirmOwnedPoseQuit($hwnd,$id)}
            }
            if(!$confirmed -or $app.ExitCode -ne 0){throw 'Unsaved authored state was not discarded cleanly.'}
            Assert-Pin $pmx $pmxPin
            Assert-Pin $vmd $vmdPin[$mode]
            Assert-Pin $exe ($exePin.ToLowerInvariant())
            $tape=Join-Path $case 'zero8-opportunity.bin'
            if (!(Test-Path -LiteralPath $tape -PathType Leaf) -or (Get-Item -LiteralPath $tape).Length -gt 77896) {
                $reason=Join-Path $case 'zero8-status.bin'
                if (Test-Path -LiteralPath $reason -PathType Leaf) {
                    & python (Join-Path $PSScriptRoot 'qualify_zero8_closed_reason.py') $reason $nonce $id $tid $mode
                }
                throw 'No qualified stock opportunity tape; do not attribute performance.'
            }
            $json=& python (Join-Path $PSScriptRoot 'qualify_zero8_opportunity.py') $tape $nonce $id $tid $mode $hz $lo $hi
            $r=$json | ConvertFrom-Json
            if(!$r.qualified){throw 'Stock counts not qualified.'}
            $results.Add(@{mode=$modes[$mode];opportunity=$r})
        } finally {
            if($app -and !$app.HasExited){$app.Kill();$null=$app.WaitForExit(3000)}
            foreach($f in $hold){$f.Dispose()}
        }
    }
    $results.ToArray()|ConvertTo-Json -Depth 6 -AsArray -Compress
} finally {
    foreach($k in $keys){[Environment]::SetEnvironmentVariable($k,$saved[$k],'Process')}
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
