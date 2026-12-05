$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
. ./diagnostics/OwnedWorkerTrace.ps1
. ./diagnostics/CoarseOwnedProfile.ps1
$xperf=Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/Windows Performance Toolkit/xperf.exe'
$owner=(Resolve-Path './verify_kernel_session.exe').Path
$snap=(Resolve-Path './snapshot_owned_etl.exe').Path
$loss=(Resolve-Path './read_owned_etl_loss.exe').Path
function Sha([string]$path){(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
$trace=$null
try {
 $trace=Start-TraceOwnedWorkerSession -Xperf $xperf -XperfSha (Sha $xperf) -OwnerHelper $owner -OwnerSha (Sha $owner) -SnapshotHelper $snap -SnapshotSha (Sha $snap)
 $marks=@(foreach($i in 1,2){New-DtdOwnedProfileMark -Trace $trace -Index $i;Start-Sleep -Milliseconds 200})
 $begin=[Diagnostics.Stopwatch]::GetTimestamp()
 Start-Sleep -Seconds 9
 $end=[Diagnostics.Stopwatch]::GetTimestamp()
 $marks+=@(foreach($i in 3,4){Start-Sleep -Milliseconds 200; New-DtdOwnedProfileMark -Trace $trace -Index $i})
 $sealed=Stop-TraceOwnedWorkerSession -Trace $trace
 $ok=$true
 foreach($role in 'kernel','merged'){
  $s=Invoke-TraceNativeBounded -Exe $loss -Arguments @($trace.Leaf,$role)
  $j=$s.Out|ConvertFrom-Json
  if($s.Code -ne 0 -or $j.schema -ne 1 -or $j.source -cne $role -or $j.method -cne 'open_trace' -or $j.status -cne 'verified' -or $null -eq $j.events_lost -or $null -eq $j.buffers_lost -or $j.events_lost -ne 0 -or $j.buffers_lost -ne 0){$ok=$false}
 }
 if(!$ok -or $marks.Count -ne 4) {
  Write-Host ('DTD_MARK_CALIBRATION '+(@{status='gate_not_met';zero_loss=$ok;witnesses=$marks.Count}|ConvertTo-Json -Compress)); return
 }
 $dumper=Join-Path $trace.Dir 'owned-dumper.csv'
 $markfile=Join-Path $trace.Dir 'owned-mark-list.csv'
 $a=Invoke-TraceNativeBounded -Exe $xperf -Arguments @('-i',$trace.MergedPath,'-o',$dumper,'-a','dumper')
 $b=Invoke-TraceNativeBounded -Exe $xperf -Arguments @('-i',$trace.MergedPath,'-o',$markfile,'-a','marks')
 if(!(Test-Path -LiteralPath $markfile -PathType Leaf) -and $b.Code -eq 0 -and $b.Out.Length){
  New-Item -Path $markfile -ItemType File -ErrorAction Stop|Out-Null
  Set-Content -LiteralPath $markfile -Value $b.Out
 }
 $bounds=@(foreach($m in $marks){[string]$m.Q0;[string]$m.Q1})
 Assert-TraceSnapshotMatch -Observed (Get-TraceOwnedFileSnapshot -Trace $trace -Role kernel).file -Pinned $sealed.raw.file
 Assert-TraceSnapshotMatch -Observed (Get-TraceOwnedFileSnapshot -Trace $trace -Role merged).file -Pinned $sealed.merged.file
 $out=python ./diagnostics/calibrate_marker_format.py $trace.Token ([string][Diagnostics.Stopwatch]::Frequency) ([string]$begin) ([string]$end) $dumper $markfile @bounds
 Write-Host ("DTD_MARK_CALIBRATION "+$out)
} finally {
 if($trace -and $trace.Active){try{$null=Stop-TraceOwnedWorkerSession -Trace $trace}catch{Write-Host 'Owned calibration cleanup could not confirm stop.'}}
 if ($trace -and !$trace.Active) {Remove-Item -LiteralPath $trace.Dir -Recurse -Force -ErrorAction SilentlyContinue}
}
