function Invoke-DtdOwnedUvEdit {
 [CmdletBinding()]
 param([Diagnostics.Process]$Editor,[IntPtr]$EditorHwnd,[string]$CaptureDirectory,
       [ValidateRange(0,12000)][int]$Frame=0)
 $ErrorActionPreference='Stop'
 if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) {
    throw 'Owned UV edits require disposable Windows.'
 }
 $d=Get-Item -LiteralPath $CaptureDirectory -Force
 $p=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd([IO.Path]::DirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar
 if ($d -isnot [IO.DirectoryInfo] -or $d.LinkType -or !$d.FullName.StartsWith($p,[StringComparison]::OrdinalIgnoreCase)) {
    throw 'Expected private owned UV capture directory.'
 }
 $id=[uint32]$Editor.Id;$created=$Editor.StartTime.ToFileTimeUtc();$hz=[Diagnostics.Stopwatch]::Frequency
 $tid=[DtdUvEditUi]::Verify($EditorHwnd,$id)
 [DtdUvEditUi]::Configure($EditorHwnd,$id,$Frame)
 if ([DtdUvEditUi]::UvCurrentFrame($EditorHwnd,$id) -ne $Frame) { throw 'Observed desired UV edit frame missing.' }
 $labels=@('uv1-base','uv1-weighted','uv1-restored','uv2-base','uv2-weighted','uv2-restored')
 $parts=@()
 for ($j=0;$j -lt 6;++$j) {
    $name=if($j -lt 3){'UVCase2'}else{'UVCase1'}
    $value=if($j -eq 1 -or $j -eq 4){50}else{0}
    $w=[DtdUvEditUi]::OwnedUvPanel4($EditorHwnd,$id,$name,$value)
    if ([DtdUvEditUi]::UvCurrentFrame($EditorHwnd,$id) -ne $Frame) { throw 'UV edit advanced frame unexpectedly.' }
    $req=Join-Path $d.FullName 'uv-edit.req'
    $out=Join-Path $d.FullName ('uv-edit-'+$j+'.csv')
    if ((Test-Path -LiteralPath $req) -or (Test-Path -LiteralPath $out)) { throw 'Stale owned UV request.' }
    $a=[Diagnostics.Stopwatch]::GetTimestamp()
    $file=[IO.File]::Open($req,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
    try { $file.WriteByte([byte](48+$j)) } finally { $file.Dispose() }
    try {
       $wait=[Diagnostics.Stopwatch]::StartNew()
       while (!(Test-Path -LiteralPath $out -PathType Leaf)) {
          if ($Editor.HasExited -or $wait.ElapsedMilliseconds -gt 4000) { throw 'Owned UV observer did not respond.' }
          Start-Sleep -Milliseconds 25
       }
       $b=[Diagnostics.Stopwatch]::GetTimestamp()
       if ($Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $created -or
           [DtdUvEditUi]::Verify($EditorHwnd,$id) -ne $tid -or
           [DtdUvEditUi]::UvCurrentFrame($EditorHwnd,$id) -ne $Frame) { throw 'Owned UV checkpoint lost identity/frame.' }
       $parts+=@{label=$labels[$j];frame=$Frame;slider=$value;request_qpc=@($a,$b)}
    } finally { Remove-Item -LiteralPath $req -ErrorAction SilentlyContinue }
 }
 return @{pid=$id;process_created_100ns=$created;ui_tid=$tid;qpc_hz=$hz;stages=$parts}
}
