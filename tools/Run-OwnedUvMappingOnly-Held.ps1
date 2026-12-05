param([Parameter(Mandatory)][string]$Workspace,[switch]$EnableHeldMappingOnly)
if (!$EnableHeldMappingOnly) { throw 'Held mapping only: no implicit launch.' }
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
 throw 'Owned hosted UI fixture only.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$temp=(Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path.TrimEnd('\')+'\'
if (!$work.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected runner directory.' }
$case=[IO.Path]::GetFullPath((Join-Path $work 'owned-uv-color-pose'))
$gen=Join-Path $work 'owned-uv-color-fixtures'
foreach ($name in 'model','effect','renders') {
  $dir=Join-Path $work $name
  if (Test-Path -LiteralPath $dir) { throw 'Own fresh color fixture directories required.' }
}
$null=New-Item -ItemType Directory -Path $case
$old=[Environment]::GetEnvironmentVariable('DTD_OWNED_UV_COLOR_SCOPE','Process')
$oldMap=[Environment]::GetEnvironmentVariable('DTD_OWNED_UV_MAPPING_ONLY','Process')
$oldTrace=[Environment]::GetEnvironmentVariable('DTD_OWNED_UV_MAPPING_TRACE_ROOT','Process')
$direct=[Environment]::GetEnvironmentVariable('DTD_DIRECT_THREAD_PROBE','Process')
try {
  $null=& python (Join-Path $PSScriptRoot 'make_owned_uv_colors.py') --output $gen
  foreach ($name in 'model','effect','renders') { $null=New-Item -ItemType Directory -Path (Join-Path $work $name) }
  $model=Join-Path $work 'model/UvColorProbe.pmx'
  $fx=Join-Path $work 'effect/UvColorProbe.fx'
  Move-Item -LiteralPath (Join-Path $gen 'UvColorProbe.pmx') -Destination $model
  Move-Item -LiteralPath (Join-Path $gen 'UvColorProbe.fx') -Destination $fx
  $env:DTD_OWNED_UV_COLOR_SCOPE='1'
  $env:DTD_OWNED_UV_MAPPING_ONLY='1'
  $env:DTD_OWNED_UV_MAPPING_TRACE_ROOT=$work
  $env:DTD_DIRECT_THREAD_PROBE='0'
  & "$PSScriptRoot/Smoke-PublicDTD-MappingHeld.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model
  $w=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
  if ($w.owned_uv_mapping_only_completed -ne $true) { throw 'No complete held owned mapping contrast.' }
} finally {
  [Environment]::SetEnvironmentVariable('DTD_OWNED_UV_COLOR_SCOPE',$old,'Process')
  [Environment]::SetEnvironmentVariable('DTD_OWNED_UV_MAPPING_ONLY',$oldMap,'Process')
  [Environment]::SetEnvironmentVariable('DTD_OWNED_UV_MAPPING_TRACE_ROOT',$oldTrace,'Process')
  [Environment]::SetEnvironmentVariable('DTD_DIRECT_THREAD_PROBE',$direct,'Process')
  foreach ($name in 'model','effect','renders','owned-uv-color-pose','owned-uv-color-fixtures') {
     $p=Join-Path $work $name
     if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
  }
}
