#requires -Version 7.2
param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or ![Environment]::Is64BitProcess -or !$env:RUNNER_TEMP -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Owned hosted Windows only.' }
$w=(Resolve-Path -LiteralPath $Workspace).Path
$temp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
if (!$w.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase)) { throw 'Wrong native build workspace.' }
$root=Join-Path $env:RUNNER_TEMP ('dtd-owned-v1-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixture=Join-Path $root 'fixture'
$out=Join-Path $root 'comparison'
$exe=Join-Path $w 'source/out/ci/build/Release/MikuDanceStudio.exe'
. (Join-Path $PSScriptRoot 'Invoke-DtdVmd1OwnedEditor.ps1')
. (Join-Path $PSScriptRoot 'Invoke-DtdVmd1TwoCase.ps1')
try {
    $null=& python (Join-Path $PSScriptRoot 'stage_owned_vmd1.py') (Join-Path $PSScriptRoot 'make_fresh_owned_vmd1.py') (Join-Path $PSScriptRoot 'make_sections.py') $fixture
    $pe=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    Invoke-DtdVmd1TwoCase -FixtureDirectory $fixture -Executable $exe -PinnedPeSha256 $pe -PrivateOutput $out -RunNativeDiagnostic
    & python (Join-Path $PSScriptRoot 'qualify_owned_vmd1.py') $out
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
