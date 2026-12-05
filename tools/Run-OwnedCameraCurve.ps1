param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'Disposable hosted Windows camera profile required.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$root=Join-Path (Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path ('dtd-camera-owned-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixtures=Join-Path $root 'motion'
$modelRoot=Join-Path $work 'public-cpu-fixture'
$model=Join-Path $modelRoot 'grid-16256.pmx'
$envs=@('DTD_OWNED_CAMERA_IMPORT_TAPE','DTD_DIRECT_THREAD_PROBE','DTD_OWNED_CAMERA_CURVE_MOVES')
$saved=@{}
foreach ($k in $envs) { $saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process') }
try {
    $null=& python (Join-Path $PSScriptRoot 'make_public_dense_camera_fixture.py') $fixtures
    $null=& python (Join-Path $PSScriptRoot 'public_grid_90f69a4.py') $modelRoot
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $rows=@()
    $manifest=[ordered]@{}
    $exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
    $motion=Join-Path $fixtures 'camera-8000-asc.vmd'
    $binary=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    $motionSha=(Get-FileHash -LiteralPath $motion -Algorithm SHA256).Hash.ToLowerInvariant()
    foreach ($arm in 'off-a1','on-b','off-a2') {
        $case=Join-Path $root $arm
        $null=New-Item -ItemType Directory -Path $case
        $env:DTD_OWNED_CAMERA_IMPORT_TAPE=Join-Path $case 'camera-import.json'
        $vmd=Join-Path $fixtures 'camera-8000-asc.vmd'
        $env:DTD_OWNED_CAMERA_CURVE_MOVES=if ($arm -ceq 'on-b') {'1'} else {'0'}
        Write-Host "Owned camera curve arm: $arm"
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $vmd
        $window=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
        if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $binary -or
            (Get-FileHash -LiteralPath $motion -Algorithm SHA256).Hash.ToLowerInvariant() -cne $motionSha) { throw 'Camera curve input or EXE changed.' }
        $rows+=@($window)
        $manifest[$arm]=@{exe_sha256=$binary;motion_sha256=$motionSha;process_created_100ns=$window.process_created_100ns;pid=$window.pid;ui_tid=$window.window_tid}
    }
    if ($rows.Count -ne 3 -or @($rows.pid | Sort-Object -Unique).Count -ne 3 -or
        $rows[0].process_created_100ns -ge $rows[1].process_created_100ns -or $rows[1].process_created_100ns -ge $rows[2].process_created_100ns) {
        throw 'Camera curve arms did not use three fresh hosted editors.'
    }
    $manifest | ConvertTo-Json -Depth 6 -Compress | Set-Content -LiteralPath (Join-Path $root 'manifest.json') -Encoding utf8
    python (Join-Path $PSScriptRoot 'compare_owned_camera_curve.py') $root $exe $motion
} finally {
    foreach ($k in $envs) { [Environment]::SetEnvironmentVariable($k,$saved[$k],'Process') }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
