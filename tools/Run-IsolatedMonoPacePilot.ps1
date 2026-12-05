#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Workspace,
    [int]$ViewportWidth=0,
    [int]$ViewportHeight=0,
    [switch]$EnableHostedPacingDiagnostic
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$EnableHostedPacingDiagnostic -or !$IsWindows -or ![Environment]::Is64BitProcess -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    $env:RUNNER_OS -cne 'Windows' -or $env:GITHUB_REPOSITORY -cne 'duttsuku/dtd-windows-validation' -or
    $env:GITHUB_REF_NAME -cne 'diagnostics/pacing-mono-20261206') {
    throw 'owned_pacing_preflight_environment'
}
$temp=[IO.Path]::GetFullPath($env:RUNNER_TEMP)
$build=(Resolve-Path -LiteralPath $Workspace).Path
if(!$build.StartsWith($temp.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){
    throw 'owned_pacing_preflight_build_root'
}
$release=(Resolve-Path -LiteralPath (Join-Path $build 'source/out/ci/build/Release')).Path
$src=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'stock-pace-owned')).Path
$root=Join-Path $temp ('dtd-pacing-preflight-'+[Guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
function Sha([string]$p) { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() }
try {
    $files=@(Get-ChildItem -LiteralPath $release -File -Force -Recurse |
        Where-Object { $_.Extension -cin @('.dll','.fx','.fxh','.xml','.txt') -or $_.Name -ceq 'MikuDanceStudio.exe' } |
        Sort-Object FullName -CaseSensitive)
    if($files.Count -lt 2 -or $files.Count -gt 100 -or
       (Get-ChildItem -LiteralPath $release -Force -Recurse | Where-Object {
        $_.Attributes -band [IO.FileAttributes]::ReparsePoint } | Select-Object -First 1)){
        throw 'owned_pacing_preflight_runtime_shape'
    }
    $runtime=[ordered]@{schema='DTD-owned-runtime/1';files=@(
        foreach($file in $files){
            [ordered]@{path=([IO.Path]::GetRelativePath($release,$file.FullName).Replace('\','/'));sha256=(Sha $file.FullName)}
        }
    )}
    $runtimePath=Join-Path $root 'runtime.json'
    $utf8=[Text.UTF8Encoding]::new($false)
    [IO.File]::WriteAllText($runtimePath,($runtime|ConvertTo-Json -Depth 6 -Compress),$utf8)
    $pe=Sha (Join-Path $release 'MikuDanceStudio.exe')
    if($pe -cne ($runtime.files|Where-Object path -ceq 'MikuDanceStudio.exe').sha256 -or
       @($runtime.files|Where-Object path -ceq 'Data/MMDxShow.dll').Count -ne 1){
        throw 'owned_pacing_preflight_runtime_required'
    }
    $inv=@(Get-CimInstance -ClassName Win32_VideoController |
           ForEach-Object { "$($_.PNPDeviceID)|$($_.Name)|$($_.DriverVersion)" } | Sort-Object -CaseSensitive)
    if($inv.Count -lt 1){throw 'owned_pacing_preflight_adapter_inventory'}
    $adapterDigest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($utf8.GetBytes(($inv -join "`n")))).ToLowerInvariant()
    $fixture=Join-Path $root 'fixture'
    & python (Join-Path $src 'make_pacing_fixture.py') $fixture
    $summary=Join-Path $root 'summary.json'
    $argsStable=@{
        ExpectedRunId=$env:GITHUB_RUN_ID;ExpectedRunAttempt=[uint32]$env:GITHUB_RUN_ATTEMPT
        ExpectedHead=$env:GITHUB_SHA;ExpectedJob=$env:GITHUB_JOB;RuntimeRoot=$release
        RuntimeManifest=$runtimePath;RuntimeManifestSha256=(Sha $runtimePath);ExpectedPeSha256=$pe
        FixtureDirectory=$fixture;OwnerHelpers=(Join-Path $PSScriptRoot 'core01-native-draw')
        ExpectedAdapterInventorySha256=$adapterDigest;SummaryPath=$summary
        ViewportWidth=$ViewportWidth;ViewportHeight=$ViewportHeight;RawBranch=1
    }
    $env:DTD_PACING_MONO_PILOT='1'
    try {
        & (Join-Path $src 'Run-OwnedMonoPacingPilot.ps1') @argsStable
    } finally {
        [Environment]::SetEnvironmentVariable('DTD_PACING_MONO_PILOT',$null,'Process')
    }
    $result=Get-Content -LiteralPath $summary -Raw | ConvertFrom-Json
    if ($result.schema -cne 'DTD-stock-pacing-mono-preflight/1' -or !$result.hosted_only -or
        $result.status -cnotin @('owned_stock_pacing_common_pilot_ready','owned_stock_pacing_pilot_not_qualified')){
        throw 'owned_mono_pacing_envelope'
    }
    Write-Host ($result|ConvertTo-Json -Depth 6 -Compress)
    if($result.status -cne 'owned_stock_pacing_common_pilot_ready'){throw 'owned_mono_pacing_unqualified'}

} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
