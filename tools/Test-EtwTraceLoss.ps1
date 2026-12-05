$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'EtwTraceLoss.ps1')
$events='Events Lost: 0'
$buffers='Buffers Lost: 0'
$cases=@(
 @{ Name='both'; Code=0; Lines=@('events lost = 00','Buffers Lost,0'); Want='verified' }
 @{ Name='missing'; Code=0; Lines=@($events); Want='unknown' }
 @{ Name='command failure'; Code=1; Lines=@($events,$buffers); Want='unknown' }
 @{ Name='repeated zeros'; Code=0; Lines=@($events,$buffers,$events,$buffers); Want='verified' }
 @{ Name='nonzero last'; Code=0; Lines=@($events,$buffers,'Events Lost: 2'); Want='lost' }
 @{ Name='nonzero first'; Code=0; Lines=@('Buffers Lost: 2',$events,$buffers); Want='lost' }
 @{ Name='negative alongside zero'; Code=0; Lines=@('Events Lost: -1',$events,$buffers); Want='unknown' }
 @{ Name='plus alongside zero'; Code=0; Lines=@($events,$buffers,'Buffers Lost: +0'); Want='unknown' }
 @{ Name='malformed plus explicit loss'; Code=1; Lines=@('Events Lost: +0','Buffers Lost: 3'); Want='lost' }
)
foreach ($case in $cases) {
 $actual=Get-DtdEtwLossStatus -ExitCode $case.Code -Lines $case.Lines
 if ($actual -cne $case.Want) {
  throw ('{0}: got {1}, expected {2}' -f $case.Name,$actual,$case.Want)
 }
}
Write-Host "ETW trace-loss parser: $($cases.Count) cases passed."
