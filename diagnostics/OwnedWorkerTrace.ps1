# Candidate driver for one independent ETW case (never dot-sources itself into
# a workflow). Existing renderer timing and unrelated CI remain unchanged.
function Invoke-TraceNativeBounded {
 [CmdletBinding()]
 param([Parameter(Mandatory)][string]$Exe,[string[]]$Arguments,[int]$TimeoutMs=45000)
 $psi=[Diagnostics.ProcessStartInfo]::new($Exe)
 $psi.UseShellExecute=$false
 $psi.CreateNoWindow=$true
 $psi.RedirectStandardOutput=$true
 $psi.RedirectStandardError=$true
 foreach($arg in $Arguments){ $psi.ArgumentList.Add($arg) }
 $child=$null
 try {
  $child=[Diagnostics.Process]::Start($psi)
  if(!$child){throw 'Native ETW helper not started.'}
  $stdout=$child.StandardOutput.ReadToEndAsync()
  $stderr=$child.StandardError.ReadToEndAsync()
  if(!$child.WaitForExit($TimeoutMs) -or !$stdout.Wait(1000) -or !$stderr.Wait(1000)) {
   throw 'Native ETW helper did not complete.'
  }
  if($stdout.Result.Length -gt 262144 -or $stderr.Result.Length -gt 262144){
   throw 'Native ETW helper exceeded output bound.'
  }
  [pscustomobject]@{Code=$child.ExitCode;Out=$stdout.Result;Err=$stderr.Result}
 } finally {
  if($child){
   try{
    if(!$child.HasExited){$child.Kill();$null=$child.WaitForExit(1000)}
   } finally{$child.Dispose()}
  }
 }
}
function Resolve-TracePinnedTool {
 param([string]$Path,[string]$Sha)
 $file=(Resolve-Path -LiteralPath $Path -ErrorAction Stop).Path
 if($Sha -cnotmatch '^[A-Fa-f0-9]{64}$' -or
    (Get-FileHash -LiteralPath $file -Algorithm SHA256 -ErrorAction Stop).Hash -ine $Sha){
  throw 'A pinned ETW helper changed.'
 }
 $file
}
function Get-TraceOwnedFileSnapshot {
 param([hashtable]$Trace,[ValidateSet('kernel','merged')][string]$Role)
 $run=Invoke-TraceNativeBounded -Exe $Trace.Snapshot -Arguments @($Trace.Leaf,$Role)
 if($run.Code -ne 0 -or $run.Err.Length -ne 0 -or $run.Out -cnotmatch '\A[^\r\n]{1,1024}\r?\n\z'){
  throw 'Could not snapshot an owned ETL.'
 }
 # The portable pair gate verifies schema/fields after transport.
 $row=$run.Out | ConvertFrom-Json -AsHashtable -ErrorAction Stop
 [ordered]@{file=$row;observed_qpc=[Diagnostics.Stopwatch]::GetTimestamp()}
}
function Start-TraceOwnedWorkerSession {
 param([string]$Xperf,[string]$XperfSha,[string]$OwnerHelper,[string]$OwnerSha,
       [string]$SnapshotHelper,[string]$SnapshotSha,[switch]$ProfileStackOnly)
 if(!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted'){throw 'Disposable Windows runner only.'}
 $exe=Resolve-TracePinnedTool $Xperf $XperfSha
 $owner=Resolve-TracePinnedTool $OwnerHelper $OwnerSha
 $snap=Resolve-TracePinnedTool $SnapshotHelper $SnapshotSha
 $systemLogman=Join-Path $env:SystemRoot 'System32/logman.exe'
 $listing=Invoke-TraceNativeBounded -Exe $systemLogman -Arguments @('query','-ets')
 if($listing.Code -ne 0 -or $listing.Out -match '(?im)^\s*NT Kernel Logger(?:\s|$)'){
  throw 'Cannot establish exclusive kernel trace ownership.'
 }
 $token=[guid]::NewGuid().ToString('N')
 $leaf='dtd-cpu-'+$token
 $dir=Join-Path $env:RUNNER_TEMP $leaf
 $null=New-Item -ItemType Directory -Path $dir -ErrorAction Stop
 $raw=Join-Path $dir 'kernel.etl'
 $merged=Join-Path $dir 'cpu.etl'
 $providers=if ($ProfileStackOnly) {'PROC_THREAD+LOADER+PROFILE'} else {'PROC_THREAD+LOADER+PROFILE+CSWITCH+DISPATCHER'}
 $stacks=if ($ProfileStackOnly) {'Profile'} else {'Profile+CSwitch+ReadyThread'}
 $start=Invoke-TraceNativeBounded -Exe $exe -Arguments @(
  '-on',$providers,'-stackwalk',$stacks,
  '-BufferSize','256','-MinBuffers','32','-MaxBuffers','128','-MaxFile','192',
  '-FileMode','Sequential','-ClockType','PerfCounter','-f',$raw)
 if($start.Code -ne 0){throw 'Owned worker trace did not start.'}
 $active=@{Token=$token;Leaf=$leaf;Dir=$dir;Tool=$exe;Owner=$owner;Snapshot=$snap;
   RawPath=$raw;MergedPath=$merged;Active=$true;BeginQpc=[Diagnostics.Stopwatch]::GetTimestamp()}
 if((Invoke-TraceNativeBounded -Exe $owner -Arguments @($leaf)).Code -ne 0){
  # Do not stop a session that the query did not prove belongs to us.
  throw 'New kernel session path could not be independently confirmed.'
 }
 $active
}
function Stop-TraceOwnedWorkerSession {
 param([Parameter(Mandatory)][hashtable]$Trace)
 if(!$Trace.Active -or
    (Invoke-TraceNativeBounded -Exe $Trace.Owner -Arguments @($Trace.Leaf)).Code -ne 0){
  throw 'Ownership unverified; refusing to stop a kernel session.'
 }
 # Never use combined stop-and-merge -d here. The raw snapshot must be
 # independently acquired between stopping and the separate xperf merge.
 $stop=Invoke-TraceNativeBounded -Exe $Trace.Tool -Arguments @('-stop','NT Kernel Logger')
 $traceEnd=[Diagnostics.Stopwatch]::GetTimestamp()
 if($stop.Code -ne 0){throw 'Owned worker trace stop did not complete.'}
 $Trace.Active=$false
 $raw=Get-TraceOwnedFileSnapshot $Trace 'kernel'
 if(Test-Path -LiteralPath $Trace.MergedPath){throw 'Merged ETL already exists.'}
 $mergeStart=[Diagnostics.Stopwatch]::GetTimestamp()
 $merge=Invoke-TraceNativeBounded -Exe $Trace.Tool -Arguments @('-merge',$Trace.RawPath,$Trace.MergedPath)
 $mergeEnd=[Diagnostics.Stopwatch]::GetTimestamp()
 if($merge.Code -ne 0){throw 'Separate owned xperf merge did not complete.'}
 $merged=Get-TraceOwnedFileSnapshot $Trace 'merged'
 $stillRaw=Get-TraceOwnedFileSnapshot $Trace 'kernel'
 foreach($k in 'leaf','volume','file_id','bytes','sha256'){
  if($stillRaw.file[$k] -cne $raw.file[$k]){throw 'Original ETL changed during merge.'}
 }
 [ordered]@{
  trace_begin_qpc=$Trace.BeginQpc;trace_stop_qpc=$traceEnd;raw=$raw;merged=$merged
  merge=[ordered]@{session_token=$Trace.Token;engine='xperf_owned_merge';started_qpc=$mergeStart
   completed_qpc=$mergeEnd;exit_code=0;output_absent_before=$true;input=$raw.file;output=$merged.file}
 }
}

function Assert-TraceSnapshotMatch {
 param([System.Collections.IDictionary]$Observed,[System.Collections.IDictionary]$Pinned)
 foreach($k in 'leaf','volume','file_id','bytes','sha256'){
  if($Observed[$k] -cne $Pinned[$k]){throw 'ETL identity changed during evidence export.'}
 }
}
function Complete-TraceOwnedWorkerEvidence {
 [CmdletBinding()]
 param([hashtable]$Trace,[System.Collections.IDictionary]$Stopped,
       [object[]]$Windows,[System.Collections.IDictionary]$Target,
       [string]$LossHelper,[string]$LossHelperSha,[string]$Exporter,[string]$ExporterSha,
       [string]$PairGate,[uint32[]]$WorkerTids,[switch]$ClockAligned,
       [switch]$ReaderCalibrationVerified,[switch]$PrivateDecoderCalibration)
 if(!$ClockAligned -or !$ReaderCalibrationVerified -or $Trace.Active -or $Windows.Count -ne 3){
  throw 'Worker evidence requires three independently calibrated windows, finalized owned trace and real reader calibration.'
 }
 if($WorkerTids.Count -lt 1 -or $WorkerTids.Count -gt 16 -or $WorkerTids -contains 0 -or
    @($WorkerTids|Sort-Object -Unique).Count -ne $WorkerTids.Count -or $WorkerTids -contains $Windows[0].window_tid -or
    $Target.pid -ne $Windows[0].pid -or $Target.birth_qpc -ge $Windows[0].inner_begin){
  throw 'Target worker thread IDs missing, duplicate, or include the UI caller.'
 }
 $gatePath=(Resolve-Path -LiteralPath $PairGate -ErrorAction Stop).Path
 $export=Resolve-TracePinnedTool $Exporter $ExporterSha
 $native=Resolve-TracePinnedTool $LossHelper $LossHelperSha
 $before=@{}
 foreach($r in 'kernel','merged'){$before[$r]=Get-TraceOwnedFileSnapshot $Trace $r}
 $lossStart=[Diagnostics.Stopwatch]::GetTimestamp()
 $shadowLine=Invoke-WorkerEtwLossShadow -Trace $Trace -Windows $Windows -Helper $native -HelperSha256 $LossHelperSha -OwnedAndStopped -ClockAligned
 $lossEnd=[Diagnostics.Stopwatch]::GetTimestamp()
 $shadow=$shadowLine|ConvertFrom-Json -AsHashtable -ErrorAction Stop
 # The pair gate binds the actual canonical envelope SHA to both read roles.
 $reads=@(foreach($role in 'kernel','merged'){
  $after=Get-TraceOwnedFileSnapshot $Trace $role
  [ordered]@{role=$role;session_token=$Trace.Token;before=$before[$role].file;after=$after.file;
   start_qpc=$lossStart;finish_qpc=$lossEnd;phase_seal_sha256=$shadow.sha256}
 })
 $boundTarget=[ordered]@{
  exe_sha256=$Target.exe_sha256;pmx_sha256=$Target.pmx_sha256;vmd_sha256=$Target.vmd_sha256
  pid=$Target.pid;birth_qpc=$Target.birth_qpc;trace_begin_qpc=$Stopped.trace_begin_qpc
  trace_stop_qpc=$Stopped.trace_stop_qpc
 }
 $pair=[ordered]@{schema=1;origin='native_owned_dtd';session_token=$Trace.Token
  sdk_reader_calibration='native_synthetic_positive_and_negative_passed';target=$boundTarget
  merge=$Stopped.merge;raw=$Stopped.raw;merged=$Stopped.merged;reads=$reads;loss_shadow=$shadow}
 $pairRaw=ConvertTo-Json -InputObject $pair -Depth 16 -Compress
 $pairLine=$pairRaw | python $gatePath
 if($LASTEXITCODE -ne 0 -or !$pairLine -or @($pairLine).Count -ne 1){throw 'Raw/merged ETL continuity unverified.'}
 if($shadow.record.status -cne 'verified_loss_only'){
  if(!$PrivateDecoderCalibration -or $shadow.record.reason -ceq 'known_loss'){
   return [pscustomobject]@{Status='no_rank';LossShadow=$shadowLine;Pair=$pairLine}
  }
  # Explicitly unqualified decoder calibration: it cannot cross the rank gate.
  $exportStatus='private_calibration_only_no_rank'
 } else {
  $exportStatus='private_decode_only_no_rank_yet'
 }
 $arguments=@($Trace.Leaf,[string]$Target.pid,[string]$Windows[0].frequency,
              [string]$Stopped.trace_begin_qpc,[string]$Stopped.trace_stop_qpc)
 $arguments+=@($WorkerTids|ForEach-Object{[string]$_})
 $beforeExport=Get-TraceOwnedFileSnapshot $Trace 'merged'
 Assert-TraceSnapshotMatch -Observed $beforeExport.file -Pinned $Stopped.merged.file
 $nativeExport=Invoke-TraceNativeBounded -Exe $export -Arguments $arguments -TimeoutMs 48000
 if($nativeExport.Code -ne 0 -or $nativeExport.Err.Length -ne 0 -or
    $nativeExport.Out -cnotmatch '\A[^\r\n]{1,1024}\r?\n\z'){
  return [pscustomobject]@{Status='native_export_unverified_no_rank';LossShadow=$shadowLine;Pair=$pairLine}
 }
 $afterExport=Get-TraceOwnedFileSnapshot $Trace 'merged'
 Assert-TraceSnapshotMatch -Observed $afterExport.file -Pinned $Stopped.merged.file
 $outcome=$nativeExport.Out|ConvertFrom-Json -AsHashtable -ErrorAction Stop
 if($outcome.Count -ne 2 -or
    $outcome.status -cne 'private_worker_rows_exported' -or $outcome.rows -lt 1 -or $outcome.rows -gt 100000){
  throw 'Native export acknowledgment invalid.'
 }
 # Keep actual spool identity private; return no filesystem path.
 $spool=Join-Path $Trace.Dir 'worker-events.jsonl'
 $digest=(Get-FileHash -LiteralPath $spool -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()
 [pscustomobject]@{Status=$exportStatus;LossShadow=$shadowLine;Pair=$pairLine;
   Rows=$outcome.rows;PrivateSpoolSha256=$digest}
}
