# Function only: does not launch an app, attach to unrelated sessions, or change user state.
function Invoke-OwnedUvMappingOnly {
 [CmdletBinding()]
 param([Diagnostics.Process]$App,[string]$OwnedCase,[string]$Exe,[string]$ExeSha256)
 $ErrorActionPreference='Stop'
 if ($env:DTD_OWNED_UV_MAPPING_ONLY -cne '1') { throw 'Held mapping only requires explicit scope.' }
 if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) {
    throw 'A disposable hosted Windows runner is required.'
 }
 $root=[IO.Path]::GetFullPath($OwnedCase)
 $temp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 if (!$root.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or $root -notmatch '^[A-Za-z]:\\[\x20-\x7e]+$') {
    throw 'Expected isolated owned runner path.'
 }
 function Assert-Path([string]$item) {
    $full=[IO.Path]::GetFullPath($item)
    if (!$full.StartsWith(($root.TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase) -or $full.Length -ge 245) { throw 'Unexpected owned path.' }
    for ($q=Get-Item -LiteralPath $full -Force; $q -and $q.FullName.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase); $q=Get-Item -LiteralPath (Split-Path -LiteralPath $q.FullName) -Force) {
       if ($q.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Reparse point in owned lane.' }
    }
 }
 $model=Join-Path $root 'model/UvColorProbe.pmx'
 $fx=Join-Path $root 'effect/UvColorProbe.fx'
 $renders=Join-Path $root 'renders'
 $actual=[IO.Path]::GetFullPath($App.MainModule.FileName)
 if ($actual -ine [IO.Path]::GetFullPath($Exe) -or $ExeSha256 -cnotmatch '^[0-9a-f]{64}$') { throw 'Owned editor mismatch.' }
 $expected=@{}
 $expected[$model]='5d586c951e75c80fde661719efaf75ac139323cfcf5cc44664f291e41ca619c9'
 $expected[$fx]='cd493888d161240b91bcdf0c5840f5fde5979ebc95c50e6d5a941594b6452852'
 $expected[$actual]=$ExeSha256
 foreach ($p in $expected.Keys) {
   Assert-Path $p
   if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expected[$p]) { throw 'Owned input hash mismatch.' }
 }
 Assert-Path $renders
 if (Get-ChildItem -LiteralPath $renders -Force | Select-Object -First 1) { throw 'Expected an empty owned renders directory.' }
 if (Test-Path -LiteralPath (Join-Path (Split-Path -LiteralPath $model) 'UvColorProbe.fx')) { throw 'Unexpected adjacent automatic candidate.' }
 $h=$App.MainWindowHandle
 $birth=$App.StartTime.ToFileTimeUtc()
 [uint32]$owner=$App.Id
 $ui=[UvColorNative]::new($h,$owner)
 function Snap([string]$label) {
    if ($App.HasExited -or $App.StartTime.ToFileTimeUtc() -ne $birth -or $App.MainWindowHandle -ne $h) { throw 'Owned editor changed.' }
    $p=Join-Path $renders ($label+'.png')
    if (Test-Path -LiteralPath $p) { throw 'Render targets must never be overwritten.' }
    $ui.Export($p)
    $clock=[Diagnostics.Stopwatch]::StartNew()
    while ($clock.ElapsedMilliseconds -lt 10000) {
      if ($App.HasExited) { throw 'Owned editor exited.' }
      if (Test-Path -LiteralPath $p -PathType Leaf) {
        Assert-Path $p
        try {
          $b=[IO.File]::ReadAllBytes($p)
          if ($b.Length -gt 32 -and $b.Length -lt 16777216 -and
              [Text.Encoding]::ASCII.GetString($b,$b.Length-8,4) -ceq 'IEND') {
             $ui.FrameZero()
             return
          }
        } catch [IO.IOException] { }
      }
      Start-Sleep -Milliseconds 80
    }
    throw 'No complete owned PNG.'
 }
 $ui.Model()
 Snap 'unmapped'
 $ui.Map($fx,$false)
 try {
    Snap 'mapped'
 } finally {
    # Only remove after the original exact-path Map returned successfully.
    $ui.Map($fx,$true)
 }
 Snap 'removed'
 $traceFile=Join-Path $renders 'native-mapping.json'
 $nativeAccepted=$false
 if(Test-Path -LiteralPath $traceFile -PathType Leaf){
    Assert-Path $traceFile
    $read=[IO.File]::Open($traceFile,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
    try {
       if($read.Length -lt 20 -or $read.Length -gt 8192){throw 'owned_uv_native_trace_size'}
       $reader=[IO.StreamReader]::new($read)
       try {$native=$reader.ReadToEnd()|ConvertFrom-Json -ErrorAction Stop}
       finally {$reader.Dispose()}
    } finally {$read.Dispose()}
    $thread=[DtdPublicWindow]::EditorThread($h,$owner)
    if($native.schema -ne 1 -or $native.complete -ne $true -or $native.pid -ne $owner -or
       $native.tid -ne $thread -or !$thread -or $native.phases.Count -ne 3 -or
       $App.HasExited -or $App.StartTime.ToFileTimeUtc() -ne $birth){throw 'owned_uv_native_trace_identity'}
    $clean=@()
    for($i=0;$i -lt 3;++$i){
       $n=$native.phases[$i]
       if($n.phase -ne $i -or $n.width -lt 1 -or $n.height -lt 1 -or $n.width -gt 4096 -or $n.height -gt 4096){throw 'owned_uv_native_trace_fields'}
       $row=[ordered]@{phase=$i}
       foreach($k in 'scene','seen_model','gui_effect','mapping','live','subset_override','callbacks','authored_walks','dip_ok','dip_failed','width','height','format'){
         $v=$n.$k
         if(($v -isnot [long] -and $v -isnot [int]) -or $v -lt 0 -or $v -gt [uint32]::MaxValue){throw 'owned_uv_native_trace_field_type'}
         $row[$k]=$v
       }
       $clean+=,$row
    }
    [ordered]@{status='owned_mapping_native_observation';stages=$clean} | ConvertTo-Json -Depth 5 -Compress | Write-Host
    $nativeAccepted=$clean[0].seen_model -eq 1 -and $clean[2].seen_model -eq 1 -and
      $clean[0].mapping -eq 0 -and $clean[2].mapping -eq 0 -and $clean[1].seen_model -eq 1 -and
      $clean[1].mapping -eq 1 -and $clean[1].live -eq 1 -and $clean[1].gui_effect -eq 1 -and
      $clean[1].subset_override -eq 0 -and $clean[1].authored_walks -gt 0 -and
      $clean[1].dip_ok -gt 0 -and $clean[1].dip_failed -eq 0
 } else {Write-Host '{"status":"owned_mapping_native_trace_not_observed"}'}
 & python (Join-Path $PSScriptRoot 'qualify_owned_uv_mapping_only.py') $renders
 if ($LASTEXITCODE -ne 0) { throw 'Held authored mapping visual contrast did not qualify.' }
 if(!$nativeAccepted){throw 'Owned native mapping and draw did not qualify.'}
 foreach ($p in $expected.Keys) {
    if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expected[$p]) { throw 'Owned input changed.' }
 }
 # Three PNGs are temporary local inputs only; no timed morphology, PMM or EMM output.
}
