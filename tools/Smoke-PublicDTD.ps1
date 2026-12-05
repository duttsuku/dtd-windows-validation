param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows') {
 throw 'Run this smoke only on a disposable GitHub Windows runner.'
}
$root=(Resolve-Path -LiteralPath $Workspace).Path
$exe=Join-Path $root 'source/out/ci/build/Release/MikuDanceStudio.exe'
$model=Join-Path $root 'public-owned-smoke.pmx'
python (Join-Path $PSScriptRoot 'make_owned_probe_pmx.py') $model
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class DtdPublicWindow {
 [StructLayout(LayoutKind.Sequential)] public struct R { public int Left,Top,Right,Bottom; }
 [StructLayout(LayoutKind.Sequential)] public struct P { public int X,Y; }
 [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out R r);
 [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref P p);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
}
'@
$app=$null
try {
 $app=Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -ArgumentList ('"{0}"' -f $model) -PassThru
 $limit=[Diagnostics.Stopwatch]::StartNew()
 do {
  Start-Sleep -Milliseconds 400
  $app.Refresh()
  if ($app.HasExited) { throw 'Editor exited at startup.' }
  $hwnd=$app.MainWindowHandle
 } while ((!$hwnd -or ![DtdPublicWindow]::IsWindowVisible($hwnd)) -and $limit.Elapsed.TotalSeconds -lt 40)
 if (!$hwnd -or ![DtdPublicWindow]::IsWindowVisible($hwnd)) { throw 'No visible editor window.' }
 $null=[DtdPublicWindow]::ShowWindow($hwnd,9)
 $null=[DtdPublicWindow]::SetForegroundWindow($hwnd)
 $hits=0
 for ($attempt=0; $attempt -lt 6 -and $hits -lt 120; ++$attempt) {
  Start-Sleep -Seconds 2
  $dim=[DtdPublicWindow+R]::new()
  $pt=[DtdPublicWindow+P]::new()
  if (![DtdPublicWindow]::GetClientRect($hwnd,[ref]$dim) -or ![DtdPublicWindow]::ClientToScreen($hwnd,[ref]$pt)) {
   throw 'Cannot locate editor viewport.'
  }
  $w=$dim.Right-$dim.Left
  $h=$dim.Bottom-$dim.Top
  if ($w -lt 640 -or $h -lt 420) { throw 'Unexpected editor client size.' }
  $x=$pt.X+[int]($w*.30); $y=$pt.Y+[int]($h*.24)
  $size=[Drawing.Size]::new([int]($w*.42),[int]($h*.46))
  $image=[Drawing.Bitmap]::new($size.Width,$size.Height)
  $canvas=[Drawing.Graphics]::FromImage($image)
  try {
   $canvas.CopyFromScreen($x,$y,0,0,$size)
   $hits=0
   for ($i=0; $i -lt $size.Width; $i+=3) {
    for ($j=0; $j -lt $size.Height; $j+=3) {
     $p=$image.GetPixel($i,$j)
     if ($p.G -gt 105 -and ($p.G-$p.R) -gt 80 -and ($p.G-$p.B) -gt 48) { $hits++ }
    }
   }
  } finally { $canvas.Dispose(); $image.Dispose() }
 }
 if ($hits -lt 120) { throw 'Owned colored PMX was not verified on screen.' }
 Write-Host "PASS: visible DTD and owned model pixels (sampled pixels=$hits)"
} finally {
 if ($app -and !$app.HasExited) {
  $null=$app.CloseMainWindow()
  if (!$app.WaitForExit(2000)) { Stop-Process -Id $app.Id -Force }
 }
}
