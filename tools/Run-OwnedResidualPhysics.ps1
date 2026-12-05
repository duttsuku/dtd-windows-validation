param(
    [Parameter(Mandatory)][string]$Workspace,
    [Parameter(Mandatory)][string]$SmokeScript,
    [Parameter(Mandatory)][string]$FixtureDirectory
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'This candidate only runs in a disposable hosted Windows runner.'
}
$w=(Resolve-Path -LiteralPath $Workspace).Path
$smoke=(Resolve-Path -LiteralPath $SmokeScript).Path
$fixture=(Resolve-Path -LiteralPath $FixtureDirectory).Path
$own=Join-Path $w 'public-cpu-fixture'
if (Test-Path -LiteralPath $own) { throw 'Supply a fresh build workspace with no CPU fixture directory.' }
$nonce=[guid]::NewGuid().ToString('N')
$temp=Join-Path $env:RUNNER_TEMP ('dtd-owned-physics-'+$nonce)
$null=New-Item -ItemType Directory -Path $temp
$staged=$false
$vars=@('DTD_RESIDUAL_NONCE','DTD_RESIDUAL_OWNED_PMX','DTD_RESIDUAL_OUTPUT')
$old=@{}
foreach ($name in $vars) { $old[$name]=[Environment]::GetEnvironmentVariable($name,'Process') }
try {
    $pmxHash='05acf8f290ef7b230b708cb8ef9aa7c641e5a92ff7581934a5ad51d00c69f9d5'
    $vmdHash='da87b54443479c5b560a3df26c8e29deaf3fdade9f1321ffb5dba5c59fb5f92d'
    $pmx=Join-Path $own 'grid-24576.pmx'
    $vmd=Join-Path $own 'shared-loop.vmd'
    $null=New-Item -ItemType Directory -Path $own
    $staged=$true
    Copy-Item -LiteralPath (Join-Path $fixture 'owned-idle-bone-24576.pmx') -Destination $pmx
    Copy-Item -LiteralPath (Join-Path $fixture 'shared-loop.vmd') -Destination $vmd
    function Assert-Fixture {
        if ((Get-FileHash -LiteralPath $pmx).Hash.ToLowerInvariant() -cne $pmxHash -or
            (Get-FileHash -LiteralPath $vmd).Hash.ToLowerInvariant() -cne $vmdHash) {
            throw 'Owned fixture was not reproduced or changed.'
        }
    }
    Assert-Fixture
    $env:DTD_RESIDUAL_NONCE=$nonce
    $env:DTD_RESIDUAL_OWNED_PMX=$pmx
    $tape=Join-Path $temp 'physics-local.csv'
    $env:DTD_RESIDUAL_OUTPUT=$tape
    # Existing ResidualScout validates interactive rendering and independently
    # verifies stopped/play CPU windows. No pulse in the measured phase.
    & $smoke -Workspace $w -PoseDirectory $temp -ResidualScout -PmxCpuOnly -CpuGrid $pmx -CpuMotion $vmd
    Assert-Fixture
    if (!(Test-Path -LiteralPath $tape -PathType Leaf)) {
        throw 'No sealed native physics capture; file absent after owned child exit.'
    }
    $window=Get-Content -LiteralPath (Join-Path $temp 'window.json') -Raw | ConvertFrom-Json
    $phases=@($window.residual_windows)
    if ($phases.Count -ne 3 -or $phases[1].label -cne 'ray-off-stopped') {
        throw 'Independent normal-mode play/stop/play phases missing.'
    }
    $phase=$phases[1]
    $inputPath=Join-Path $temp 'phase.json'
    @{playing=$false;frequency=$window.frequency;begin=$phase.inner_begin;end=$phase.inner_end} |
        ConvertTo-Json -Compress | Set-Content -LiteralPath $inputPath -Encoding ascii
    python (Join-Path $PSScriptRoot 'summarize_native_residual.py') $tape --nonce $nonce --pid $window.pid --tid $window.window_tid --phase-json $inputPath
    $seconds=($phase.outer_end-$phase.outer_begin)/$window.frequency
    if ($seconds -le 0 -or $phase.process_cpu -lt 0) { throw 'Invalid independent stopped process counters.' }
    Write-Host ('Stopped independent logical CPU equivalent: '+[math]::Round($phase.process_cpu/$seconds,4))
} finally {
    foreach ($name in $vars) { [Environment]::SetEnvironmentVariable($name,$old[$name],'Process') }
    if ($staged) { Remove-Item -LiteralPath $own -Recurse -Force }
    Remove-Item -LiteralPath $temp -Recurse -Force
}
