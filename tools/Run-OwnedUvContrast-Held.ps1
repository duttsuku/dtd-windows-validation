param([Parameter(Mandatory)][string]$Workspace,[switch]$EnableHeldUvContrast)
if (!$EnableHeldUvContrast) { throw 'Held alternate UV case requires deliberate opt-in.' }
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
 throw 'Owned hosted UI fixture only.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$temp=(Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path.TrimEnd('\')+'\'
if (!$work.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected runner directory.' }
$case=[IO.Path]::GetFullPath((Join-Path $work 'owned-uv-contrast-pose'))
$gen=Join-Path $work 'owned-uv-contrast-fixtures'
foreach ($name in 'model','effect','renders') {
  $dir=Join-Path $work $name
  if (Test-Path -LiteralPath $dir) { throw 'Own fresh color fixture directories required.' }
}
$null=New-Item -ItemType Directory -Path $case
$old=[Environment]::GetEnvironmentVariable('DTD_OWNED_UV_CONTRAST_SCOPE','Process')
$direct=[Environment]::GetEnvironmentVariable('DTD_DIRECT_THREAD_PROBE','Process')
try {
  $null=& python (Join-Path $PSScriptRoot 'make_owned_uv_contrast.py') (Join-Path $PSScriptRoot 'make_owned_uv_colors.py') --output $gen
  foreach ($name in 'model','effect','renders') { $null=New-Item -ItemType Directory -Path (Join-Path $work $name) }
  $model=Join-Path $work 'model/UvContrastProbe.pmx'
  $fx=Join-Path $work 'effect/UvContrastProbe.fx'
  Move-Item -LiteralPath (Join-Path $gen 'model/UvContrastProbe.pmx') -Destination $model
  Move-Item -LiteralPath (Join-Path $gen 'effect/UvContrastProbe.fx') -Destination $fx
  $env:DTD_OWNED_UV_CONTRAST_SCOPE='1'
  $env:DTD_DIRECT_THREAD_PROBE='0'
  & "$PSScriptRoot/Smoke-PublicDTD-UvContrastHeld.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model
  $w=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
  if ($w.owned_uv_contrast_captured -ne $true) { throw 'No complete held authored UV contrast capture.' }
  python (Join-Path $PSScriptRoot 'qualify_owned_uv_contrast.py') (Join-Path $work 'renders')
} finally {
  [Environment]::SetEnvironmentVariable('DTD_OWNED_UV_CONTRAST_SCOPE',$old,'Process')
  [Environment]::SetEnvironmentVariable('DTD_DIRECT_THREAD_PROBE',$direct,'Process')
  foreach ($name in 'model','effect','renders','owned-uv-contrast-pose','owned-uv-contrast-fixtures') {
     $p=Join-Path $work $name
     if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
  }
}
