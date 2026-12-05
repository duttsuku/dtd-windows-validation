param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$work=(Resolve-Path -LiteralPath $Workspace).Path
$root=Join-Path $env:RUNNER_TEMP ('dtd-pss-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixture=Join-Path $work 'public-cpu-fixture'
$names=@('DTD_DIRECT_THREAD_PROBE','DTD_PSS_ENABLED','DTD_PSS_EXE','DTD_PSS_OUTPUT','DTD_PSS_EDITOR')
$old=@{}
foreach ($n in $names) { $old[$n]=[Environment]::GetEnvironmentVariable($n,'Process') }
try {
    python "$PSScriptRoot/make_public_cpu_fixture.py" $fixture
    $model=Join-Path $fixture 'grid-24576.pmx';$motion=Join-Path $fixture 'shared-loop.vmd'
    $exe=(Resolve-Path -LiteralPath (Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe')).Path
    $generatedConfig=Join-Path (Split-Path -Parent $exe) 'Data/mmconfig.ini'
    if (Test-Path -LiteralPath $generatedConfig) { throw 'Do not reset a preexisting DTD configuration.' }
    $identity=@{}
    foreach ($f in $exe,$model,$motion) { $identity[$f]=(Get-FileHash -LiteralPath $f).Hash }
    $env:DTD_DIRECT_THREAD_PROBE='1'
    $env:DTD_PSS_EDITOR=$exe
    $env:DTD_PSS_EXE=(Resolve-Path -LiteralPath './dtd_pss_owned.exe').Path
    $env:DTD_PSS_OUTPUT=Join-Path $root 'pss-private.json'
    $entries=@()
    $seen=@{}
    foreach ($i in 1,2,3) {
        $case=Join-Path $root ('case-'+$i)
        $null=New-Item -ItemType Directory -Path $case
        $env:DTD_PSS_ENABLED=if($i -eq 2){'1'}else{'0'}
        foreach ($f in $exe,$model,$motion) {
            if ((Get-FileHash -LiteralPath $f).Hash -cne $identity[$f]) { throw 'An owned comparison input changed.' }
        }
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion
        if (Test-Path -LiteralPath $generatedConfig -PathType Leaf) {
            $f=Get-Item -LiteralPath $generatedConfig -Force
            if ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected generated config link.' }
            Remove-Item -LiteralPath $generatedConfig -Force
        }
        $m=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
        $windows=@($m.residual_windows)
        if ($windows.Count -ne 3 -or ($windows.label -join '|') -cne 'ray-off-play-a|ray-off-stopped|ray-off-play-b' -or $seen.ContainsKey([string]$m.pid)) {
            throw 'Need three owned fresh editors, each with verified play/stop/play.'
        }
        $seen[[string]$m.pid]=$true
        $stop=$windows[1]
        $entries+=@{before=$stop.native_thread_start;after=$stop.native_thread_end;window=$stop}
    }
    foreach ($f in $exe,$model,$motion) {
        if ((Get-FileHash -LiteralPath $f).Hash -cne $identity[$f]) { throw 'An owned comparison input changed.' }
    }
    $bundle=Join-Path $root 'windows-private.json'
    @{windows=$entries}|ConvertTo-Json -Depth 16 -Compress|Set-Content -LiteralPath $bundle -Encoding utf8
    if (!(Test-Path -LiteralPath $env:DTD_PSS_OUTPUT -PathType Leaf)) {
        Write-Host 'DTD_PSS_SCOUT {"status":"native_context_file_unavailable"}'; return
    }
    python "$PSScriptRoot/summarize_pss_dtd.py" $bundle $env:DTD_PSS_OUTPUT
} finally {
    foreach ($n in $names) {
        if ($null -eq $old[$n]) { Remove-Item -LiteralPath ("Env:"+$n) -ErrorAction SilentlyContinue }
        else { [Environment]::SetEnvironmentVariable($n,$old[$n],'Process') }
    }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
