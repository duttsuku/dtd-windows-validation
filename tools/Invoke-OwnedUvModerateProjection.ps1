# Function only: does not launch an app, attach to unrelated sessions, or change user state.
function Invoke-OwnedUvModerateProjection {
 [CmdletBinding()]
 param([Diagnostics.Process]$App,[string]$OwnedCase,[string]$Exe,[string]$ExeSha256,[string]$ModerateCase,[hashtable]$Witness)
 $ErrorActionPreference='Stop'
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
 if ($env:DTD_OWNED_UV_MODERATE_PROJECTION -cne '1' -or $null -eq $Witness -or $Witness.Count) { throw 'Explicit owned moderate projection required.' }
 $models=[ordered]@{
   early=@{leaf='UvModerateEarly.pmx';sha='457b1bfae6b8b0f4655d920b6a501043c8abdce8163b208fa347404fa43a376e'}
   late=@{leaf='UvModerateLate.pmx';sha='d117635b9c06038c8deff49c4973412711511dbc607268844e1b93c8166acedc'}
 }
 if ($ModerateCase -cnotin @('early','late')) { throw 'Invalid moderate UV model case.' }
 $spec=$models[$ModerateCase]
 $model=Join-Path $root ('model/'+$spec.leaf)
 $fx=Join-Path $root 'effect/UvContrastProbe.fx'
 $renders=Join-Path $root 'renders'
 $actual=[IO.Path]::GetFullPath($App.MainModule.FileName)
 if ($actual -ine [IO.Path]::GetFullPath($Exe) -or $ExeSha256 -cnotmatch '^[0-9a-f]{64}$') { throw 'Owned editor mismatch.' }
 $expected=@{}
 $expected[$model]=$spec.sha
 $expected[$fx]='41459eef43554636d7f04ffabf41e6cac39195c543ad2c19d97f9ebb697f0bbd'
 $expected[$actual]=$ExeSha256
 foreach ($p in $expected.Keys) {
   Assert-Path $p
   if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expected[$p]) { throw 'Owned input hash mismatch.' }
 }
 Assert-Path $renders
 if (Get-ChildItem -LiteralPath $renders -Force | Select-Object -First 1) { throw 'Expected an empty owned renders directory.' }
 $siblings=@(Get-ChildItem -LiteralPath (Split-Path -LiteralPath $model) -Force)
 if ($siblings.Count -ne 1 -or $siblings[0].FullName -cne $model) { throw 'Unexpected adjacent automatic candidate.' }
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
 $Witness.model_ready_qpc=[Diagnostics.Stopwatch]::GetTimestamp()
 Snap 'unmapped'
 $ui.Map($fx,$false)
 try {
    $ui.Morph('UVCase2',0); Snap 'uv1-base'
    $ui.Morph('UVCase2',50); Snap 'uv1-weighted'
    $ui.Morph('UVCase2',0); Snap 'uv1-restored'
    $ui.Morph('UVCase1',0); Snap 'uv2-base'
    $ui.Morph('UVCase1',50); Snap 'uv2-weighted'
    $ui.Morph('UVCase1',0); Snap 'uv2-restored'
 } finally { $ui.Map($fx,$true) }
 Snap 'removed'
 foreach ($p in $expected.Keys) {
    if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expected[$p]) { throw 'Owned input changed.' }
 }
 # Caller records frozen ROIs and runs held qualifier. Do not equate files written with pass.
}
