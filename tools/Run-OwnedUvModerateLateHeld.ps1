[CmdletBinding()]
param(
 [Parameter(Mandatory)][string]$Workspace,
 [Parameter(Mandatory)][string]$AuthoredAssets,
 [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$ExeSha256,
 [switch]$EnableHeldModerateVisual
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$EnableHeldModerateVisual -or !$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or
    $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) {
    throw 'Explicit held disposable Windows runner scope required.'
}
$fixedFx='41459eef43554636d7f04ffabf41e6cac39195c543ad2c19d97f9ebb697f0bbd'
$spec=[ordered]@{
 early=@{leaf='UvModerateEarly.pmx';sha='457b1bfae6b8b0f4655d920b6a501043c8abdce8163b208fa347404fa43a376e'}
 late=@{leaf='UvModerateLate.pmx';sha='d117635b9c06038c8deff49c4973412711511dbc607268844e1b93c8166acedc'}
}
$temp=(Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path.TrimEnd('\')+'\'
function Owned([string]$Path,[bool]$Directory) {
 $f=Get-Item -LiteralPath $Path -Force
 if (($Directory -ne ($f -is [IO.DirectoryInfo])) -or
     (!$Directory -and $f -isnot [IO.FileInfo]) -or
     !$f.FullName.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or
     $f.FullName -cnotmatch '^[A-Za-z]:\\[\x20-\x7e]+$' -or $f.FullName.Length -ge 215 -or
     $f.FullName.Contains('"')) { throw 'Invalid authorized runner path.' }
 for ($q=$f; $q -and $q.FullName.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase);
      $q=Get-Item -LiteralPath (Split-Path -LiteralPath $q.FullName) -Force) {
     if ($q.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Reparse point in arm.' }
 }
 return $f
}
function Pins([string]$Path,[string]$Sha,[long]$Length=0) {
 $f=Owned $Path $false
 if (($Length -and $f.Length -ne $Length) -or $f.Length -le 0 -or
     (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant() -cne $Sha) {
     throw 'Held input identity mismatch.'
 }
 return $Sha
}
function SameKeys($Map,[string[]]$Expected) {
 if ($Map -isnot [System.Collections.IDictionary] -or $Map.Count -ne $Expected.Count) { return $false }
 foreach ($k in $Expected) { if ($k -cnotin $Map.Keys) { return $false } }
 return $true
}
function Save-Json([string]$Path,$Data) {
 $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $Data -Depth 12 -Compress) + [Environment]::NewLine)
 $f=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
 try {$f.Write($bytes,0,$bytes.Length);$f.Flush()} finally {$f.Dispose()}
}
function Apply-Reducer([string]$Tool,[string[]]$Arguments,[string]$Success,[string]$ErrorFile) {
 $PSNativeCommandUseErrorActionPreference=$false
 $lines=@(& python -B $Tool @Arguments 2> $ErrorFile)
 $code=$LASTEXITCODE
 if ($lines.Count -ne 1 -or $lines[0].Length -gt 10000) { return $null }
 try { $parsed=ConvertFrom-Json -InputObject $lines[0] -AsHashtable } catch { return $null }
 if ($code -ne 0 -or $parsed.status -cne $Success) { return $null }
 return $parsed
}
$work=(Owned $Workspace $true).FullName
$assets=(Owned $AuthoredAssets $true).FullName
$base=Join-Path $temp ('uvm-'+[guid]::NewGuid().ToString('N').Substring(0,12))
$releaseRelative='source/out/ci/build/Release'
$release=(Owned (Join-Path $work $releaseRelative) $true).FullName
$seedExe=Join-Path $release 'MikuDanceStudio.exe'
$seedFx=Join-Path $assets 'effect/UvContrastProbe.fx'
$runtime=@(Get-ChildItem -LiteralPath $release -Recurse -Force)
if ($runtime.Count -eq 0 -or $runtime.Count -gt 512 -or
    @($runtime | Where-Object {$_.Attributes -band [IO.FileAttributes]::ReparsePoint}).Count) {
  throw 'Expected pristine bounded owned build outputs.'
}
$envKeys=@('DTD_OWNED_UV_MODERATE_PROJECTION','DTD_PMX_UV_TAPE','DTD_PMX_UV_TAPE_FIXTURE',
 'DTD_PMX_UV_TAPE_OUTPUT','DTD_PMX_UV_TAPE_NONCE','DTD_PMX_UV_TAPE_LATE_FIXTURE',
 'DTD_PMX_UV_TAPE_MODERATE_VISUAL','DTD_PMX_UV_FIRST_MORPH','DTD_PMX_UV_LATE_ADMISSION',
 'DTD_OWNED_UV_COLOR_SCOPE','DTD_OWNED_UV_CONTRAST_SCOPE','DTD_DIRECT_THREAD_PROBE')
$save=@{}
foreach ($k in $envKeys) {$save[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
$records=[Collections.Generic.List[object]]::new()
$nativeOk=$false
$visualOk=$false
$completion='setup-held'
$ownBase=$false
try {
  # Unrecognized opt-in variants can silently add probes; don't transmit them.
  if (@(Get-ChildItem Env: | Where-Object { $_.Name -match '^(DTD_PMX_UV_|DTD_OWNED_UV_)' -and $_.Name -notin $envKeys }).Count) {
      throw 'Unrecognized inherited UV switch.'
  }
  $null=New-Item -ItemType Directory -Path $base
  $ownBase=$true
  foreach ($k in $envKeys) {[Environment]::SetEnvironmentVariable($k,$null,'Process')}
  $env:DTD_OWNED_UV_MODERATE_PROJECTION='1'
  $env:DTD_PMX_UV_TAPE='1'
  $env:DTD_PMX_UV_TAPE_LATE_FIXTURE='1'
  $env:DTD_PMX_UV_TAPE_MODERATE_VISUAL='1'
  $null=Pins $seedExe $ExeSha256
  $null=Pins $seedFx $fixedFx 1443
  $completion='capture-held'
  foreach ($case in 'early','late') {
    $src=Join-Path $assets ('model/'+$spec[$case].leaf)
    $null=Pins $src $spec[$case].sha 212239
    foreach ($phase in 'a1','b','a2') {
      $arm=Join-Path $base ($case+'-'+$phase)
      $armRelease=Join-Path $arm $releaseRelative
      foreach ($relative in 'model','effect','renders','pose') {
        $null=New-Item -ItemType Directory -Path (Join-Path $arm $relative)
      }
      $null=New-Item -ItemType Directory -Path (Split-Path -LiteralPath $armRelease) -Force
      Copy-Item -LiteralPath $release -Destination $armRelease -Recurse -ErrorAction Stop
      $exe=Join-Path $armRelease 'MikuDanceStudio.exe'
      $pmx=Join-Path $arm ('model/'+$spec[$case].leaf)
      $fx=Join-Path $arm 'effect/UvContrastProbe.fx'
      Copy-Item -LiteralPath $src -Destination $pmx
      Copy-Item -LiteralPath $seedFx -Destination $fx
      $beforeExe=Pins $exe $ExeSha256
      $beforePmx=Pins $pmx $spec[$case].sha 212239
      $beforeFx=Pins $fx $fixedFx 1443
      $nonce=[guid]::NewGuid().ToString('N')
      $tape=Join-Path $arm 'uv-load.bin'
      if (Test-Path -LiteralPath $tape) { throw 'V03 tape target must be absent.' }
      $env:DTD_PMX_UV_TAPE_OUTPUT=$tape
      $env:DTD_PMX_UV_TAPE_FIXTURE=$pmx
      $env:DTD_PMX_UV_TAPE_NONCE=$nonce
      $env:DTD_PMX_UV_FIRST_MORPH=$(if ($phase -ceq 'b') {'1'} else {'0'})
      $env:DTD_PMX_UV_LATE_ADMISSION=$env:DTD_PMX_UV_FIRST_MORPH
      $pose=Join-Path $arm 'pose'
      & (Join-Path $PSScriptRoot 'Smoke-PublicDTD-UvModerateHeld.ps1') -Workspace $arm -CpuGrid $pmx -ResidualScout -PmxCpuOnly -PoseDirectory $pose -ModerateCase $case -ModerateExeSha256 $ExeSha256 *> (Join-Path $arm 'private-smoke.log')
      $w=(Owned (Join-Path $pose 'window.json') $false)
      if ($w.Length -gt 4096) { throw 'Unexpected closed window witness.' }
      $m=Get-Content -Raw -LiteralPath $w.FullName | ConvertFrom-Json -AsHashtable
      if (!(SameKeys $m @('pid','window_tid','process_created_100ns','owned_uv_moderate_captured','launch_qpc','model_ready_qpc','exit_qpc','qpc_hz')) -or
          $m.owned_uv_moderate_captured -isnot [bool] -or !$m.owned_uv_moderate_captured) {
          throw 'Missing closed window ownership.'
      }
      foreach ($k in 'pid','window_tid','process_created_100ns','launch_qpc','model_ready_qpc','exit_qpc','qpc_hz') {
          if (($m[$k] -isnot [int] -and $m[$k] -isnot [long]) -or $m[$k] -le 0) { throw 'Invalid closed window witness.' }
      }
      if ($m.qpc_hz -ne [Diagnostics.Stopwatch]::Frequency -or $m.launch_qpc -ge $m.model_ready_qpc -or
          $m.model_ready_qpc -ge $m.exit_qpc -or $m.exit_qpc -gt [Diagnostics.Stopwatch]::GetTimestamp()) { throw 'Invalid native QPC bracket.' }
      $tf=Owned $tape $false
      if ($tf.Length -ne 12284) { throw 'Unexpected V03 tape extent.' }
      # Demand no writable/shared producer. Full nonce, seal and typed checks are reducer-only.
      $f=[IO.File]::Open($tf.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
      try { if ($f.Length -ne 12284) { throw 'V03 extent changed.' } } finally {$f.Dispose()}
      $afterExe=Pins $exe $ExeSha256
      $afterPmx=Pins $pmx $spec[$case].sha 212239
      $afterFx=Pins $fx $fixedFx 1443
      $records.Add(@{case=$case;phase=$phase;nonce=$nonce;pid=$m.pid;tid=$m.window_tid;birth=$m.process_created_100ns;
         exe_before=$beforeExe;exe_after=$afterExe;model_before=$beforePmx;model_after=$afterPmx;
         fx_before=$beforeFx;fx_after=$afterFx;launch_qpc=$m.launch_qpc;model_ready_qpc=$m.model_ready_qpc;
         exit_qpc=$m.exit_qpc;qpc_hz=$m.qpc_hz})
    }
  }
  $completion='qualification-held'
  Save-Json (Join-Path $base 'moderate-native.json') @{
      schema='DTD_UV_MODERATE_VISUAL_LATE_V1';exe=$ExeSha256;fx=$fixedFx;arms=$records.ToArray()
  }
  $n=Apply-Reducer (Join-Path $PSScriptRoot 'qualify_late_uv_moderate_native.py') @($base,$assets) 'qualified_moderate_late_native_loader_identity' (Join-Path $base 'native.stderr')
  $v=Apply-Reducer (Join-Path $PSScriptRoot 'qualify_late_uv_moderate_visual.py') @($base) 'qualified_moderate_projection_only' (Join-Path $base 'visual.stderr')
  $nativeOk=$null -ne $n
  $visualOk=$null -ne $v
  $completion=if ($nativeOk -and $visualOk) {'qualified'} elseif ($nativeOk) {'native-only'} elseif ($visualOk) {'projection-only'} else {'qualification-held'}
} catch {
  # No exception records, filenames, private logs, PNG data, clocks or IDs exported.
} finally {
  foreach ($k in $envKeys) {[Environment]::SetEnvironmentVariable($k,$save[$k],'Process')}
  if ($ownBase -and (Test-Path -LiteralPath $base)) {
      try { Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction Stop }
      catch {$completion='cleanup-held'}
  }
}
[ordered]@{status=$completion;completed_arms=$records.Count;native_v03=$nativeOk;stock_projected_rgb_equivalence=$visualOk;timing_scored=$false} |
    ConvertTo-Json -Compress
if ($completion -cne 'qualified') { exit 1 }
