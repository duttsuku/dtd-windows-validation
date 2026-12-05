param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$work=(Resolve-Path -LiteralPath $Workspace).Path
$d=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../diagnostics')).Path
. (Join-Path $d 'OwnedWorkerTrace.ps1')
. (Join-Path $d 'CoarseOwnedProfile.ps1')
. (Join-Path $d 'OwnedRawQpcProof.ps1')
. (Join-Path $d 'OwnedModuleBinder.ps1')
. (Join-Path $d 'OwnedProfileLeaf.ps1')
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
$leaf=(Resolve-Path -LiteralPath './export_owned_profile_leaf.exe').Path
$cal=(Resolve-Path -LiteralPath './prove_owned_raw_qpc.exe').Path
$xperf=Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/Windows Performance Toolkit/xperf.exe'
function Get-Sha([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash}
try {
    $fixtures=Join-Path $work 'public-cpu-fixture'
    python "$PSScriptRoot/make_public_cpu_fixture.py" $fixtures
    $env:DTD_DIRECT_THREAD_PROBE='1'
    $owned=Start-TraceOwnedWorkerSession -Xperf $xperf -XperfSha (Get-Sha $xperf) -OwnerHelper $owner -OwnerSha (Get-Sha $owner) -SnapshotHelper $snap -SnapshotSha (Get-Sha $snap) -ProfileStackOnly
    $preAnchor=New-DtdPrivateRawQpcAnchor $cal
    $markWitness=@{}
    # PoseDirectory is intentionally empty at entry; keep diagnostics outside it.
    $staging=Join-Path $owned.Dir 'module-private'
    $null=New-Item -ItemType Directory -Path $staging
    $knownEditor=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
    $modWitness=@{Stage=$staging;ImageSha=(Get-Sha $knownEditor);Codeview=(Join-Path $d 'read_pe_codeview.py')
                  Instance=(Join-Path $d 'Read-ImageInstance.cs')}
    & "$PSScriptRoot/Smoke-PublicDTD.ps1" -OwnedProfileTrace $owned -OwnedProfileMarks $markWitness -OwnedModuleWitness $modWitness -Workspace $work -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid (Join-Path $fixtures 'grid-24576.pmx') -CpuMotion (Join-Path $fixtures 'shared-loop.vmd')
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
        $priorLoss=Get-DtdEtwLossStatus -ExitCode $legacy.Code -Lines @($legacy.Out -split '\r?\n')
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
    $signedMapping=$null
    if ($modWitness.Stable -and $modWitness.Stable.Pid -eq $stop.pid -and $modWitness.Stable.Birth -eq $stop.process_created_100ns) {
        $signedMapping=@{Pid=$stop.pid;Birth=$stop.process_created_100ns;Modules=$modWitness.Stable.Signed}
        Write-Host ("DTD_ETW_SIGNED_MAPPED_IMAGE "+(@{status='parallel_header_and_code_slices';proof=$modWitness.Stable.Proof} | ConvertTo-Json -Depth 6 -Compress))
    }
    $leafExact=if ($signedMapping -and $signedMapping.Modules.Count -gt 0) { $signedMapping } else { $modWitness }
    $scope=Measure-DtdOwnedProfileLeaf -Trace $owned -Stopped $sealed -Window $stop -ClockProof $clock -Helper $leaf -HelperSha (Get-Sha $leaf) -CandidateTids $ids -ExactWitness $leafExact -StableNameWitness $modWitness.Stable -BothSdkLossVerified -NoKnownXperfLoss
    Write-Host ("DTD_ETW_OWNED_LEAF "+($scope | ConvertTo-Json -Depth 8 -Compress))
    # Qualified module stack lane requires independent clock, loss, and in-run identity.
    try {
        $strongWitness=$modWitness.Pid -eq $stop.pid -and $modWitness.Birth -eq $stop.process_created_100ns -and $modWitness.Modules.Count -gt 0
        $stableWitness=$modWitness.Stable -and $modWitness.Stable.Pid -eq $stop.pid -and $modWitness.Stable.Birth -eq $stop.process_created_100ns -and $modWitness.Stable.Modules.Count -gt 0
        if ($clock.status -ceq 'raw_qpc_anchors_verified' -and ($strongWitness -or $stableWitness)) {
            $beforeMerge=Get-TraceOwnedFileSnapshot -Trace $owned -Role merged
            $beforeRaw=Get-TraceOwnedFileSnapshot -Trace $owned -Role kernel
            Assert-TraceSnapshotMatch -Observed $beforeMerge.file -Pinned $sealed.merged.file
            Assert-TraceSnapshotMatch -Observed $beforeRaw.file -Pinned $sealed.raw.file
            $nativeStack=Invoke-TraceNativeBounded -Exe $exporter -Arguments (@('--raw-profile-stack',$owned.Leaf,
              [string]$stop.pid,[string]$stop.frequency,[string]$sealed.trace_begin_qpc,[string]$sealed.trace_stop_qpc,
              [string]$stop.inner_begin,[string]$stop.inner_end)+$ids) -TimeoutMs 60000
            $ns=$nativeStack.Out | ConvertFrom-Json -ErrorAction Stop
            if ($nativeStack.Code -eq 0 -and $ns.status -ceq 'private_raw_profile_stack_exported') {
                $spool=Join-Path $owned.Dir 'worker-raw-profile-stack.jsonl'
                $manifest=Join-Path $owned.Dir 'private-module-stack.json'
                @{pid=[long]$stop.pid;birth=[long]$stop.process_created_100ns;clock=$clock.status;both_zero=$true;known_loss=$false;
                  trace=@([long]$sealed.trace_begin_qpc,[long]$sealed.trace_stop_qpc);
                  phase=@([long]$stop.inner_begin,[long]$stop.inner_end);modules=@($modWitness.Modules);
                  raw_sha=(Get-Sha $spool).ToLowerInvariant()} | ConvertTo-Json -Depth 10 -Compress |
                    Set-Content -LiteralPath $manifest -Encoding utf8 -ErrorAction Stop
                $b=$null; $candidate=$null
                if ($strongWitness) {
                    $b=Invoke-TraceNativeBounded -Exe ((Get-Command python -CommandType Application).Source) -Arguments @(
                        (Join-Path $d 'bind_owned_etw_modules.py'),$manifest,$spool,$staging)
                }
                if ($stableWitness) {
                    $privateCandidates=Join-Path $owned.Dir 'private-loaded-candidates.json'
                    @{pid=[long]$stop.pid;birth=[long]$stop.process_created_100ns;clock=$clock.status;both_zero=$true;known_loss=$false;
                      trace=@([long]$sealed.trace_begin_qpc,[long]$sealed.trace_stop_qpc);
                      phase=@([long]$stop.inner_begin,[long]$stop.inner_end);candidates=@($modWitness.Stable.Modules);
                      raw_sha=(Get-Sha $spool).ToLowerInvariant()} | ConvertTo-Json -Depth 10 -Compress |
                        Set-Content -LiteralPath $privateCandidates -Encoding utf8 -ErrorAction Stop
                    $candidate=Invoke-TraceNativeBounded -Exe ((Get-Command python -CommandType Application).Source) -Arguments @(
                        (Join-Path $d 'score_candidate_stacks.py'),$privateCandidates,$spool)
                }
                $afterMerge=Get-TraceOwnedFileSnapshot -Trace $owned -Role merged
                $afterRaw=Get-TraceOwnedFileSnapshot -Trace $owned -Role kernel
                Assert-TraceSnapshotMatch -Observed $afterMerge.file -Pinned $sealed.merged.file
                Assert-TraceSnapshotMatch -Observed $afterRaw.file -Pinned $sealed.raw.file
                if ($candidate -and $candidate.Code -eq 0) {
                    $v=$candidate.Out | ConvertFrom-Json -ErrorAction Stop
                    Write-Host ("DTD_ETW_STACK_CANDIDATES "+($v | ConvertTo-Json -Depth 9 -Compress))
                }
                if ($b) {
                    if ($b.Code -ne 0) { throw 'It did not pass the module binder.' }
                    $metric=$b.Out | ConvertFrom-Json -ErrorAction Stop
                    Write-Host ("DTD_ETW_OWNED_MODULES "+($metric | ConvertTo-Json -Depth 8 -Compress))
                }
            } else {
                if ($ns.reason -ceq 'missing_event_field' -and $ns.first_field -cmatch '^(?:thread|profile|image|stack)_raw_[a-z_]{1,24}$') {
                    Write-Host ("DTD_ETW_OWNED_MODULES raw_layout_unverified: "+$ns.first_field)
                } else { Write-Host 'DTD_ETW_OWNED_MODULES raw_stack_unavailable' }
            }
        } else { Write-Host 'DTD_ETW_OWNED_MODULES raw_clock_or_module_identity_unverified' }
    } catch { Write-Host 'DTD_ETW_OWNED_MODULES unverified' }
} finally {
    if ($null -eq $prior) { Remove-Item Env:DTD_DIRECT_THREAD_PROBE -ErrorAction SilentlyContinue } else { $env:DTD_DIRECT_THREAD_PROBE=$prior }
    if ($owned -and $owned.Active) {
       try { $null=Stop-TraceOwnedWorkerSession -Trace $owned } catch { Write-Host 'Cannot verify cleanup ownership; isolated runner will expire.' }
    }
    if ($owned -and !$owned.Active) { Remove-Item -LiteralPath $owned.Dir -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $case -Recurse -Force -ErrorAction SilentlyContinue
}
