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
$envs=@('DTD_OWNED_CAMERA_IMPORT_TAPE','DTD_DIRECT_THREAD_PROBE')
$saved=@{}
foreach ($k in $envs) { $saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process') }
try {
    $null=& python (Join-Path $PSScriptRoot 'make_public_dense_camera_fixture.py') $fixtures
    $null=& python (Join-Path $PSScriptRoot 'public_grid_90f69a4.py') $modelRoot
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $rows=@()
    foreach ($direction in 'asc','desc') {
        $case=Join-Path $root $direction
        $null=New-Item -ItemType Directory -Path $case
        $env:DTD_OWNED_CAMERA_IMPORT_TAPE=Join-Path $case 'camera-import.json'
        $vmd=Join-Path $fixtures "camera-8000-$direction.vmd"
        Write-Host "Owned camera-only case: $direction"
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $vmd
        $window=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
        $rows+=@($window)
    }
    if ($rows.Count -ne 2 -or $rows[0].pid -eq $rows[1].pid -or $rows[0].process_created_100ns -ge $rows[1].process_created_100ns) {
        throw 'Camera cases did not use two fresh hosted editors.'
    }
    @{status='qualified_owned_camera_stock_comparison';comparisons=@($rows[0].camera_profile,$rows[1].camera_profile);
        limitation='Existing camera registration only; two authored input orders, not an optimization, FPS, or real camera assets.'} |
        ConvertTo-Json -Depth 8 -Compress
} finally {
    foreach ($k in $envs) { [Environment]::SetEnvironmentVariable($k,$saved[$k],'Process') }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
