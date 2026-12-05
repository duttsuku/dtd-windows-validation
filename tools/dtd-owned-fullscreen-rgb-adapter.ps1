# Bind privately to ReadPresentBoundRaster on existing launcher.
# Throws when the source-pinned companion native scene stem is unavailable.
function New-DtdNativeResetRasterCallback {
 [CmdletBinding()]
 param([Parameter(Mandatory)][string]$OwnedCase)
 if (-not $IsWindows -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:DTD_OWNED_ISOLATED_DESKTOP -cne '1' -or
     -not ('DtdOwnedResetInput' -as [type])) {throw 'unavailable-owned-native-raster'}
 $scope=[IO.Path]::GetFullPath($OwnedCase)
 $temp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 if (-not $scope.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase)) {throw 'unowned-native-raster-scope'}
 if (-not ('DtdOwnedResetPaint' -as [type])) {
 Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class DtdOwnedResetPaint {
 [DllImport("user32.dll")] static extern bool InvalidateRect(IntPtr h,IntPtr r,bool erase);
 public static bool Request(IntPtr h){return InvalidateRect(h,IntPtr.Zero,false);}
}
'@
 }
 $cursor=@{index=0}
 return {
    param([Diagnostics.Process]$Editor,[IntPtr]$Window,[int]$Frame,[uint32]$Tid)
    if ($Frame -ne 0 -or $cursor.index -ge 4) {throw 'incorrect-backbuffer-phase'}
    $p=[uint32]$Editor.Id
    $t=[int]$cursor.index
    $phase=[int]($t -ge 2)
    $label=if($phase -eq 0){'before'}else{'after'}
    $n=($t % 2)+1
    if (-not [DtdOwnedResetInput]::Normal($Window,$p,$Tid) -or -not [DtdOwnedResetInput]::Focus($Window,$p,$Tid)) {throw 'unowned-backbuffer-focus'}
    $generation=$Editor.StartTime.ToUniversalTime().ToFileTimeUtc()
    if($n -eq 1) {
        $arm=[IO.File]::Open((Join-Path $scope ($label+'.arm')),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $arm.Dispose()
    }
    $ended=$false
    $stop=[Diagnostics.Stopwatch]::StartNew()
    $stem=Join-Path $scope ('backbuffer-'+$label+$n)
    do {
        $Editor.Refresh()
        if ($Editor.HasExited -or $Editor.StartTime.ToUniversalTime().ToFileTimeUtc() -ne $generation -or
            -not [DtdOwnedResetInput]::Normal($Window,$p,$Tid) -or -not [DtdOwnedResetInput]::Focus($Window,$p,$Tid)) {
            throw 'native-frame-window-lost'
        }
        if(Test-Path -LiteralPath ($stem+'.meta.private') -PathType Leaf) {$ended=$true;break}
        if(-not [DtdOwnedResetPaint]::Request($Window)) {throw 'owned-native-paint-rejected'}
        Start-Sleep -Milliseconds 230
    } while($stop.ElapsedMilliseconds -lt 1800)
    if(-not $ended) {throw 'native-backbuffer-not-qualified'}
    $fields=([IO.File]::ReadAllText($stem+'.meta.private')).Trim().Split(' ')
    if ($fields.Count -ne 15 -or @($fields | Where-Object {$_ -cnotmatch '^[0-9]+$'}).Count -ne 0) {throw 'native-raster-meta'}
    $a=@($fields | ForEach-Object {[Int64]$_})
    if($a[0] -ne $phase -or $a[1] -ne $n -or $a[2] -ne $p -or $a[3] -ne $Tid -or $a[4] -ge $a[5] -or
       $a[8] -le 0 -or $a[9] -le 0 -or $a[8] -gt 4096 -or $a[9] -gt 4096 -or
       $a[6]+$a[8] -gt $a[10] -or $a[7]+$a[9] -gt $a[11] -or $a[12] -ne $a[8]*$a[9]*3 -or $a[13] -lt 0 -or $a[13] -gt 16 -or $a[14] -lt 0 -or $a[14] -gt 4294967295) {throw 'native-raster-sample-scope'}
    $file=Get-Item -LiteralPath ($stem+'.rgb.private')
    if ($file -isnot [IO.FileInfo] -or $file.LinkType -or $file.Length -ne $a[12]) {throw 'native-raster-incomplete'}
    $fieldsNative=([IO.File]::ReadAllText($stem+'.scene.private')).Trim().Split(' ')
    if($fieldsNative.Count -ne 6 -or $fieldsNative[0] -cne [string]$a[5] -or
       @($fieldsNative[1..5] | Where-Object { $_ -cnotmatch '^[0-9a-f]{64}$' }).Count -ne 0) {
        throw 'native-scene-hash-not-verified'
    }
    $contextAfter=$fieldsNative[1]
    ++$cursor.index
    return [pscustomobject]@{ ProcessCreated=$generation;Tid=$Tid;Frame=$Frame;Paused=$true;Qpc=$a[5];
       Viewport=@($a[6],$a[7],$a[8],$a[9]);SceneStateSha256=$contextAfter;Bytes=[IO.File]::ReadAllBytes($file.FullName) }
 }.GetNewClosure()
}
