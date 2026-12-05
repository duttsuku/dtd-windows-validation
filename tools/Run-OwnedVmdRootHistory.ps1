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
$root=Join-Path $env:RUNNER_TEMP ('dtd-repr-vmd-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixture=Join-Path $root 'fixture'
$out=Join-Path $root 'admission'
$exe=Join-Path $w 'source/out/ci/build/Release/MikuDanceStudio.exe'
. (Join-Path $PSScriptRoot 'Invoke-DtdRepresentativeAdmissionEditor.ps1')
. (Join-Path $PSScriptRoot 'Invoke-DtdRepresentativeAdmission.ps1')
try {
    $null=& python (Join-Path $PSScriptRoot 'make_owned_vmd_diversity_18k.py') --out $fixture
    $pe=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    Invoke-DtdRepresentativeAdmission -FixtureDirectory $fixture -Executable $exe -PinnedPeSha256 $pe -PrivateOutput $out -RunNativeAdmission -RunRootWitness
    $vmd=Join-Path $fixture 'owned-diverse-18k-motion.vmd'
    & python (Join-Path $PSScriptRoot 'seal_representative_admission.py') $out $exe $vmd
    if ($LASTEXITCODE -ne 0) { throw 'Representative route did not qualify: no timed arms launched.' }
    & python (Join-Path $PSScriptRoot 'reduce_owned_root_history.py') $out $exe $vmd
    if ($LASTEXITCODE -ne 0) {throw 'Native Root history did not qualify.'}
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
