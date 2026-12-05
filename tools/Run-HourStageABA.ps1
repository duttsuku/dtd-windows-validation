param(
 [Parameter(Mandatory)][string]$Workspace,
 [Parameter(Mandatory)][string]$SmokeScript,
 [Parameter(Mandatory)][string]$FixtureDirectory,
 [ValidateSet('time','cycles','both')][string]$MeasuredClock='time'
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
 throw 'Only the isolated hosted Windows runner is supported.'
}
$workspace=(Resolve-Path -LiteralPath $Workspace).Path
$smoke=(Resolve-Path -LiteralPath $SmokeScript).Path
$fixture=(Resolve-Path -LiteralPath $FixtureDirectory).Path
$root=Join-Path $env:RUNNER_TEMP ('owned-hour-stage-aba-'+[Guid]::NewGuid().ToString('N'))
$own=Join-Path $workspace 'public-cpu-fixture'
if (Test-Path -LiteralPath $own) { throw 'Expected fresh build with no CPU fixtures.' }
$vars=@('DTD_RESIDUAL_NONCE','DTD_RESIDUAL_OWNED_PMX','DTD_RESIDUAL_OUTPUT','DTD_HOUR_STAGE_MODE','DTD_HOUR_STAGE_OUTPUT')
$old=@{}
foreach ($name in $vars) { $old[$name]=[Environment]::GetEnvironmentVariable($name,'Process') }
$staged=$false
try {
 $null=New-Item -ItemType Directory -Path $root
 $null=New-Item -ItemType Directory -Path $own
 $staged=$true
 $pmx=Join-Path $own 'grid-24576.pmx'
 $vmd=Join-Path $own 'shared-loop.vmd'
 Copy-Item -LiteralPath (Join-Path $fixture 'owned-idle-bone-24576.pmx') -Destination $pmx
 Copy-Item -LiteralPath (Join-Path $fixture 'shared-loop.vmd') -Destination $vmd
 function Assert-Owned {
   if ((Get-FileHash -LiteralPath $pmx).Hash.ToLowerInvariant() -cne '05acf8f290ef7b230b708cb8ef9aa7c641e5a92ff7581934a5ad51d00c69f9d5' -or
     (Get-FileHash -LiteralPath $vmd).Hash.ToLowerInvariant() -cne 'da87b54443479c5b560a3df26c8e29deaf3fdade9f1321ffb5dba5c59fb5f92d') {
     throw 'The known owned grid/motion did not reproduce.'
   }
 }
 $exe=(Resolve-Path -LiteralPath (Join-Path $workspace 'source/out/ci/build/Release/MikuDanceStudio.exe')).Path
 $cfg=Join-Path (Split-Path -Parent $exe) 'Data/mmconfig.ini'
 if (Test-Path -LiteralPath $cfg) { throw 'Do not reset a preexisting configuration.' }
 $hash=(Get-FileHash -LiteralPath $exe).Hash
 $case=0
 $modes=if ($MeasuredClock -ceq 'both') { @('off','time','off','cycles','off') } else { @('off',$MeasuredClock,'off') }
 $seen=@{}
 foreach ($mode in $modes) {
  if ((Get-FileHash -LiteralPath $exe).Hash -cne $hash) { throw 'The comparison executable changed.' }
  $case++
  Assert-Owned
  $folder=Join-Path $root ("case"+$case)
  $null=New-Item -ItemType Directory -Path $folder
  $nonce=[Guid]::NewGuid().ToString('N')
  $env:DTD_RESIDUAL_NONCE=$nonce
  $env:DTD_RESIDUAL_OWNED_PMX=$pmx
  $physicsPath=Join-Path $folder 'physics-local.csv'
  $stagePath=Join-Path $folder 'stages-local.csv'
  $env:DTD_RESIDUAL_OUTPUT=$physicsPath
  $env:DTD_HOUR_STAGE_MODE=$mode
  $env:DTD_HOUR_STAGE_OUTPUT=$stagePath
  # This already supplies native visual, normal/no MME, and CPU phase guards.
  # No other child runs concurrently; clean shutdown required to seal each tape.
  & $smoke -Workspace $workspace -PoseDirectory $folder -ResidualScout -PmxCpuOnly -CpuGrid $pmx -CpuMotion $vmd
  if (Test-Path -LiteralPath $cfg -PathType Leaf) {
   if ((Get-Item -LiteralPath $cfg -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected generated configuration link.' }
   Remove-Item -LiteralPath $cfg -Force
  }
  Assert-Owned
  $win=Get-Content -LiteralPath (Join-Path $folder 'window.json') -Raw | ConvertFrom-Json
  if (!$win.pid -or $seen.ContainsKey([string]$win.pid)) { throw 'Expected fresh independent editor process.' }
  $seen[[string]$win.pid]=$true
  $phases=@($win.residual_windows)
  if ($phases.Count -ne 3 -or $phases[1].label -cne 'ray-off-stopped') { throw 'Native stopped phase unavailable.' }
  $p=$phases[1]
  $phaseSeconds=($p.outer_end-$p.outer_begin)/$win.frequency
  if ($phaseSeconds -le 0 -or $p.process_cpu -lt 0) { throw 'Invalid independent process counter.' }
  $m=if ($mode -ceq 'off') { 0 } elseif ($mode -ceq 'time') { 1 } else { 2 }
  $identity=@{identity=@{nonce=$nonce;pid=$win.pid;tid=$win.window_tid;mode=$m}
              phase=@{playing=$false;frequency=$win.frequency;begin=$p.inner_begin;end=$p.inner_end}}
  $idPath=Join-Path $folder 'identity.json'
  $identity | ConvertTo-Json -Depth 5 -Compress | Set-Content -LiteralPath $idPath -Encoding ascii
  Write-Host ("Hour stage: case=$case mode=$mode; independent stopped logical CPU="+[math]::Round($p.process_cpu/$phaseSeconds,5))
  # Without prior calibrated A/A noise and endpoint/overhead bounds this is
  # raw sampled activity only, even if a large nonzero delta is printed.
  python (Join-Path $PSScriptRoot 'join_stage.py') $stagePath $physicsPath $idPath
 }
} finally {
 foreach ($name in $vars) { [Environment]::SetEnvironmentVariable($name,$old[$name],'Process') }
 if ($staged) { Remove-Item -LiteralPath $own -Recurse -Force }
 if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
