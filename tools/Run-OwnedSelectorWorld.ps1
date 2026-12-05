param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Owned hosted Windows only.' }
$w=(Resolve-Path -LiteralPath $Workspace).Path
$exe=Join-Path $w 'source/out/ci/build/Release/MikuDanceStudio.exe'
$root=Join-Path $env:RUNNER_TEMP ('dtd-owned-selector-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$keys=@('DTD_SELECTOR_WORLD_CASE','DTD_SELECTOR_WORLD_MODE','DTD_SELECTOR_WORLD_NONCE')
$saved=@{}
foreach ($k in $keys) {$saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
foreach ($name in 'DtdPublicWindow.multi.cs','DtdCpuWindow.owned-vmd.cs','DtdSelectorOwnedUi.cs') { $null=Add-Type -Path (Join-Path $PSScriptRoot $name) }
$pin=@{'stable'='70caccf9ffa15a6734e9da0c38931f9e55cfc027e9c7a0eb3f8970296feaad38';
       'alternating'='d51b78703a72d675106719aac7145019bfedb09e1b17338c933f558c56581ee0';
       'target'='1f97aa78cf6a96cd3f50e2efab5a665e40231cb1cef7df55a7c1075d625cbb66';
       'subject'='9abda815059b58c356a11188678be3fd137c263bdc99c852cb54610a7195ccaa'}
$results=@{}
$pe=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
$lastBirth=0
function Read-OwnedPin($path,$sha) {
    $f=Get-Item -LiteralPath $path
    if ($f -isnot [IO.FileInfo] -or $f.LinkType -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sha) { throw 'Selector owned asset changed.' }
}
try {
    foreach ($mode in 'stable','alternating') {
        $case=Join-Path $root $mode
        $null=& python (Join-Path $PSScriptRoot 'write_owned_selector.py') $case $mode
        $pmm=Join-Path $case "selector-$mode.pmm"
        $mp=@{$pmm=$pin[$mode];(Join-Path $case 'SelectorTarget.pmx')=$pin.target;(Join-Path $case 'SelectorSubject.pmx')=$pin.subject}
        $hold=[Collections.Generic.List[IO.FileStream]]::new()
        $proc=$null
        try {
            foreach ($name in $mp.Keys) {
                Read-OwnedPin $name $mp[$name]
                $hold.Add([IO.File]::Open($name,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
                Read-OwnedPin $name $mp[$name]
            }
            if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -cne $pe) { throw 'Owned selector executable changed.' }
            $nonce=[guid]::NewGuid().ToString('N')
            $env:DTD_SELECTOR_WORLD_CASE=$case
            $env:DTD_SELECTOR_WORLD_MODE=if($mode -ceq 'stable'){'0'}else{'1'}
            $env:DTD_SELECTOR_WORLD_NONCE=$nonce
            Write-Host ('Owned authored external-parent phase: '+$mode)
            $proc=Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -ArgumentList ('"{0}"' -f $pmm) -PassThru
            $id=[uint32]$proc.Id
            $birth=$proc.StartTime.ToUniversalTime().ToFileTimeUtc()
            if ($birth -le $lastBirth) { throw 'Selector process chronology invalid.' }
            $lastBirth=$birth
            $clock=[Diagnostics.Stopwatch]::StartNew()
            $tid=0;$asked=$false
            do {
                $proc.Refresh()
                if($proc.HasExited){throw 'Owned project startup did not stay open.'}
                $null=[DtdPublicWindow]::AcknowledgeNoAudio($id)
                $hwnd=[DtdPublicWindow]::FindEditor($id)
                if ($hwnd -ne [IntPtr]::Zero) {
                    $tid=[DtdPublicWindow]::EditorThread($hwnd,$id)
                    if ($tid -ne 0) {
                        $null=[DtdPublicWindow]::SetForegroundWindow($hwnd)
                        if ([DtdSelectorOwnedUi]::Ready($hwnd,$id,$tid,[IO.Path]::GetFileName($pmm))) {
                            $menu=[DtdPublicWindow]::PoseMenuState($hwnd,$id)
                            if ($menu -ceq 'ready') {break}
                            if ($menu -ceq 'mme-checked' -and !$asked) {
                                $asked=$true
                                if (![DtdPublicWindow]::EmptyModeValid($hwnd,$id,$true)) {throw 'Owned selector MME control failed.'}
                            }
                        }
                    }
                }
                Start-Sleep -Milliseconds 50
            } while($clock.Elapsed.TotalSeconds -lt 20)
            function Assert-CaseEditor {
                $proc.Refresh()
                if($proc.HasExited -or $proc.StartTime.ToUniversalTime().ToFileTimeUtc() -ne $birth -or
                   ![DtdSelectorOwnedUi]::Ready($hwnd,$id,$tid,[IO.Path]::GetFileName($pmm)) -or
                   [DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready') {throw 'Owned current project or normal UI is unavailable.'}
            }
            Assert-CaseEditor
            if([DtdCpuWindow]::PlayState($hwnd)){throw 'Selector loaded in unexpected playback state.'}
            $outer=[Collections.Generic.List[object]]::new()
            foreach ($frame in 10,11,12) {
                for($repeat=0; $repeat -lt 2; ++$repeat) {
                    Assert-CaseEditor
                    $q0=[Diagnostics.Stopwatch]::GetTimestamp()
                    [DtdSelectorOwnedUi]::Seek($hwnd,$id,$tid,$frame)
                    $q1=[Diagnostics.Stopwatch]::GetTimestamp()
                    if($q0 -ge $q1){throw 'Owned selector seek did not have a bounded synchronous envelope.'}
                    $outer.Add(@{frame=$frame;q0=$q0;q1=$q1})
                    [DtdSelectorOwnedUi]::RequestOwnedPaint($hwnd,$id,$tid,[IO.Path]::GetFileName($pmm))
                    Start-Sleep -Milliseconds 170
                }
            }
            Assert-CaseEditor
            $q0=[Diagnostics.Stopwatch]::GetTimestamp()
            [DtdSelectorOwnedUi]::Seek($hwnd,$id,$tid,6)
            $q1=[Diagnostics.Stopwatch]::GetTimestamp()
            if($q0 -ge $q1){throw 'Owned selector pre-play seek had no native envelope.'}
            $outer.Add(@{frame=6;q0=$q0;q1=$q1})
            Start-Sleep -Milliseconds 115
            Assert-CaseEditor
            [DtdSelectorOwnedUi]::SetRange($hwnd,$id,$tid)
            [DtdCpuWindow]::SetPlayState($hwnd,$true)
            Start-Sleep -Milliseconds 700
            Assert-CaseEditor
            if([DtdCpuWindow]::PlayState($hwnd)){[DtdCpuWindow]::SetPlayState($hwnd,$false)}
            # Short bounded playback may already have stopped at its authored end.
            # The independent same-UI-thread recorder must still prove actual normal playback.
            Start-Sleep -Milliseconds 250
            Assert-CaseEditor
            if([DtdCpuWindow]::PlayState($hwnd)){throw 'Owned playback did not stop normally.'}
            if(![DtdPublicWindow]::PostPoseClose($hwnd,$id) -or !$proc.WaitForExit(4500) -or $proc.ExitCode -ne 0) {throw 'Expected clean original project shutdown.'}
            foreach ($name in $mp.Keys) {Read-OwnedPin $name $mp[$name]}
            if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -cne $pe) {throw 'Owned selector executable changed after use.'}
            $result=Join-Path $case 'selector-world.bin'
            if(!(Test-Path -LiteralPath $result -PathType Leaf)){throw 'No native external-parent world receipt.'}
            $scope=Join-Path $case 'owned-seeks.json'
            @{frequency=[Diagnostics.Stopwatch]::Frequency;pid=$id;tid=$tid;commands=$outer.ToArray()} |
                ConvertTo-Json -Compress -Depth 4 | Set-Content -LiteralPath $scope -Encoding utf8NoBOM
            $results[$mode]=@{path=$result;nonce=$nonce;pid=$id;tid=$tid;scope=$scope}
        } finally {
            if($proc -and !$proc.HasExited){ $proc.Kill(); $null=$proc.WaitForExit(3000) }
            foreach($f in $hold){$f.Dispose()}
        }
    }
    $a=$results.stable; $b=$results.alternating
    & python (Join-Path $PSScriptRoot 'qualify_selector_native.py') $a.path $a.nonce $a.pid $a.tid $a.scope $b.path $b.nonce $b.pid $b.tid $b.scope
} finally {
    foreach($k in $keys){[Environment]::SetEnvironmentVariable($k,$saved[$k],'Process')}
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
