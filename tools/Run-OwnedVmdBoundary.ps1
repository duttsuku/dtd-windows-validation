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
$model=Join-Path $modelRoot 'grid-24576.pmx'
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
$keys=@('DTD_VMD_TAPE','DTD_VMD_TAPE_FIXTURE','DTD_VMD_TAPE_NONCE','DTD_VMD_TAPE_OUTPUT','DTD_VMD_TAIL_HINT','DTD_DIRECT_THREAD_PROBE','DTD_VMD_PACKED_TAPE','DTD_VMD_PACKED_TAPE_NONCE','DTD_VMD_PACKED_TAPE_OUTPUT','DTD_VMD_PACKED_FIXTURE','DTD_VMD_PACKED_BONES','DTD_VMD_PACKED_BOUNDARY_TAPE','DTD_VMD_PACKED_BOUNDARY_NONCE','DTD_VMD_PACKED_BOUNDARY_OUTPUT','DTD_VMD_PACKED_BOUNDARY_REJECT')
$saved=@{}
foreach ($k in $keys) { $saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process') }
function Read-OwnedVmdSha([string]$Path) {
    $f=Get-Item -LiteralPath $Path
    if ($f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -le 0) { throw 'Owned fixture is missing or not regular.' }
    return (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
try {
    $null=& python (Join-Path $PSScriptRoot 'make_owned_vmd_boundary.py') $fixture
    $null=New-Item -ItemType Directory -Path $modelRoot
    Copy-Item -LiteralPath (Join-Path $fixture 'vmd-boundary-model.pmx') -Destination $model
    $vmd=Join-Path $fixture 'vmd-packed-boundary.vmd'
    $pe=Read-OwnedVmdSha $exe
    $ph='3a1063587d5061e97f1d2d31e930da8ab777f798b14e07947f26e9b1d6a9048d'
    $vh='b9cc7fb6d163e00b216d08843c60a7f83af5c092aa990e09bd467341c91e63cd'
    $env:DTD_VMD_TAPE='0'
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $manifest=@{}
    foreach ($tag in 'off','on') {
        $case=Join-Path $root $tag
        $null=New-Item -ItemType Directory -Path $case
        $nonce=[guid]::NewGuid().ToString('N')
        if ((Read-OwnedVmdSha $exe) -cne $pe -or (Read-OwnedVmdSha $model) -cne $ph -or (Read-OwnedVmdSha $vmd) -cne $vh) {
            throw 'Immutable owned VMD/PMX/EXE continuity failed.'
        }
        $env:DTD_VMD_TAPE_FIXTURE=$vmd
        $env:DTD_VMD_TAPE_NONCE=$nonce
        $env:DTD_VMD_TAPE_OUTPUT=Join-Path $case 'vmd-load.bin'
        $env:DTD_VMD_TAIL_HINT='0'
        $env:DTD_VMD_PACKED_TAPE='0'
        $env:DTD_VMD_PACKED_BOUNDARY_TAPE='1'
        $env:DTD_VMD_PACKED_BOUNDARY_REJECT='1'
        $env:DTD_VMD_PACKED_BOUNDARY_NONCE=$nonce
        $env:DTD_VMD_PACKED_BOUNDARY_OUTPUT=Join-Path $case 'vmd-boundary.bin'
        $env:DTD_VMD_PACKED_FIXTURE=$vmd
        $env:DTD_VMD_PACKED_BONES=if ($tag -ceq 'on') {'1'} else {'0'}
        Write-Host "Owned VMD boundary stage: $tag"
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $vmd
        $w=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
        $s=$w.vmd_import
        if ($s.status -cne 'picker_complete_and_seek_echo_only' -or !$s.observed_frame_zero_before_import -or
            $s.pid -ne $w.pid -or $s.ui_tid -ne $w.window_tid -or $s.process_created_100ns -ne $w.process_created_100ns -or
            $s.import_command_qpc.Count -ne 2 -or $s.qpc_hz -le 0) { throw 'Owned editor import envelope invalid.' }
        if (!(Test-Path -LiteralPath $env:DTD_VMD_PACKED_BOUNDARY_OUTPUT -PathType Leaf)) {
            $rejection=$env:DTD_VMD_PACKED_BOUNDARY_OUTPUT+'.reject'
            if (Test-Path -LiteralPath $rejection -PathType Leaf) {
                $v=[IO.File]::ReadAllBytes($rejection)
                if ($v.Length -eq 84 -and [Text.Encoding]::ASCII.GetString($v,0,8) -ceq 'DTDVBR01' -and
                    [Text.Encoding]::ASCII.GetString($v,8,32) -ceq $nonce -and
                    [Text.Encoding]::ASCII.GetString($v,76,8) -ceq 'DTDVREND' -and
                    [BitConverter]::ToUInt32($v,40) -eq $w.pid -and
                    [BitConverter]::ToUInt32($v,44) -eq $w.window_tid -and
                    [BitConverter]::ToInt64($v,60) -eq $s.qpc_hz -and
                    [BitConverter]::ToInt64($v,68) -ge $s.import_command_qpc[0] -and
                    [BitConverter]::ToInt64($v,68) -le $s.import_command_qpc[1]) {
                    $phase=[BitConverter]::ToUInt32($v,48)
                    $why=[BitConverter]::ToUInt32($v,52)
                    $ordinal=[BitConverter]::ToUInt32($v,56)
                    $ordinalOkay=if ($why -in 21,22,23) { $ordinal -ge 1 -and $ordinal -le 12000 } else { $ordinal -eq [uint32]::MaxValue }
                    $enumOkay=($phase -eq 1 -and $why -in (1..10)) -or ($phase -eq 2 -and $why -in (12..27)) -or ($phase -eq 3 -and $why -eq 11)
                    if ($ordinalOkay -and $enumOkay) { Write-Host "Owned native boundary REJECT mode=$tag phase=$phase reason=$why ordinal=$ordinal" }
                    else { Write-Host 'Owned native boundary reject receipt did not qualify.' }
                } else { Write-Host 'Owned native boundary reject receipt did not qualify.' }
            } else { Write-Host 'No native boundary decision receipt was emitted.' }
            throw 'Owned VMD native tape was not accepted.'
        }
        if (Test-Path -LiteralPath ($env:DTD_VMD_PACKED_BOUNDARY_OUTPUT+'.reject')) { throw 'Contradictory positive and reject receipts.' }
        $manifest[$tag]=@{nonce=$nonce;pmx=$ph;pmx_after=(Read-OwnedVmdSha $model);vmd=$vh;vmd_after=(Read-OwnedVmdSha $vmd);
            pe=$pe;pe_after=(Read-OwnedVmdSha $exe);pid=$w.pid;tid=$w.window_tid;birth=$w.process_created_100ns;
            import_begin=$s.import_command_qpc[0];import_end=$s.import_command_qpc[1];frequency=$s.qpc_hz}
    }
    $manifest | ConvertTo-Json -Depth 5 -Compress | Set-Content -LiteralPath (Join-Path $root 'manifest.json') -Encoding utf8
    python (Join-Path $PSScriptRoot 'reduce_boundary_vmd_tape.py') $root
} finally {
    foreach ($k in $keys) { [Environment]::SetEnvironmentVariable($k,$saved[$k],'Process') }
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
