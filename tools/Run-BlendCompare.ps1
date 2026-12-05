param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'Disposable GitHub-hosted Windows runner is required.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$root=Join-Path $env:RUNNER_TEMP ('dtd-blend-'+[guid]::NewGuid().ToString('N'))
$fixture=Join-Path $root 'fixture'
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
$null=New-Item -ItemType Directory -Path $root
$envNames=@('DTD_VALIDATION_BLEND_MODE','DTD_VALIDATION_BLEND_FILE','DTD_VALIDATION_BLEND_VISUAL_DIR','DTD_DIRECT_THREAD_PROBE')
$saved=@{}
foreach ($n in $envNames) { $saved[$n]=[Environment]::GetEnvironmentVariable($n,'Process') }
function Read-Hash([string]$Path) {
    $file=Get-Item -LiteralPath $Path
    if ($file -isnot [IO.FileInfo] -or $file.LinkType -or $file.Length -le 0) { throw 'Missing or invalid private blend runner file.' }
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
try {
    $null=& python "$PSScriptRoot/make_public_blend_fixture.py" $fixture
    $motion=Join-Path $fixture 'shared-loop.vmd'
    $opaque=Join-Path $fixture 'opaque.pmx'
    $trans=Join-Path $fixture 'translucent.pmx'
    $h=@{exe=(Read-Hash $exe);opaque=(Read-Hash $opaque);trans=(Read-Hash $trans);vmd=(Read-Hash $motion)}
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $manifest=@{}
    foreach ($name in 'opaque-a1','opaque-a2','trans-a1','trans-b','trans-a2') {
        $case=Join-Path $root $name
        $null=New-Item -ItemType Directory -Path $case
        $mode=if ($name -ceq 'trans-b') { '1' } else { '0' }
        $model=if ($name.StartsWith('opaque',[StringComparison]::Ordinal)) {$opaque} else {$trans}
        $expected=if ($model -ceq $opaque) {$h.opaque} else {$h.trans}
        if ((Read-Hash $exe) -cne $h.exe -or (Read-Hash $model) -cne $expected -or (Read-Hash $motion) -cne $h.vmd) {
            throw 'Same-EXE and exact fixture precondition failed.'
        }
        $env:DTD_VALIDATION_BLEND_MODE=$mode
        $env:DTD_VALIDATION_BLEND_FILE=Join-Path $case 'blend-native.csv'
        $env:DTD_VALIDATION_BLEND_VISUAL_DIR=$case
        Write-Host "Owned blend control: $name"
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion
        $manifest[$name]=@{exe=(Read-Hash $exe);pmx=(Read-Hash $model);vmd=(Read-Hash $motion);
            blend=(Read-Hash (Join-Path $case 'blend-native.csv'));pipeline=(Read-Hash (Join-Path $case 'pipeline.csv'))}
    }
    $manifest | ConvertTo-Json -Depth 5 -Compress | Set-Content -LiteralPath (Join-Path $root 'checks.json') -Encoding utf8
    $hashes=$h | ConvertTo-Json -Compress
    python "$PSScriptRoot/reduce_public_blend_compare.py" $root $hashes
} finally {
    foreach ($n in $envNames) { [Environment]::SetEnvironmentVariable($n,$saved[$n],'Process') }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
