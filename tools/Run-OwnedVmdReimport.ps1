param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {throw 'Owned hosted Windows only.'}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$root=Join-Path $env:RUNNER_TEMP ('dtd-pmm-reimport-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixture=Join-Path $root 'fixture'
$scope=Join-Path $root 'private'
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
. (Join-Path $PSScriptRoot 'owned-frame41-supervisor.ps1')
. (Join-Path $PSScriptRoot 'Invoke-DtdFrame41OwnedEditor.ps1')
try {
    $null=& python (Join-Path $PSScriptRoot 'make_sections.py') --out $fixture
    Invoke-DtdFrame41SeedAndReimport -FixtureDirectory $fixture -Executable $exe -PrivateOutput $scope -RunNativeDiagnostic
    & python (Join-Path $PSScriptRoot 'qualify_reimport.py') (Join-Path $scope 'comparison')
} finally {Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue}
