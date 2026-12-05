param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Owned hosted Windows only.' }
$w=(Resolve-Path -LiteralPath $Workspace).Path
$root=Join-Path $env:RUNNER_TEMP ('dtd-vmd-sections-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$exo=Join-Path $w 'source/out/ci/build/Release/MikuDanceStudio.exe'
$fixture=Join-Path $root 'fixture'
$private=Join-Path $root 'private'
. (Join-Path $PSScriptRoot 'owned-supervisor.ps1')
. (Join-Path $PSScriptRoot 'Invoke-DtdMultiObserve.ps1')
try {
    $null=& python (Join-Path $PSScriptRoot 'make_sections.py') --out $fixture
    Invoke-DtdMultiOwnedSupervisor -RunNativeDiagnostic -FixtureDirectory $fixture -Executable $exo -PrivateRoot $private -Observe {
        param($ctx)
        Write-Host ('Owned multi-section editor phase: generated case '+[int]$ctx.mode)
        Invoke-DtdMultiObserve -Context $ctx
    }
    & python (Join-Path $PSScriptRoot 'observe_join.py') $private
} finally {
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
