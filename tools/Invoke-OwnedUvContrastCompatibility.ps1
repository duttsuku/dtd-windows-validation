# Function only: does not launch an app, attach to unrelated sessions, or change user state.
function Invoke-OwnedUvContrastCompatibility {
 [CmdletBinding()]
 param([Diagnostics.Process]$App,[string]$OwnedCase,[string]$Exe,[string]$ExeSha256)
 $ErrorActionPreference='Stop'
 if ($env:DTD_OWNED_UV_CONTRAST_SCOPE -cne '1') { throw 'Explicit held alternate UV scope is required.' }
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
 $model=Join-Path $root 'model/UvContrastProbe.pmx'
 $fx=Join-Path $root 'effect/UvContrastProbe.fx'
 $renders=Join-Path $root 'renders'
 $actual=[IO.Path]::GetFullPath($App.MainModule.FileName)
 if ($actual -ine [IO.Path]::GetFullPath($Exe) -or $ExeSha256 -cnotmatch '^[0-9a-f]{64}$') { throw 'Owned editor mismatch.' }
 $expected=@{}
 $expected[$model]='5d586c951e75c80fde661719efaf75ac139323cfcf5cc44664f291e41ca619c9'
 $expected[$fx]='41459eef43554636d7f04ffabf41e6cac39195c543ad2c19d97f9ebb697f0bbd'
 $expected[$actual]=$ExeSha256
 foreach ($p in $expected.Keys) {
   Assert-Path $p
   if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expected[$p]) { throw 'Owned input hash mismatch.' }
 }
 Assert-Path $renders
 if (Get-ChildItem -LiteralPath $renders -Force | Select-Object -First 1) { throw 'Expected an empty owned renders directory.' }
 if (Test-Path -LiteralPath (Join-Path (Split-Path -LiteralPath $model) 'UvContrastProbe.fx')) { throw 'Unexpected adjacent automatic candidate.' }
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
    # UVCase2 is UV1 X of the left panel, UVCase1 is UV2 Y of the right.
    $ui.Morph('UVCase2',0); Snap 'uv1-base'
    $ui.Morph('UVCase2',50); Snap 'uv1-weighted'
    $ui.Morph('UVCase2',0); Snap 'uv1-restored'
    $ui.Morph('UVCase1',0); Snap 'uv2-base'
    $ui.Morph('UVCase1',50); Snap 'uv2-weighted'
    $ui.Morph('UVCase1',0); Snap 'uv2-restored'
 } finally {
    # Only reached after existing Map proved ownership/path/normal dialog completion.
    $ui.Map($fx,$true)
 }
 Snap 'removed'
 foreach ($p in $expected.Keys) {
    if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() -cne $expected[$p]) { throw 'Owned input changed.' }
 }
 # Only the held outer runner runs the independent variant qualifier, from local files.
}
