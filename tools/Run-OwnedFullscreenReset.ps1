param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Owned hosted Windows only.' }
$w=(Resolve-Path -LiteralPath $Workspace).Path
$exe=Join-Path $w 'source/out/ci/build/Release/MikuDanceStudio.exe'
$root=Join-Path $env:RUNNER_TEMP ('dtd-owned-reset-'+[guid]::NewGuid().ToString('N'))
$fixtureRoot=Join-Path $root 'fixture'
$case=Join-Path $root 'case'
$null=New-Item -ItemType Directory -Path $root,$fixtureRoot,$case
$keys=@('DTD_OWNED_FULLSCREEN_RESET_TAPE','DTD_OWNED_FULLSCREEN_RGB_DIR','DTD_OWNED_FULLSCREEN_GREEN_PMX','DTD_OWNED_ISOLATED_DESKTOP')
$saved=@{}
foreach($k in $keys){$saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
$proc=$null;$held=$null
try {
    $null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdPublicWindow.multi.cs')
    . (Join-Path $PSScriptRoot 'dtd-owned-fullscreen-reset-launcher.ps1')
    . (Join-Path $PSScriptRoot 'dtd-owned-fullscreen-rgb-adapter.ps1')
    $null=& python (Join-Path $PSScriptRoot 'make_owned_fullscreen_green.py') $fixtureRoot
    $fixture=Join-Path $fixtureRoot 'dtd-fullscreen-green.pmx'
    $fixtureSha='2b93f2de733994cd8d060afc6b5bdd2268d8e04d448244298cafdd23c5279a4c'
    $held=[IO.File]::Open($fixture,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    if ((Get-FileHash -LiteralPath $fixture -Algorithm SHA256).Hash.ToLowerInvariant() -cne $fixtureSha) {throw 'owned PMX mismatch'}
    $pe=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    $env:DTD_OWNED_FULLSCREEN_RESET_TAPE=Join-Path $case 'reset-observer.private'
    $env:DTD_OWNED_FULLSCREEN_RGB_DIR=$case
    $env:DTD_OWNED_FULLSCREEN_GREEN_PMX=$fixture
    $env:DTD_OWNED_ISOLATED_DESKTOP='1'
    $proc=Start-Process -FilePath $exe -WorkingDirectory ([IO.Path]::GetDirectoryName($exe)) -ArgumentList ('"{0}"' -f $fixture) -PassThru
    $id=[uint32]$proc.Id
    $birth=$proc.StartTime.ToUniversalTime().ToFileTimeUtc()
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $confirmed=$false;$asked=$false;$tid=0
    do {
        $proc.Refresh()
        if($proc.HasExited){throw 'owned application exited before the observation'}
        $null=[DtdPublicWindow]::AcknowledgeNoAudio($id)
        if(!$confirmed){$confirmed=[DtdPublicWindow]::ConfirmFixtureDialog($id,'Owned reset witness')}
        $hwnd=[DtdPublicWindow]::FindEditor($id)
        if ($confirmed -and $hwnd -ne [IntPtr]::Zero) {
            $tid=[DtdPublicWindow]::EditorThread($hwnd,$id)
            $null=[DtdPublicWindow]::SetForegroundWindow($hwnd)
            $mode=[DtdPublicWindow]::PoseMenuState($hwnd,$id)
            if ($mode -ceq 'ready' -and [DtdOwnedResetInput]::Focus($hwnd,$id,$tid)) {break}
            if ($mode -ceq 'mme-checked' -and !$asked) {
                $asked=$true
                if (![DtdPublicWindow]::EmptyModeValid($hwnd,$id,$true)) {throw 'owned fullscreen normal mode not available'}
            }
        }
        Start-Sleep -Milliseconds 55
    } while($clock.Elapsed.TotalSeconds -lt 22)
    if(!$confirmed -or !$tid -or ![DtdOwnedResetInput]::Focus($hwnd,$id,$tid) -or
       [DtdPublicWindow]::PoseMenuState($hwnd,$id) -cne 'ready') {
        throw 'owned isolated native viewport did not become ready'
    }
    $read=New-DtdNativeResetRasterCallback -OwnedCase $case
    # Baseline-only structural diagnostic. Do not call the full-screen or Escape route.
    $beforeQualified=$false
    try {
        $null=& $read $proc $hwnd 0 $tid
        $beforeQualified=$true
    } catch {
        Write-Host 'Owned native baseline raster did not qualify; inspecting bounded stage codes only.'
    }
    if ($proc.HasExited -or $proc.StartTime.ToUniversalTime().ToFileTimeUtc() -ne $birth) {throw 'editor generation changed'}
    $status=Join-Path $case 'baseline-status.private'
    if (!(Test-Path -LiteralPath $status -PathType Leaf)) {throw 'No baseline phase-native status receipt.'}
    & python (Join-Path $PSScriptRoot 'dtd-owned-fullscreen-baseline-enum-decode.py') $status
    @{status='owned_windowed_baseline_only';native_sample_qualified=$beforeQualified;fullscreen_requested=$false} |
        ConvertTo-Json -Compress | Write-Host
    if(![DtdPublicWindow]::PostPoseClose($hwnd,$id)){throw 'owned editor close command was unavailable'}
    $close=[Diagnostics.Stopwatch]::StartNew()
    while(!$proc.WaitForExit(80) -and $close.ElapsedMilliseconds -lt 4500) {
        $null=[DtdPublicWindow]::ConfirmOwnedPoseQuit($hwnd,$id)
    }
} finally {
    if($proc -and !$proc.HasExited){$proc.Kill();$null=$proc.WaitForExit(3000)}
    if($held){$held.Dispose()}
    foreach($k in $keys){[Environment]::SetEnvironmentVariable($k,$saved[$k],'Process')}
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
