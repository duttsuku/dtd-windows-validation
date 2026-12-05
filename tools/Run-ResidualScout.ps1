param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$work=(Resolve-Path -LiteralPath $Workspace).Path
$root=Join-Path $env:RUNNER_TEMP ('dtd-residual-'+[guid]::NewGuid().ToString('N'))
$fixtures=Join-Path $work 'public-cpu-fixture'
$null=New-Item -ItemType Directory -Path $root
$failed=[Collections.Generic.List[string]]::new()
try {
    python "$PSScriptRoot/make_public_cpu_fixture.py" $fixtures
    foreach ($name in 'high','empty','low') {
        $case=Join-Path $root $name
        $null=New-Item -ItemType Directory -Path $case
        try {
            $params=@{Workspace=$work;PoseDirectory=$case;ResidualScout=$true;PmxCpuOnly=$true}
            if ($name -ceq 'high') {
                $params.CpuGrid=Join-Path $fixtures 'grid-24576.pmx'
                $params.CpuMotion=Join-Path $fixtures 'shared-loop.vmd'
            } elseif ($name -ceq 'empty') { $params.EmptyTrace=$true } else { $params.VisualOnly=$true }
            & "$PSScriptRoot/Smoke-PublicDTD.ps1" @params
            $m=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
            $rows=if ($name -ceq 'high') { @($m.residual_windows) } else { @($m) }
            if (($name -ceq 'high' -and $rows.Count -ne 3) -or ($name -cne 'high' -and $rows.Count -ne 1)) {
                throw 'Missing established residual windows.'
            }
            $tape=Join-Path $case 'pipeline.csv'
            $pump=Join-Path $case 'pump.csv'
            if (!(Test-Path -LiteralPath $tape -PathType Leaf) -or !(Test-Path -LiteralPath $pump -PathType Leaf)) {
                throw 'Owned child did not finish both tapes; no result for this case.'
            }
            $pipeMeta=Join-Path $case 'pipeline-window.json'
            $scope=@{
                pid=$m.pid;ui_tid=$m.window_tid;qpc_frequency=$m.frequency;child_exit_ok=$true;
                sealed_tape_sha256=(Get-FileHash -LiteralPath $tape -Algorithm SHA256).Hash.ToLowerInvariant()
                stable_windows=@(foreach ($row in $rows) {
                    @{name=$row.label;begin_qpc=$row.inner_begin;end_qpc=$row.inner_end}
                })
            }
            $scope | ConvertTo-Json -Depth 6 -Compress | Set-Content -LiteralPath $pipeMeta -Encoding UTF8
            Write-Host "Residual case: $name (pipeline)"
            python "$PSScriptRoot/pipeline_replay.py" $tape $pipeMeta
            foreach ($row in $rows) {
                $phaseMeta=Join-Path $case 'pump-window.json'
                $row | ConvertTo-Json -Depth 8 -Compress | Set-Content -LiteralPath $phaseMeta -Encoding UTF8
                $dt=($row.outer_end-$row.outer_begin)/$row.frequency
                if ($dt -le 0 -or $row.process_cpu -lt 0) { throw 'Independent process CPU timing rejected.' }
                Write-Host ("Residual CPU: case=$name; phase="+$row.label+"; logical_cores="+[math]::Round($row.process_cpu/$dt,4))
                Write-Host ("Residual pump: case=$name; phase="+$row.label)
                python "$PSScriptRoot/pump_parse.py" --tape $pump --window $phaseMeta
            }
        } catch {
            $failed.Add($name)
            Write-Host "Residual case unavailable: $name"
            # Owned tests only; diagnostics code uses fixed error messages.
            Write-Error -ErrorRecord $_ -ErrorAction Continue
        }
    }
    if ($failed.Count) { throw ("Residual incomplete cases: "+($failed -join ', ')) }
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
