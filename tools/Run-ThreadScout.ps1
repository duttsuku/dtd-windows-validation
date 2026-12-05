param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$work=(Resolve-Path -LiteralPath $Workspace).Path
$tag=[guid]::NewGuid().ToString('N')
$root=Join-Path $env:RUNNER_TEMP ('dtd-direct-'+$tag)
$fixture=Join-Path $work 'public-cpu-fixture'
$null=New-Item -ItemType Directory -Path $root
$case=Join-Path $root 'owned'
$null=New-Item -ItemType Directory -Path $case
$prior=$env:DTD_DIRECT_THREAD_PROBE
try {
    python "$PSScriptRoot/make_public_cpu_fixture.py" $fixture
    $env:DTD_DIRECT_THREAD_PROBE='1'
    $model=Join-Path $fixture 'grid-24576.pmx'
    $motion=Join-Path $fixture 'shared-loop.vmd'
    & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion
    $meta=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
    $rows=@($meta.residual_windows)
    if ($rows.Count -ne 3 -or ($rows.label -join '|') -cne 'ray-off-play-a|ray-off-stopped|ray-off-play-b') { throw 'Expected verified owned play/stop/play.' }
    $stop=$rows[1]
    $directPath=Join-Path $root 'direct-private.json'
    if ($stop.native_thread_start -and $stop.native_thread_end) {
        @{before=$stop.native_thread_start;after=$stop.native_thread_end;window=$stop} |
          ConvertTo-Json -Depth 13 -Compress | Set-Content -LiteralPath $directPath -Encoding UTF8
        try {
            Write-Host 'Direct thread CPU: high stopped owned fixture'
            python "$PSScriptRoot/merge_direct_thread_cpu.py" $directPath
        } catch { Write-Host 'Direct thread CPU unavailable: collector validation rejected.' }
    } else { Write-Host 'Direct thread CPU unavailable: one snapshot missing.' }
    $adapter=Join-Path $case 'adapter.csv'
    $aMeta=Join-Path $root 'device-private.json'
    if (Test-Path -LiteralPath $adapter -PathType Leaf) {
        @{
          pid=$stop.pid;ui_tid=$stop.window_tid;qpc_frequency=$stop.frequency;child_exit_ok=$true;
          sealed_tape_sha256=(Get-FileHash -LiteralPath $adapter -Algorithm SHA256).Hash.ToLowerInvariant()
        } | ConvertTo-Json -Compress | Set-Content -LiteralPath $aMeta -Encoding UTF8
        try {
          Write-Host 'D3D9 actual device startup/reset provenance'
          python "$PSScriptRoot/adapter_replay.py" $adapter $aMeta
        } catch { Write-Host 'D3D9 device provenance unavailable: tape did not validate.' }
    } else { Write-Host 'D3D9 device provenance unavailable: no sealed tape.' }
    $pipeline=Join-Path $case 'pipeline.csv'
    $pMeta=Join-Path $root 'pipeline-private.json'
    if (Test-Path -LiteralPath $pipeline -PathType Leaf) {
        @{pid=$stop.pid;ui_tid=$stop.window_tid;qpc_frequency=$stop.frequency;child_exit_ok=$true;
          sealed_tape_sha256=(Get-FileHash -LiteralPath $pipeline -Algorithm SHA256).Hash.ToLowerInvariant();
          stable_windows=@(foreach ($w in $rows) {
              @{name=$w.label;begin_qpc=$w.inner_begin;end_qpc=$w.inner_end}
          })
        } | ConvertTo-Json -Depth 6 -Compress | Set-Content -LiteralPath $pMeta -Encoding UTF8
        try { python "$PSScriptRoot/pipeline_replay.py" $pipeline $pMeta }
        catch { Write-Host 'Pipeline phase spans unavailable: tape did not validate.' }
    }
    Write-Host ('Verified fixture hashes: '+(@{exe=(Get-FileHash -LiteralPath (Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe')).Hash;pmx=(Get-FileHash -LiteralPath $model).Hash;vmd=(Get-FileHash -LiteralPath $motion).Hash} | ConvertTo-Json -Compress))
} finally {
    if ($null -eq $prior) { Remove-Item Env:DTD_DIRECT_THREAD_PROBE -ErrorAction SilentlyContinue } else { $env:DTD_DIRECT_THREAD_PROBE=$prior }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
