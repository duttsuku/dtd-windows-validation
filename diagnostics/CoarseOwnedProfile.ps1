# No output except bounded known sanitized statuses/aggregate. Dot-source after OwnedWorkerTrace.ps1 and EtwTraceLoss.ps1.
function New-DtdOwnedProfileMark {
 param([hashtable]$Trace,[ValidateRange(1,4)][int]$Index)
 if (!$Trace.Active -or $Trace.Token -cnotmatch '^[0-9a-f]{32}$') { return $null }
 $q0=[Diagnostics.Stopwatch]::GetTimestamp()
 $m=Invoke-TraceNativeBounded -Exe $Trace.Tool -Arguments @('-m',("dtd-"+$Trace.Token+"-"+$Index)) -TimeoutMs 3000
 $q1=[Diagnostics.Stopwatch]::GetTimestamp()
 if ($m.Code -eq 0 -and $q1 -gt $q0) { return [pscustomobject]@{Q0=$q0;Q1=$q1} }
}
function Measure-DtdOwnedCoarseProfile {
 [CmdletBinding()]
 param([Parameter(Mandatory)][hashtable]$Trace,[Parameter(Mandatory)]$Stopped,
       [Parameter(Mandatory)][object[]]$Marks,[Parameter(Mandatory)]$Window,
       [Parameter(Mandatory)][string]$LossHelper,[Parameter(Mandatory)][string]$LossHelperSha,
       [string]$Parser=(Join-Path $PSScriptRoot 'coarse_xperf_profile.py'))
 $ownsDump=$false;$dump=$null;$prior=$env:_NT_SYMBOL_PATH;$priorAlt=$env:_NT_ALT_SYMBOL_PATH
 try {
  if ($Trace.Active -or $Marks.Count -ne 4 -or $Window.label -cne 'ray-off-stopped' -or
      $Window.frequency -ne [Diagnostics.Stopwatch]::Frequency -or
      $Window.inner_begin -lt $Stopped.trace_begin_qpc -or $Window.inner_end -gt $Stopped.trace_stop_qpc -or
      $Window.process_cpu -lt 0.01 -or $Stopped.raw.file.file_id -ceq $Stopped.merged.file.file_id -or
      $Stopped.raw.file.sha256 -ceq $Stopped.merged.file.sha256) { return @{status='invalid_witness'} }
  if ($Stopped.merge.session_token -cne $Trace.Token -or $Stopped.merge.engine -cne 'xperf_owned_merge' -or
      $Stopped.merge.output_absent_before -ne $true -or $Stopped.merge.exit_code -ne 0 -or
      $Marks[0].Q0 -lt $Stopped.trace_begin_qpc -or $Marks[3].Q1 -gt $Stopped.trace_stop_qpc) {
      return @{status='invalid_witness'}
  }
  $beforeRaw=Get-TraceOwnedFileSnapshot -Trace $Trace -Role kernel
  $beforeMerged=Get-TraceOwnedFileSnapshot -Trace $Trace -Role merged
  Assert-TraceSnapshotMatch -Observed $beforeRaw.file -Pinned $Stopped.raw.file
  Assert-TraceSnapshotMatch -Observed $beforeMerged.file -Pinned $Stopped.merged.file
  $helper=Resolve-TracePinnedTool $LossHelper $LossHelperSha
  $path=@{kernel=$Trace.RawPath;merged=$Trace.MergedPath}
  foreach ($role in 'kernel','merged') {
   $l=Invoke-TraceNativeBounded -Exe $helper -Arguments @($Trace.Leaf,$role)
   $result=$l.Out | ConvertFrom-Json -ErrorAction Stop
   if ($l.Code -ne 0 -or $result.schema -ne 1 -or $result.method -cne 'open_trace' -or
       $result.source -cne $role -or $result.status -cne 'verified' -or
       $null -eq $result.events_lost -or $result.events_lost -ne 0 -or
       $null -eq $result.buffers_lost -or $result.buffers_lost -ne 0) { return @{status='sdk_loss_not_verified_zero'} }
   $s=Invoke-TraceNativeBounded -Exe $Trace.Tool -Arguments @('-i',$path[$role],'-a','tracestats','-timespan')
   $loss=Get-DtdEtwLossStatus -ExitCode $s.Code -Lines @($s.Out -split '\r?\n')
   if ($loss -ceq 'lost') { return @{status='xperf_known_loss'} }
  }
  $dump=Join-Path $Trace.Dir 'coarse-profile-private.csv'
  if (Test-Path -LiteralPath $dump) { return @{status='mark_sidecar_exists'} }
  $ownsDump=$true
  $d=Invoke-TraceNativeBounded -Exe $Trace.Tool -Arguments @('-i',$Trace.MergedPath,'-o',$dump,'-a','dumper')
  if ($d.Code -ne 0 -or !(Test-Path -LiteralPath $dump -PathType Leaf)) { return @{status='mark_export_failed'} }
  $bounds=@(foreach ($mark in $Marks) { [string]$mark.Q0;[string]$mark.Q1 })
  $r=Invoke-TraceNativeBounded -Exe ((Get-Command python -CommandType Application).Source) -Arguments (
     @($Parser,'marks',$dump,$Trace.Token,[string]$Window.frequency,[string]$Window.inner_begin,[string]$Window.inner_end)+$bounds)
  if ($r.Code -ne 0) { return @{status='clock_alignment_unverified'} }
  $range=$r.Out | ConvertFrom-Json -ErrorAction Stop
  $env:_NT_SYMBOL_PATH='';$env:_NT_ALT_SYMBOL_PATH=''
  $x=Invoke-TraceNativeBounded -Exe $Trace.Tool -Arguments @('-i',$Trace.MergedPath,'-a','profile','-detail','-range',"$($range.begin_us)us","$($range.end_us)us")
  if ($x.Code -ne 0) { return @{status='xperf_profile_failed'} }
  $parsed=$x.Out | & python $Parser profile ([string]$Window.pid) 2>$null
  if ($LASTEXITCODE -ne 0) { return @{status='profile_no_valid_rows'} }
  $observed=Get-TraceOwnedFileSnapshot -Trace $Trace -Role merged
  $afterRaw=Get-TraceOwnedFileSnapshot -Trace $Trace -Role kernel
  try {
   Assert-TraceSnapshotMatch -Observed $observed.file -Pinned $Stopped.merged.file
   Assert-TraceSnapshotMatch -Observed $afterRaw.file -Pinned $Stopped.raw.file
  } catch { return @{status='owned_evidence_mutated'} }
  return ($parsed | ConvertFrom-Json -ErrorAction Stop)
 } catch { return @{status='coarse_profile_unverified'} } finally {
  $env:_NT_SYMBOL_PATH=$prior;$env:_NT_ALT_SYMBOL_PATH=$priorAlt
  if ($ownsDump) { Remove-Item -LiteralPath $dump -Force -ErrorAction SilentlyContinue }
 }
}
