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
using System.Text;
using System.Runtime.InteropServices;
public static class DtdPublicWindow {
 [StructLayout(LayoutKind.Sequential)] public struct R { public int Left,Top,Right,Bottom; }
 [StructLayout(LayoutKind.Sequential)] public struct P { public int X,Y; }
 [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out R r);
 [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref P p);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 private delegate bool EnumProc(IntPtr h, IntPtr unused);
 [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc callback, IntPtr extra);
 [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h, StringBuilder text, int size);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, StringBuilder text, int size);
 [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, EnumProc callback, IntPtr extra);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern IntPtr SendMessageTimeout(IntPtr h, uint message, UIntPtr capacity, [Out] StringBuilder text, uint flags, uint milliseconds, out UIntPtr result);
 [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr h, uint command);
 [DllImport("user32.dll")] private static extern IntPtr GetDlgItem(IntPtr h, int id);
 [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr h, uint message, IntPtr wparam, IntPtr lparam);
 private static string ClassName(IntPtr h) {
   var text = new StringBuilder(128);
   GetClassName(h, text, text.Capacity);
   return text.ToString();
 }
 public static IntPtr FindEditor(uint pid) {
   IntPtr editor = IntPtr.Zero;
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid || ClassName(h) != "Polygon Movie Maker") return true;
     editor = h;
     return false;
   }, IntPtr.Zero);
   return editor;
 }
 private static bool HasFixtureText(IntPtr dialog) {
   bool matches = false;
   EnumChildWindows(dialog, (h, unused) => {
     if (!String.Equals(ClassName(h), "Static", StringComparison.OrdinalIgnoreCase)) return true;
     var text = new StringBuilder(128);
     UIntPtr length;
     IntPtr sent = SendMessageTimeout(h, 0x000D, new UIntPtr((uint)text.Capacity), text, 0x0022, 150, out length);
     matches = sent != IntPtr.Zero && text.ToString() == "DTD-owned smoke fixture";
     return !matches;
   }, IntPtr.Zero);
   return matches;
 }
 private static bool HasFixtureTitle(IntPtr dialog) {
   var title = new StringBuilder(128);
   GetWindowText(dialog, title, title.Capacity);
   return title.ToString() == "Model Infomation" ||
          title.ToString() == "\u30E2\u30C7\u30EB\u60C5\u5831";
 }
 public static bool ConfirmFixtureDialog(uint pid) {
   IntPtr editor = FindEditor(pid);
   if (editor == IntPtr.Zero) return false;
   bool accepted = false;
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid || ClassName(h) != "#32770" || !IsWindowVisible(h) ||
         GetWindow(h, 4) != editor) return true;
     if (!HasFixtureTitle(h) || !HasFixtureText(h)) return true;
     IntPtr ok = GetDlgItem(h, 1);
     if (ok == IntPtr.Zero || GetDlgItem(h, 2) == IntPtr.Zero) return true;
     accepted = PostMessage(h, 0x0111, new IntPtr(1), ok);
     return false;
   }, IntPtr.Zero);
   return accepted;
 }
 public static string DescribeEditorWindows(uint pid) {
   int editor = 0, visibleEditor = 0, dialogs = 0, other = 0;
   int visibleDialogs = 0, ownedDialogs = 0, fixtureTitles = 0, fixtureTexts = 0, okCancel = 0;
   IntPtr main = FindEditor(pid);
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid) return true;
     string cls = ClassName(h);
     if (cls == "Polygon Movie Maker") {
       ++editor;
       if (IsWindowVisible(h)) ++visibleEditor;
     } else if (cls == "#32770") {
       ++dialogs;
       if (IsWindowVisible(h)) ++visibleDialogs;
       if (main != IntPtr.Zero && GetWindow(h, 4) == main) ++ownedDialogs;
       if (HasFixtureTitle(h)) ++fixtureTitles;
       if (HasFixtureText(h)) ++fixtureTexts;
       if (GetDlgItem(h, 1) != IntPtr.Zero && GetDlgItem(h, 2) != IntPtr.Zero) ++okCancel;
     } else ++other;
     return true;
   }, IntPtr.Zero);
   return String.Format("editor={0}; visibleEditor={1}; dialogs={2}; other={3}; visibleDialogs={4}; ownedDialogs={5}; fixtureTitle={6}; fixtureText={7}; okCancel={8}", editor, visibleEditor, dialogs, other, visibleDialogs, ownedDialogs, fixtureTitles, fixtureTexts, okCancel);
 }
}
'@
$app=$null
try {
 $app=Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -ArgumentList ('"{0}"' -f $model) -PassThru
 $limit=[Diagnostics.Stopwatch]::StartNew()
 $confirmed=$false
 do {
  Start-Sleep -Milliseconds 400
  $app.Refresh()
  if ($app.HasExited) { throw "Editor exited at startup (exit $($app.ExitCode))." }
  if (!$confirmed -and [DtdPublicWindow]::ConfirmFixtureDialog([uint32]$app.Id)) {
   $confirmed=$true
   Write-Host 'Accepted the expected owned-model information dialog.'
  }
  $hwnd=[DtdPublicWindow]::FindEditor([uint32]$app.Id)
 } while ((!$hwnd -or ![DtdPublicWindow]::IsWindowVisible($hwnd)) -and $limit.Elapsed.TotalSeconds -lt 40)
 if (!$hwnd -or ![DtdPublicWindow]::IsWindowVisible($hwnd)) {
  $windowState=[DtdPublicWindow]::DescribeEditorWindows([uint32]$app.Id)
  throw "No visible editor window ($windowState; acceptedFixtureDialog=$confirmed)."
 }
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
