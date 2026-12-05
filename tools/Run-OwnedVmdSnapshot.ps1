param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'Owned hosted Windows motion case required.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$temp=(Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path
$root=Join-Path $temp ('dtd-vmd-owned-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixture=Join-Path $root 'fixture'
$modelRoot=Join-Path $work 'public-cpu-fixture'
$model=Join-Path $modelRoot 'grid-16256.pmx'
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
$keys=@('DTD_VMD_TAPE','DTD_VMD_TAPE_FIXTURE','DTD_VMD_TAPE_NONCE','DTD_VMD_TAPE_OUTPUT','DTD_VMD_TAIL_HINT','DTD_DIRECT_THREAD_PROBE','DTD_VMD_BONE_SNAPSHOT','DTD_VMD_BONE_SNAPSHOT_FIXTURE_SHA256','DTD_VMD_SNAPSHOT_OBSERVER_OUTPUT')
$saved=@{}
foreach ($k in $keys) { $saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process') }
$hold=[Collections.Generic.List[IO.FileStream]]::new()
function Read-OwnedVmdSha([string]$Path) {
    $f=Get-Item -LiteralPath $Path
    if ($f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -le 0) { throw 'Owned fixture is missing or not regular.' }
    return (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
try {
    $null=& python (Join-Path $PSScriptRoot 'make_owned_vmd_fixtures.py') $fixture
    $null=& python (Join-Path $PSScriptRoot 'public_grid_90f69a4.py') $modelRoot
    $vmd=Join-Path $fixture 'vmd-ascending-12000.vmd'
    $pe=Read-OwnedVmdSha $exe
    $ph='2abdae8d082cad899a7fd8fa959fd468313a498563c781ccfc5f41bd45ca590f'
    $vh='5996fcc9a75b978863f69a1f8dc8d3e115ed9e35e7470e59a0d6e3f7b3962f5c'
    foreach ($asset in $model,$vmd) {
        $null=Read-OwnedVmdSha $asset
        $hold.Add([IO.File]::Open($asset,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
    }
    $env:DTD_VMD_TAPE='1'
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $manifest=@{}
    foreach ($tag in 'off-a1','on-b','off-a2') {
        $case=Join-Path $root $tag
        $null=New-Item -ItemType Directory -Path $case
        $nonce=[guid]::NewGuid().ToString('N')
        if ((Read-OwnedVmdSha $exe) -cne $pe -or (Read-OwnedVmdSha $model) -cne $ph -or (Read-OwnedVmdSha $vmd) -cne $vh) {
            throw 'Immutable owned VMD/PMX/EXE continuity failed.'
        }
        $env:DTD_VMD_TAPE_FIXTURE=$vmd
        $env:DTD_VMD_TAPE_NONCE=$nonce
        $env:DTD_VMD_TAPE_OUTPUT=Join-Path $case 'vmd-load.bin'
        $env:DTD_VMD_TAIL_HINT='1'
        $env:DTD_VMD_BONE_SNAPSHOT_FIXTURE_SHA256=$vh
        $env:DTD_VMD_SNAPSHOT_OBSERVER_OUTPUT=Join-Path $case 'vmd-snapshot.bin'
        $env:DTD_VMD_BONE_SNAPSHOT=if ($tag -ceq 'on-b') {'1'} else {'0'}
        Write-Host "Owned native snapshot stage: $tag"
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $vmd
        if (!(Test-Path -LiteralPath $env:DTD_VMD_TAPE_OUTPUT -PathType Leaf)) { throw 'Owned VMD native tape was not accepted.' }
        $w=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
        $s=$w.vmd_import
        if ($s.status -cne 'picker_complete_and_seek_echo_only' -or !$s.observed_frame_zero_before_import -or
            $s.pid -ne $w.pid -or $s.ui_tid -ne $w.window_tid -or $s.process_created_100ns -ne $w.process_created_100ns -or
            $s.import_command_qpc.Count -ne 2 -or $s.qpc_hz -le 0) { throw 'Owned editor import envelope invalid.' }
        $manifest[$tag]=@{nonce=$nonce;pmx=$ph;pmx_after=(Read-OwnedVmdSha $model);vmd=$vh;vmd_after=(Read-OwnedVmdSha $vmd);
            pe=$pe;pe_after=(Read-OwnedVmdSha $exe);pid=$w.pid;tid=$w.window_tid;birth=$w.process_created_100ns;
            import_begin=$s.import_command_qpc[0];import_end=$s.import_command_qpc[1];frequency=$s.qpc_hz}
    }
    $manifest | ConvertTo-Json -Depth 5 -Compress | Set-Content -LiteralPath (Join-Path $root 'manifest.json') -Encoding utf8
    python (Join-Path $PSScriptRoot 'reduce_snapshot_vmd_tape.py') $root
} finally {
    foreach ($f in $hold) { $f.Dispose() }
    foreach ($k in $keys) { [Environment]::SetEnvironmentVariable($k,$saved[$k],'Process') }
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
