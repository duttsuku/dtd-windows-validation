param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$work=(Resolve-Path -LiteralPath $Workspace).Path
$root=Join-Path $env:RUNNER_TEMP ('dtd-parked-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixture=Join-Path $work 'public-cpu-fixture'
$names=@('DTD_DIRECT_THREAD_PROBE','DTD_PARKED_FIXTURE','DTD_PARKED_MODE','DTD_PARKED_MARKER')
$old=@{}
foreach ($n in $names) { $old[$n]=[Environment]::GetEnvironmentVariable($n,'Process') }
try {
    python "$PSScriptRoot/make_public_cpu_fixture.py" $fixture
    $model=Join-Path $fixture 'grid-24576.pmx';$motion=Join-Path $fixture 'shared-loop.vmd'
    $exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
    $identity=@{}
    foreach ($f in $exe,$model,$motion) { $identity[$f]=(Get-FileHash -LiteralPath $f).Hash }
    $env:DTD_DIRECT_THREAD_PROBE='1'
    $env:DTD_PARKED_FIXTURE=$model
    $results=@()
    $k=0
    $seen=@{}
    $baselineWitness=$null
    foreach ($mode in 'vcomp','parked','vcomp') {
        ++$k
        $case=Join-Path $root ('case-'+$k)
        $null=New-Item -ItemType Directory -Path $case
        $marker=Join-Path $case 'mode.json'
        $env:DTD_PARKED_MODE=$mode
        $env:DTD_PARKED_MARKER=$marker
        foreach ($f in $exe,$model,$motion) {
            if ((Get-FileHash -LiteralPath $f).Hash -cne $identity[$f]) { throw 'An owned comparison input changed.' }
        }
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion
        $m=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
        $go=Get-Content -LiteralPath $marker -Raw | ConvertFrom-Json
        if ($go.schema -ne 1 -or $go.pid -ne $m.pid -or $go.mode -cne $mode -or
            $go.vertices -ne 24576 -or $go.requested -ne 3 -or $go.observed -ne 3 -or
            $seen.ContainsKey([string]$go.pid)) { throw 'Equal-team native route gate failed.' }
        $seen[[string]$go.pid]=$true
        if (!$m.parked_initial_pixels -or $m.parked_initial_pixels.digest -cnotmatch '^[A-F0-9]{64}$' -or
            $m.parked_initial_pixels.hits -lt 120) { throw 'Owned initial pose screen witness missing.' }
        $w=$m.parked_initial_pixels | ConvertTo-Json -Compress
        if ($null -eq $baselineWitness) { $baselineWitness=$w } elseif ($w -cne $baselineWitness) {
            throw 'Owned initial pose screen witness differs. Do not score as comparable.'
        }
        $windows=@($m.residual_windows)
        if ($windows.Count -ne 3 -or ($windows.label -join '|') -cne 'ray-off-play-a|ray-off-stopped|ray-off-play-b') {
            throw 'Parked scout needs all owned motion/stop windows.'
        }
        $stop=$windows[1]
        $bundle=Join-Path $root 'thread-local.json'
        @{before=$stop.native_thread_start;after=$stop.native_thread_end;window=$stop} |
            ConvertTo-Json -Depth 13 -Compress | Set-Content -LiteralPath $bundle -Encoding utf8
        $direct=python "$PSScriptRoot/merge_direct_thread_cpu.py" $bundle | ConvertFrom-Json
        if ($direct.status -cne 'ok') { throw 'Native direct CPU gate failed.' }
        $results+=@{case=$k;mode=$mode;team=3;stopped_cpu=$direct.process_logical_cores;
            accounted=$direct.accounted_fraction;movement_a=$windows[0].observed_model_movement_px;
            movement_b=$windows[2].observed_model_movement_px}
    }
    @{status='diagnostic_comparison';cases=$results;qualifier='Initial paused ROI exact; motion check only; not production parity or displayed FPS.'} |
        ConvertTo-Json -Depth 6 -Compress | Write-Host
} finally {
    foreach ($n in $names) {
        if ($null -eq $old[$n]) { Remove-Item -LiteralPath ("Env:"+$n) -ErrorAction SilentlyContinue }
        else { [Environment]::SetEnvironmentVariable($n,$old[$n],'Process') }
    }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
