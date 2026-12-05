param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$work=(Resolve-Path -LiteralPath $Workspace).Path
$d=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../diagnostics')).Path
. (Join-Path $d 'OwnedWorkerTrace.ps1')
. (Join-Path $d 'CoarseOwnedProfile.ps1')
. (Join-Path $d 'OwnedRawQpcProof.ps1')
. (Join-Path $PSScriptRoot 'EtwTraceLoss.ps1')
$owned=$null
$tag=[guid]::NewGuid().ToString('N')
$case=Join-Path $env:RUNNER_TEMP ('dtd-etw-owned-app-'+$tag)
$null=New-Item -ItemType Directory -Path $case
$prior=$env:DTD_DIRECT_THREAD_PROBE
# Each bundled executable was just built from this isolated checkout.
$owner=(Resolve-Path -LiteralPath './verify_kernel_session.exe').Path
$snap=(Resolve-Path -LiteralPath './snapshot_owned_etl.exe').Path
$loss=(Resolve-Path -LiteralPath './read_owned_etl_loss.exe').Path
$exporter=(Resolve-Path -LiteralPath './export_owned_kernel_rows.exe').Path
$cal=(Resolve-Path -LiteralPath './prove_owned_raw_qpc.exe').Path
$xperf=Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/Windows Performance Toolkit/xperf.exe'
function Get-Sha([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash}
try {
    $fixtures=Join-Path $work 'public-cpu-fixture'
    python "$PSScriptRoot/make_public_cpu_fixture.py" $fixtures
    $env:DTD_DIRECT_THREAD_PROBE='1'
    $owned=Start-TraceOwnedWorkerSession -Xperf $xperf -XperfSha (Get-Sha $xperf) -OwnerHelper $owner -OwnerSha (Get-Sha $owner) -SnapshotHelper $snap -SnapshotSha (Get-Sha $snap)
    $preAnchor=New-DtdPrivateRawQpcAnchor $cal
    $markWitness=@{}
    & "$PSScriptRoot/Smoke-PublicDTD.ps1" -OwnedProfileTrace $owned -OwnedProfileMarks $markWitness -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid (Join-Path $fixtures 'grid-24576.pmx') -CpuMotion (Join-Path $fixtures 'shared-loop.vmd')
    $postAnchor=New-DtdPrivateRawQpcAnchor $cal
    $sealed=Stop-TraceOwnedWorkerSession -Trace $owned
    if (($sealed.raw.file.file_id -ceq $sealed.merged.file.file_id) -or
        ($sealed.raw.file.sha256 -ceq $sealed.merged.file.sha256)) { throw 'Trace raw and merge are not independent.' }
    $z=Get-Content -LiteralPath (Join-Path $case 'window.json') -Raw | ConvertFrom-Json
    $rows=@($z.residual_windows)
    if ($rows.Count -ne 3 -or ($rows.label -join '|') -cne 'ray-off-play-a|ray-off-stopped|ray-off-play-b') { throw 'Owned window identity invalid.' }
    $stop=$rows[1]
    foreach ($w in $rows) {
        if ($w.pid -ne $stop.pid -or $w.process_created_100ns -ne $stop.process_created_100ns -or
            $w.window_tid -ne $stop.window_tid -or $w.frequency -ne $stop.frequency -or
            $w.inner_begin -lt $sealed.trace_begin_qpc -or $w.inner_end -gt $sealed.trace_stop_qpc) { throw 'ETW does not bracket same owned process windows.' }
    }
    $native=Join-Path $case 'thread-private.json'
    @{before=$stop.native_thread_start;after=$stop.native_thread_end;window=$stop} | ConvertTo-Json -Depth 13 -Compress | Set-Content -LiteralPath $native -Encoding utf8
    try {
        Write-Host 'Thread CPU measured independently during ETW run'
        python "$PSScriptRoot/merge_direct_thread_cpu.py" $native
    } catch { Write-Host 'Independent ETW-run native thread snapshot unavailable.' }
    $marks=@(foreach ($i in 1..4) { if ($null -ne $markWitness[$i]) { $markWitness[$i] } })
    if ($marks.Count -ne 4) {
        Write-Host 'DTD_ETW_COARSE {"status":"four_marks_unavailable"}'
    } else {
        $moduleSummary=Measure-DtdOwnedCoarseProfile -Trace $owned -Stopped $sealed -Marks $marks -Window $stop `
            -LossHelper $loss -LossHelperSha (Get-Sha $loss) -Parser (Join-Path $d 'coarse_xperf_profile.py')
        Write-Host ("DTD_ETW_COARSE "+($moduleSummary | ConvertTo-Json -Depth 5 -Compress))
    }
    $allGood=$true
    foreach ($role in 'kernel','merged') {
        $nativeLoss=Invoke-TraceNativeBounded -Exe $loss -Arguments @($owned.Leaf,$role)
        $statement=$nativeLoss.Out | ConvertFrom-Json -ErrorAction Stop
        $validLoss=$statement.schema -eq 1 -and $statement.method -ceq 'open_trace' -and $statement.source -ceq $role
        if (!$validLoss) { throw 'Unexpected native ETL reader record.' }
        if ($nativeLoss.Code -ne 0 -or $statement.status -cne 'verified' -or
            $null -eq $statement.events_lost -or $statement.events_lost -ne 0 -or
            $null -eq $statement.buffers_lost -or $statement.buffers_lost -ne 0) { $allGood=$false }
        $source=if ($role -ceq 'kernel') { $owned.RawPath } else { $owned.MergedPath }
        $legacy=Invoke-TraceNativeBounded -Exe $xperf -Arguments @('-i',$source,'-a','tracestats','-timespan')
        $priorLoss=Get-DtdEtwLossStatus -ExitCode $legacy.Code -Lines @($legacy.Out -split '
?
')
        if ($priorLoss -ceq 'lost') { $allGood=$false }
        Write-Host ("Owned DTD ETW loss gate "+$role+": "+($statement | ConvertTo-Json -Compress))
        Write-Host ("Separate xperf loss-text gate "+$role+": "+$priorLoss)
    }
    if (!$allGood) { Write-Host 'DTD worker attribution unavailable: no positive native loss proof.'; return }
    $clock=Get-DtdOwnedRawQpcProof -Helper $cal -Trace $owned -Stopped $sealed -Windows $rows -Pre $preAnchor -Post $postAnchor -BothSdkLossVerified
    Write-Host ("DTD_ETW_RAW_QPC "+($clock | ConvertTo-Json -Compress))
    $maxCount=8
    $ids=@($stop.threads | Where-Object {$_.Tid -ne $stop.window_tid -and $_.Total -gt 0} |
             Sort-Object Total -Descending | Select-Object -First $maxCount | ForEach-Object {[string]$_.Tid})
    if (!$ids.Count -or @($ids | Sort-Object -Unique).Count -ne $ids.Count) { throw 'No distinct high-CPU lifetime candidates.' }
    $export=Invoke-TraceNativeBounded -Exe $exporter -Arguments (@($owned.Leaf,[string]$stop.pid,[string]$stop.frequency,
               [string]$sealed.trace_begin_qpc,[string]$sealed.trace_stop_qpc)+$ids) -TimeoutMs 60000
    if ($export.Code -ne 0) {
       $v=$export.Out | ConvertFrom-Json -ErrorAction SilentlyContinue
       $reasons=@('arguments','owned_path','open_trace','header_unsealed','header_loss','header_pointer_width',
                  'header_clock_kind','header_clock_frequency','spool_create','consume_trace','close_trace',
                  'spool_flush','missing_event_field','no_buffers','no_profile_samples','no_rows','row_or_spool_limit',
                  'spool_write','row_format','callback_exception','null_buffer','buffer_loss','buffer_limit','buffer_timeout')
       if ($export.Code -eq 2 -and $v.status -ceq 'worker_event_export_unverified' -and $v.reason -cin $reasons -and
           $v.first_field -cmatch '^(none|(?:profile|image|stack|cswitch|ready|thread)_[a-z0-9_]{1,24})$') {
          $diagnostic=@{status='worker_event_export_unverified';reason=$v.reason;first_field=$v.first_field;
             field_failures=[int]$v.field_failures;rows=[int]$v.rows;profile_samples=[int]$v.profile_samples;buffers=[int]$v.buffers}
          Write-Host ("DTD_ETW_NATIVE_DECODER "+($diagnostic | ConvertTo-Json -Compress))
       }
       if ($clock.status -ceq 'raw_qpc_anchors_verified') {
          $narrow=Invoke-TraceNativeBounded -Exe $exporter -Arguments (@('--profile-only',$owned.Leaf,[string]$stop.pid,[string]$stop.frequency,
                     [string]$stop.inner_begin,[string]$stop.inner_end)+$ids) -TimeoutMs 60000
          if ($narrow.Code -eq 0) {
             $n=$narrow.Out | ConvertFrom-Json -ErrorAction Stop
             if ($n.status -ceq 'private_profile_only_rows_exported' -and $n.profile_samples -gt 0) {
                 Write-Host ("DTD_ETW_SCOPED_PROFILE_ROWS "+[int]$n.profile_samples+" (count only, no module/worker attribution).")
             }
          } else {
             $n=$narrow.Out | ConvertFrom-Json -ErrorAction SilentlyContinue
             if ($n.status -ceq 'worker_event_export_unverified' -and $n.reason -cin $reasons) {
                 Write-Host ("DTD_ETW_SCOPED_PROFILE_UNVERIFIED "+$n.reason)
             }
          }
       }
       Write-Host 'DTD worker event export unavailable; counters above remain separate.'
       return
    }
    $e=$export.Out | ConvertFrom-Json -ErrorAction Stop
    if ($e.status -cne 'private_worker_rows_exported' -or $e.rows -le 0 -or $e.rows -gt 100000) {
        throw 'Unexpected private exporter record.'
    }
    Write-Host ("Owned sealed DTD worker rows available for local validation: "+$e.rows+" (not a stack attribution; exact image/stack and independent clock gates remain).")
    # A later verified exact image/PDB binder must consume rows here before
    # any claim. Never publish ETL, JSONL or any local identifier.
} finally {
    if ($null -eq $prior) { Remove-Item Env:DTD_DIRECT_THREAD_PROBE -ErrorAction SilentlyContinue } else { $env:DTD_DIRECT_THREAD_PROBE=$prior }
    if ($owned -and $owned.Active) {
       try { $null=Stop-TraceOwnedWorkerSession -Trace $owned } catch { Write-Host 'Cannot verify cleanup ownership; isolated runner will expire.' }
    }
    if ($owned -and !$owned.Active) { Remove-Item -LiteralPath $owned.Dir -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $case -Recurse -Force -ErrorAction SilentlyContinue
}
