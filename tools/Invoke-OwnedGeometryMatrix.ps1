# Requires geometry probe and geometry harness overlays already applied in a
# disposable copy of the current public Windows runner. Not a workflow launcher.
param(
 [Parameter(Mandatory)][string]$Workspace,
 [Parameter(Mandatory)][string]$OverlayTools,
 [switch]$IncludeTriangles,
 [switch]$TriangleOnly
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) {
 throw 'Use only the disposable GitHub-hosted Windows runner.'
}
$exe=Join-Path $Workspace 'source/out/ci/build/Release/MikuDanceStudio.exe'
$exeHash=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
$owned=Join-Path $env:RUNNER_TEMP ('dtd-geometry-'+[Guid]::NewGuid().ToString('N').Substring(0,12))
$null=New-Item -ItemType Directory -Path $owned
$fixtures=Join-Path $owned 'fixtures'
$results=Join-Path $owned 'results'
$null=New-Item -ItemType Directory -Path $results
function Get-Digest([string]$Item) { (Get-FileHash -LiteralPath $Item -Algorithm SHA256).Hash.ToLowerInvariant() }
try {
 $fixtureArgs=@($fixtures)
 if ($TriangleOnly) { $fixtureArgs+='--triangles-only' } elseif ($IncludeTriangles) { $fixtureArgs+='--include-triangles' }
 python (Join-Path $PSScriptRoot 'geometry_fixture.py') @fixtureArgs | Out-Null
 $layout=Get-Content -LiteralPath (Join-Path $fixtures 'geometry.json') -Raw | ConvertFrom-Json
 $motion=Join-Path $fixtures $layout.motion
 $n=0
 $wall=[Diagnostics.Stopwatch]::StartNew()
 $order=if ($TriangleOnly) { @('A','T','A') } elseif ($IncludeTriangles) { @('A','V','A','T','A','M','A') } else { @('A','V','A','M','A') }
 if (($layout.order -join '|') -cne ($order -join '|')) { throw 'Fixture manifest is not the selected fixed suite.' }
 foreach ($mode in $order) {
  if ($wall.Elapsed.TotalSeconds -gt 180) { throw 'Geometry matrix startup overhead exceeded its three-minute dispatch budget.' }
  $n++
  $next=Join-Path $results ('case-'+$n)
  $null=New-Item -ItemType Directory -Path $next
  $info=$layout.cases.$mode
  $pmx=Join-Path $fixtures $info.name
  if ((Get-Digest $exe) -cne $exeHash -or (Get-Digest $pmx) -cne $info.sha256 -or
      (Get-Digest $motion) -cne $layout.vmd) { throw 'Geometry input changed before launch.' }
  Write-Host ("Geometry matrix case "+$n+" mode="+$mode+"; eight-second stopped/playing observations.")
  & (Join-Path $OverlayTools 'Smoke-PublicDTD.ps1') -Workspace $Workspace -PoseDirectory $next -ResidualScout -PmxCpuOnly -CpuGrid $pmx -CpuMotion $motion -GeometryMatrixFixture $fixtures
  if ((Get-Digest $exe) -cne $exeHash -or (Get-Digest $pmx) -cne $info.sha256 -or
      (Get-Digest $motion) -cne $layout.vmd) { throw 'Geometry input changed during launch.' }
  @{case=$mode;exe_sha256=$exeHash;pmx_sha256=$info.sha256;vmd_sha256=$layout.vmd} |
    ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $results ('case-'+$n+'.identity.json')) -Encoding utf8
 }
 python (Join-Path $PSScriptRoot 'geometry_summary.py') $fixtures $results $exeHash
} finally {
 # Only the wrapper's fresh owned capture directory; do not retain/publish raw tapes.
 Remove-Item -LiteralPath $owned -Recurse -Force -ErrorAction SilentlyContinue
}
