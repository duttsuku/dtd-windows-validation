# xperf does not document stable output when trace loss cannot be established.
function Get-DtdEtwLossStatus([int]$ExitCode, [string[]]$Lines) {
 $zero=@{}
 $malformed=$false
 foreach ($line in $Lines) {
  if ($line -match '(?i)^\s*(Events|Buffers)\s*Lost\s*[:=,]?\s*(\d+)\s*$') {
   $field=$Matches[1]
   $digits=$Matches[2]
   if ($digits -cnotmatch '^[0-9]+$') { $malformed=$true; continue }
   if ($digits -cnotmatch '^0+$') { return 'lost' }
   $zero[$field]=$true
  } elseif ($line -match '(?i)^\s*(Events|Buffers)\s*Lost\b') {
   $malformed=$true
  }
 }
 if ($ExitCode -eq 0 -and !$malformed -and $zero.ContainsKey('Events') -and $zero.ContainsKey('Buffers')) {
  return 'verified'
 }
 return 'unknown'
}
