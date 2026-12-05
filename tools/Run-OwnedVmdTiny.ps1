param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
    throw 'Owned hosted Windows history validation required.'
}
$work=(Resolve-Path -LiteralPath $Workspace).Path
$temp=(Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path
$root=Join-Path $temp ('dtd-vmd-history-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$fixture=Join-Path $root 'fixture'
$modelRoot=Join-Path $work 'public-cpu-fixture'
$model=Join-Path $modelRoot 'grid-16256.pmx'
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
$keys=@('DTD_VMD_TINY_ENABLE','DTD_VMD_TINY_FIXTURE','DTD_VMD_TINY_OUTPUT_BASE','DTD_VMD_TINY_NONCE','DTD_VMD_TAPE','DTD_VMD_TAIL_HINT','DTD_DIRECT_THREAD_PROBE')
$saved=@{}
foreach ($k in $keys) { $saved[$k]=[Environment]::GetEnvironmentVariable($k,'Process') }
function Read-HistorySha([string]$Path) {
    $f=Get-Item -LiteralPath $Path
    if ($f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -le 0) { throw 'Owned file is missing.' }
    return (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Read-LocalBoot {
    $os=Get-CimInstance -ClassName Win32_OperatingSystem
    $value=$os.LastBootUpTime
    if ($value -isnot [DateTime]) { throw 'Local boot clock unavailable.' }
    return $value.ToFileTimeUtc()
}
try {
    $null=& python (Join-Path $PSScriptRoot 'make_owned_vmd_fixtures.py') $fixture
    $null=& python (Join-Path $PSScriptRoot 'public_grid_90f69a4.py') $modelRoot
    $vmd=Join-Path $fixture 'vmd-fallback-tiny.vmd'
    $pe=Read-HistorySha $exe
    $ph='2abdae8d082cad899a7fd8fa959fd468313a498563c781ccfc5f41bd45ca590f'
    $vh='f50da2bd8b269775132dcfc33835d91a9044c3af7b2cca79964f67433b9ddbb4'
    $env:DTD_VMD_TINY_ENABLE='1'
    $env:DTD_VMD_TAPE='0'
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $all=[ordered]@{}
    foreach ($tag in 'off','on') {
        $case=Join-Path $root $tag
        $null=New-Item -ItemType Directory -Path $case
        $nonce=[guid]::NewGuid().ToString('N')
        if ((Read-HistorySha $exe) -cne $pe -or (Read-HistorySha $model) -cne $ph -or (Read-HistorySha $vmd) -cne $vh) {
            throw 'Owned history input identity mismatch.'
        }
        $env:DTD_VMD_TINY_NONCE=$nonce
        $env:DTD_VMD_TINY_FIXTURE=$vmd
        $env:DTD_VMD_TINY_OUTPUT_BASE=Join-Path $case 'tiny'
        $env:DTD_VMD_TAIL_HINT=if ($tag -ceq 'on') {'1'} else {'0'}
        $boot=Read-LocalBoot
        $begin=[Diagnostics.Stopwatch]::GetTimestamp()
        Write-Host "Owned tiny VMD history: $tag"
        & "$PSScriptRoot/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $vmd
        $end=[Diagnostics.Stopwatch]::GetTimestamp()
        $w=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
        $e=$w.vmd_history
        if ($e.pid -ne $w.pid -or $e.tid -ne $w.window_tid -or $e.process_created_100ns -ne $w.process_created_100ns -or
            $e.qpc_frequency -ne [Diagnostics.Stopwatch]::Frequency -or $e.ui.Count -ne 4) { throw 'Owned history identity mismatch.' }
        $all[$tag]=@{nonce=$nonce;pmx=$ph;pmx_after=(Read-HistorySha $model);vmd=$vh;vmd_after=(Read-HistorySha $vmd);
            pe=$pe;pe_after=(Read-HistorySha $exe);pid=$w.pid;tid=$w.window_tid;birth=$w.process_created_100ns;
            boot=$boot;boot_after=(Read-LocalBoot);frequency=$e.qpc_frequency;launch_begin=$begin;exit_end=$end;valid_exit=$true;ui=$e.ui}
    }
    $all | ConvertTo-Json -Depth 10 -Compress | Set-Content -LiteralPath (Join-Path $root 'envelope.json') -Encoding utf8
    python (Join-Path $PSScriptRoot 'reduce_tiny_vmd.py') $root
} finally {
    foreach ($k in $keys) { [Environment]::SetEnvironmentVariable($k,$saved[$k],'Process') }
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
