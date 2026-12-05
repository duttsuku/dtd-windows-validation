param(
 [Parameter(Mandatory)][string]$Workspace,
 [string]$CpuGrid,
 [string]$CpuMotion,
 [switch]$DirectStartup,
 [switch]$VisualOnly,
 [switch]$EmptyTrace,
 [string]$PoseDirectory,
 [switch]$ResidualScout,
 [switch]$EnableHeldTextureReload,
 [switch]$PoseCycles,
 [switch]$OneWorkerControl,
 [switch]$PmxLocalComparison,
 [switch]$PmxQuickAba,
 [switch]$PmxCpuOnly,
 [switch]$VerifyPmxMarker,
 [hashtable]$PmxIdentity,
 [hashtable]$PmxEvidenceBus,
 [int]$PmxCaseIndex,
 [ValidateSet('default','serial','omp1',IgnoreCase=$false)][string]$PmxLocalMode='default'
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
 throw 'Run this smoke only on a disposable GitHub Windows runner.'
}
. (Join-Path $PSScriptRoot 'EtwTraceLoss.ps1')
$root=(Resolve-Path -LiteralPath $Workspace).Path
$exe=Join-Path $root 'source/out/ci/build/Release/MikuDanceStudio.exe'

if ($ResidualScout -and (!$PoseDirectory -or $PoseCycles -or $OneWorkerControl -or $VerifyPmxMarker)) { throw 'Residual capture needs fresh isolated sampling and unchanged worker mode.' }
$poseWindow=$null
$posePath=$null
$poseMeta=$null
if ($PoseDirectory) {
 if ((!($ResidualScout -and $CpuGrid) -and (([bool]$EmptyTrace) -eq ([bool]$VisualOnly))) -or ($CpuGrid -and !$ResidualScout) -or $PmxLocalComparison -or $DirectStartup) {
  throw 'Pose capture requires exactly one independent empty or one-owned-model case.'
 }
 $poseDir=Get-Item -LiteralPath $PoseDirectory
 $runner=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd([IO.Path]::DirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar
 if ($poseDir -isnot [IO.DirectoryInfo] -or $poseDir.LinkType -or
     !$poseDir.FullName.StartsWith($runner,[StringComparison]::OrdinalIgnoreCase) -or
     @(Get-ChildItem -LiteralPath $poseDir.FullName -Force).Count -ne 0) {
  throw 'Expected an empty owned pose-capture directory under the disposable runner.'
 }
 $posePath=Join-Path $poseDir.FullName $(if ($ResidualScout) { 'pipeline.csv' } else { 'pose.csv' })
 $poseMeta=Join-Path $poseDir.FullName 'window.json'
 if ($posePath.Length -ge 240) { throw 'Pose capture path is too long.' }
 $PmxCpuOnly=$true
}
# Absent held env and explicit switch: all extra runtime actions are inert.
$reloadReceipt=$env:DTD_OWNED_TEXTURE_RELOAD_RECEIPT
if ($reloadReceipt -or $EnableHeldTextureReload) {
 if (!$reloadReceipt -or !$EnableHeldTextureReload -or $env:DTD_OWNED_TEXTURE_LOOKUP_MODE -cne 'H' -or
     $env:DTD_OWNED_TEXTURE_PROVENANCE -cne '1' -or !$PoseDirectory -or !$CpuGrid -or !$ResidualScout -or
     !$PmxCpuOnly -or $OneWorkerControl -or $PmxLocalComparison -or $PmxQuickAba -or $VerifyPmxMarker -or
     $DirectStartup -or $VisualOnly -or $EmptyTrace -or
     $reloadReceipt -cne (Join-Path $poseDir.FullName 'reload.json') -or
     $env:DTD_OWNED_TEXTURE_LOOKUP_OUT -cne (Join-Path $poseDir.FullName 'lookup.json') -or
     (Test-Path -LiteralPath $reloadReceipt)) { throw 'Held reload case scope was not explicitly authorized.' }
 $heldFixture=(Get-Item -LiteralPath (Join-Path $root 'public-cpu-fixture'))
 if ($heldFixture -isnot [IO.DirectoryInfo] -or $heldFixture.LinkType -or
     $heldFixture.FullName -cne $env:DTD_OWNED_TEXTURE_PROVENANCE_ROOT -or
     (Get-Item -LiteralPath $CpuGrid).FullName -cne (Join-Path $heldFixture.FullName 'grid-24576.pmx')) {
    throw 'Held reload case does not own the pinned late fixture.'
 }
}
if ([bool]$CpuGrid -ne [bool]$CpuMotion) { throw 'Specify both CPU fixtures or neither.' }
if ($OneWorkerControl -and !$CpuGrid) { throw 'The one-worker control requires the generated CPU model.' }
if ($PmxQuickAba -and !$PmxLocalComparison) { throw 'Quick A/B/A is a local PMX suite option.' }
if ($PmxLocalComparison -and ($CpuGrid -or $VisualOnly -or $EmptyTrace)) { throw 'Select the comparison suite or a single case, not both.' }
if ($PmxLocalMode -cne 'default' -and (!$CpuGrid -or $OneWorkerControl -or !$VerifyPmxMarker)) { throw 'Local PMX modes require the CPU model and must not set the process-wide control.' }

# The visual and CPU cases are independent child launches. Preserve both
# outcomes, but never let the small-model case suppress the CPU attempt.
if (!$CpuGrid -and !$VisualOnly -and !$EmptyTrace) {
 $failed=[Collections.Generic.List[string]]::new()
 try {
  Write-Host 'Independent Windows case: empty stopped editor control.'
  & $PSCommandPath -Workspace $root -EmptyTrace -PmxCpuOnly:$PmxCpuOnly
 } catch {
  $failed.Add('empty-control')
  Write-Error -ErrorRecord $_ -ErrorAction Continue
 }
 $cpu=Join-Path $root 'public-cpu-fixture'
 python (Join-Path $PSScriptRoot 'make_public_cpu_fixture.py') $cpu
 Write-Host "CPU fixture comparison: runner logical processors=$([Environment]::ProcessorCount)."
 # Match the exact same model; only the child OpenMP availability differs.
 $n=0
 $caseBus=@{}
 $cases=@(
  @{ Name='grid-16384.pmx'; Single=$false },
  @{ Name='grid-24576.pmx'; Single=$false },
  @{ Name='grid-24576.pmx'; Single=$true },
  @{ Name='grid-24576.pmx'; Single=$false },
  @{ Name='grid-16384.pmx'; Single=$false }
 )
 if ($PmxLocalComparison) {
  $cases=@(
   @{ Name='grid-24576.pmx'; Single=$false; Mode='default' },
   @{ Name='grid-24576.pmx'; Single=$false; Mode='serial' },
   @{ Name='grid-24576.pmx'; Single=$false; Mode='omp1' },
   @{ Name='grid-24576.pmx'; Single=$true; Mode='default' },
   @{ Name='grid-24576.pmx'; Single=$false; Mode='default' }
  )
  if ($PmxQuickAba) {
   $cases=@(
    @{ Name='grid-24576.pmx'; Single=$false; Mode='default' },
    @{ Name='grid-24576.pmx'; Single=$false; Mode='serial' },
    @{ Name='grid-24576.pmx'; Single=$false; Mode='default' }
   )
  }
  $identities=@{exe=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash}
  foreach ($fixtureName in 'grid-24576.pmx','shared-loop.vmd') {
   $identities[$fixtureName]=(Get-FileHash -LiteralPath (Join-Path $cpu $fixtureName) -Algorithm SHA256).Hash
  }
 }
 foreach ($case in $cases) {
  $n++
  try {
   $name=$case.Name
   $single=$case.Single
   $mode='default'
   if ($PmxLocalComparison) {
    $mode=$case.Mode
    foreach ($fixtureName in 'grid-24576.pmx','shared-loop.vmd') {
     if ((Get-FileHash -LiteralPath (Join-Path $cpu $fixtureName) -Algorithm SHA256).Hash -cne $identities[$fixtureName]) { throw 'Comparison fixture changed between launches.' }
    }
    Write-Host "PMX local comparison: case=$n; model=$name; process_one_worker=$single; requested_mode=$mode."
   } else {
    Write-Host "Same-model worker comparison: case=$n; model=$name; one_worker=$single."
   }
   & $PSCommandPath -Workspace $root -CpuGrid (Join-Path $cpu $name) -CpuMotion (Join-Path $cpu 'shared-loop.vmd') -DirectStartup:$DirectStartup -OneWorkerControl:$single -PmxLocalMode $mode -VerifyPmxMarker:$PmxLocalComparison -PmxIdentity $identities -PmxCpuOnly:$PmxCpuOnly -PmxEvidenceBus $caseBus -PmxCaseIndex $n
  } catch {
   $caseBus.Remove($n)
   $failed.Add("cpu-$n")
   Write-Error -ErrorRecord $_ -ErrorAction Continue
  }
 }
 try {
  Write-Host 'Independent Windows case: small-model visual smoke.'
  & $PSCommandPath -Workspace $root -VisualOnly -DirectStartup:$DirectStartup
 } catch {
  $failed.Add('visual')
  Write-Error -ErrorRecord $_ -ErrorAction Continue
 }
 if ($PmxLocalComparison -and !$failed.Count) {
  $gathered=foreach ($caseNumber in 1..$cases.Count) {
   if (!$caseBus.ContainsKey($caseNumber)) { throw 'Completed case has no validated evidence record.' }
   $caseBus[$caseNumber]
  }
  $suiteDir=Join-Path $root ('pmx-suite-'+[guid]::NewGuid().ToString('N'))
  $null=New-Item -ItemType Directory -Path $suiteDir
  $manifest=Join-Path $suiteDir 'manifest.json'
  try {
   ConvertTo-Json -InputObject @($gathered) -Depth 4 -Compress | Set-Content -LiteralPath $manifest -Encoding utf8
   $suiteFlag=if ($PmxQuickAba) { '--aba' } else { '--suite' }
   $classification=python (Join-Path $PSScriptRoot 'verify_pmx_marker.py') $suiteFlag $manifest
   if ($LASTEXITCODE -ne 0) { throw 'PMX suite evidence could not be validated.' }
   Write-Host "PMX observation classification: $classification"
   Write-Host ("PMX comparison identity: "+($identities | ConvertTo-Json -Compress))
  } finally {
   Remove-Item -LiteralPath $suiteDir -Force -Recurse -ErrorAction SilentlyContinue
  }
 }
 if ($failed.Count) { throw ("Windows validation cases failed: "+($failed -join ', ')) }
 return
}
if (($CpuGrid -and $VisualOnly) -or ($EmptyTrace -and ($CpuGrid -or $VisualOnly -or $DirectStartup))) { throw 'Select one independent editor case.' }
$fixtureComment='DTD-owned smoke fixture'
$model=Join-Path $root 'public-owned-smoke.pmx'
if ($CpuGrid) {
 $fixtureComment='DTD-owned CPU fixture'
 $model=(Get-Item -LiteralPath $CpuGrid).FullName
 $expected=@('grid-16256.pmx','grid-16384.pmx','grid-24576.pmx' | ForEach-Object { [IO.Path]::GetFullPath((Join-Path $root "public-cpu-fixture/$_")) })
 if ($model -cnotin $expected) { throw 'Expected one of the two generated CPU scenes.' }
 if ($VerifyPmxMarker) {
  $expectedGrid=[IO.Path]::GetFullPath((Join-Path $root 'public-cpu-fixture/grid-24576.pmx'))
  $expectedMotion=[IO.Path]::GetFullPath((Join-Path $root 'public-cpu-fixture/shared-loop.vmd'))
  $CpuMotion=(Get-Item -LiteralPath $CpuMotion).FullName
  if ($null -eq $PmxEvidenceBus -or $PmxCaseIndex -notin 1..5 -or $PmxEvidenceBus.ContainsKey($PmxCaseIndex)) { throw 'Invalid private result destination.' }
  if ($model -cne $expectedGrid -or $CpuMotion -cne $expectedMotion -or $PmxIdentity.Count -ne 3 -or
      $model.Length -ge 240 -or $model -match '(?i)UserFile') {
   throw 'Expected the pinned 24,576-vertex PMX, owned motion and three recorded digests.'
  }
  $files=@{exe=$exe;'grid-24576.pmx'=$model;'shared-loop.vmd'=$CpuMotion}
  foreach ($file in $files.GetEnumerator()) {
   if ((Get-FileHash -LiteralPath $file.Value -Algorithm SHA256).Hash -cne $PmxIdentity[$file.Key]) {
    throw 'A pinned diagnostic file changed before launch.'
   }
  }
 }
 if ($OneWorkerControl -and [IO.Path]::GetFileName($model) -cnotin 'grid-16384.pmx','grid-24576.pmx') {
  throw 'The one-worker control must match a known baseline model.'
 }
} elseif (!$EmptyTrace) {
 python (Join-Path $PSScriptRoot 'make_owned_probe_pmx.py') $model
}
Add-Type -AssemblyName System.Drawing
if (!('DtdPublicWindow' -as [type])) {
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
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int n);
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
 [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] private static extern int GetDlgCtrlID(IntPtr h);
 [DllImport("user32.dll")] private static extern IntPtr GetParent(IntPtr h);
 [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW", CharSet=CharSet.Unicode)] private static extern IntPtr SetControlText(IntPtr h, uint msg, IntPtr w, string value, uint flags, uint ms, out IntPtr result);

 [DllImport("user32.dll")] private static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32.dll")] private static extern uint GetMenuState(IntPtr menu, uint id, uint flags);
 public static uint EditorThread(IntPtr editor, uint pid) {
   uint owner;
   uint tid=GetWindowThreadProcessId(editor,out owner);
   return (owner == pid && editor != IntPtr.Zero && IsWindowVisible(editor) && IsWindowEnabled(editor)) ? tid : 0;
 }
[DllImport("user32.dll", EntryPoint="GetMenuStringW", CharSet=CharSet.Unicode)]
private static extern int GetMenuString(IntPtr menu, uint id, StringBuilder fill, int capacity, uint flags);
[DllImport("user32.dll")] private static extern IntPtr GetSubMenu(IntPtr menu,int pos);
[DllImport("user32.dll")] private static extern uint GetMenuItemID(IntPtr menu,int pos);
public static string TextureSelfShadowState(IntPtr editor,uint pid) {
  if (PoseMenuState(editor,pid)!="ready") return "not-normal-or-mme-off";
  IntPtr menu=GetMenu(editor);
  if (menu==IntPtr.Zero) return "missing";
  const uint byPosition=0x400u;
  IntPtr preview=GetSubMenu(menu,2);
  if (preview==IntPtr.Zero || GetMenuItemID(preview,24)!=279 ||
      GetMenuItemID(preview,22)!=298 || GetMenuItemID(preview,26)!=287 ||
      GetMenuItemID(preview,34)!=299) return "menu-contract";
  var group=new StringBuilder(64);
  if(GetMenuString(menu,2,group,group.Capacity,byPosition)<=0) return "group-empty";
  var label=new StringBuilder(64);
  int len=GetMenuString(preview,24,label,label.Capacity,byPosition);
  string actual=label.ToString(), g=group.ToString();
  const string publicJp="\u30BB\u30EB\u30D5\u30B7\u30E3\u30C9\u30A6\u3092\u8868\u793A";
  const string stockJp="\u30BB\u30EB\u30D5\u30B7\u30E3\u30C9\u30A6\u8868\u793A(&P)";
  if (len<=0 || !((g=="Preview" && actual=="Self shadow") ||
                 (g=="\u8868\u793A" && actual==publicJp) ||
                 actual=="self-shadow(&P)" || actual==stockJp)) return "label-contract";
  uint flags=GetMenuState(preview,24,byPosition);
  if (flags==UInt32.MaxValue) return "missing";
  if ((flags&8u)==0) return "off";
  return (flags&3u)==0?"on-enabled":"on-disabled";
}
public static bool PostOwnedTextureRestore(IntPtr editor,uint pid,uint wantedTid) {
  if (wantedTid==0 || EditorThread(editor,pid)!=wantedTid || FindEditor(pid)!=editor ||
      TextureSelfShadowState(editor,pid)!="off") return false;
  const uint byPosition=0x400u;
  IntPtr menu=GetMenu(editor);
  if (menu==IntPtr.Zero) return false;
  IntPtr help=GetSubMenu(menu,7);
  if (help==IntPtr.Zero || GetMenuItemID(help,0)!=260 || GetMenuItemID(help,4)!=278 ||
      GetMenuItemID(help,6)!=201) return false;
  var group=new StringBuilder(64);
  var label=new StringBuilder(64);
  if (GetMenuString(menu,7,group,group.Capacity,byPosition)<=0 ||
      GetMenuString(help,4,label,label.Capacity,byPosition)<=0) return false;
  string g=group.ToString(), l=label.ToString();
  if (!((g=="Help" && l=="Restore textures") ||
        (g=="\u30D8\u30EB\u30D7" && l=="\u30C6\u30AF\u30B9\u30C1\u30E3\u3092\u8AAD\u307F\u76F4\u3059")))
    return false;
  uint flags=GetMenuState(help,4,byPosition);
  if (flags==UInt32.MaxValue || (flags&3u)!=0 || EditorThread(editor,pid)!=wantedTid ||
      GetMenu(editor)!=menu || GetSubMenu(menu,7)!=help || TextureSelfShadowState(editor,pid)!="off") return false;
  return PostMessage(editor,0x0111,new IntPtr(278),IntPtr.Zero);
}
public static bool PostTextureSelfShadowOff(IntPtr editor,uint pid) {
  return TextureSelfShadowState(editor,pid)=="on-enabled" &&
         PostMessage(editor,0x0111,new IntPtr(279),IntPtr.Zero);
}

 public static string PoseMenuState(IntPtr editor, uint pid) {
   if (EditorThread(editor,pid) == 0 || FindEditor(pid)!=editor) return "identity-or-window-not-ready";
   IntPtr menu=GetMenu(editor);
   if (menu==IntPtr.Zero) return "menu-not-ready";
   uint mode=GetMenuState(menu,299,0);
   if (mode==UInt32.MaxValue) return "normal-command-missing";
   if ((mode&8)!=0) return "normal-command-checked";
   uint mme=GetMenuState(menu,40006,0);
   if (mme==UInt32.MaxValue) mme=GetMenuState(menu,40020,0);
   if (mme==UInt32.MaxValue) return "mme-command-missing";
   return (mme&8)==0 ? "ready" : "mme-checked";
 }
 public static bool EmptyModeValid(IntPtr editor, uint pid, bool setMmeOff) {
   if (EditorThread(editor,pid) == 0) return false;
   IntPtr menu=GetMenu(editor);
   if (menu == IntPtr.Zero) return false;
   uint mode=GetMenuState(menu,299,0);
   uint mme=GetMenuState(menu,40006,0);
   if (mme == UInt32.MaxValue) mme=GetMenuState(menu,40020,0);
   if (mode == UInt32.MaxValue || mme == UInt32.MaxValue || (mode & 8)!=0) return false;
   if ((mme & 8)==0) return true;
   return setMmeOff && PostMessage(editor,0x0111,new IntPtr(40006),IntPtr.Zero);
 }

 public static bool PostPoseClose(IntPtr editor,uint pid) {
   return EditorThread(editor,pid)!=0 && FindEditor(pid)==editor &&
          PostMessage(editor,0x0010,IntPtr.Zero,IntPtr.Zero);
 }
 public static bool ConfirmOwnedPoseQuit(IntPtr editor,uint pid) {
   if (FindEditor(pid)!=editor) return false;
   IntPtr matched=IntPtr.Zero, button=IntPtr.Zero; int matches=0;
   EnumWindows((h, unused) => {
     uint owner;
     GetWindowThreadProcessId(h,out owner);
     if (owner!=pid || GetWindow(h,4)!=editor || !IsWindowVisible(h) || ClassName(h)!="#32770") return true;
     var title=new StringBuilder(32);
     GetWindowText(h,title,title.Capacity);
     string name=title.ToString();
     if (name=="quit") {
       if (!HasStaticText(h,"There is a change point not preserved.\n\nDo you realy quit?")) return true;
     } else if (name=="\u7D42\u4E86") {
       if (!HasStaticText(h,"\u4FDD\u5B58\u3057\u3066\u3044\u306A\u3044\u5909\u66F4\u70B9\u304C\u3042\u308A\u307E\u3059\n\n\u7D42\u4E86\u3057\u3066\u3088\u308D\u3057\u3044\u3067\u3059\u304B\uFF1F")) return true;
     } else return true;
     var ok=GetDlgItem(h,1);
     if (ok==IntPtr.Zero || GetDlgItem(h,2)==IntPtr.Zero || !IsWindowEnabled(ok)) return true;
     ++matches; matched=h; button=ok; return true;
   },IntPtr.Zero);
   return matches==1 && PostMessage(matched,0x0111,new IntPtr(1),button);
 }
 public static bool OpenModelPicker(IntPtr editor, uint pid) {
   IntPtr button = GetDlgItem(editor, 435);
   uint owner = 0;
   if (button != IntPtr.Zero) GetWindowThreadProcessId(button, out owner);
   return owner == pid && IsWindowEnabled(button) && IsWindowEnabled(editor) &&
          FindEditor(pid) == editor && PostMessage(editor, 0x0111, new IntPtr(435), button);
 }
 public static IntPtr FindModelPicker(IntPtr editor, uint pid) {
   IntPtr result = IntPtr.Zero;
   EnumWindows((h, unused) => {
     uint owner;
     GetWindowThreadProcessId(h, out owner);
     if (owner != pid || !IsWindowVisible(h) || ClassName(h) != "#32770" || GetWindow(h, 4) != editor) return true;
     var title = new StringBuilder(96);
     GetWindowText(h, title, title.Capacity);
     if (title.ToString() != "load model" && title.ToString() != "\u30D5\u30A1\u30A4\u30EB\u3092\u958B\u304F") return true;
     result = h;
     return false;
   }, IntPtr.Zero);
   return result;
 }
 public static void SubmitModelPicker(IntPtr editor, uint pid, IntPtr picker, string path) {
   if (picker == IntPtr.Zero || FindModelPicker(editor, pid) != picker)
      throw new InvalidOperationException("The owned model picker changed before input.");
   IntPtr named = IntPtr.Zero, edit = IntPtr.Zero;
   int namedCount = 0, editCount = 0;
   EnumChildWindows(picker, (h, unused) => {
     uint owner;
     GetWindowThreadProcessId(h, out owner);
     if (owner != pid || !IsWindowVisible(h) || !IsWindowEnabled(h) ||
         !String.Equals(ClassName(h), "Edit", StringComparison.OrdinalIgnoreCase)) return true;
     edit = h;
     ++editCount;
     bool match = GetDlgCtrlID(h) == 0x480;
     for (IntPtr parent = GetParent(h); parent != IntPtr.Zero && parent != picker; parent = GetParent(parent)) {
       if (GetDlgCtrlID(parent) == 0x47c) { match = true; break; }
     }
     if (match) { named = h; ++namedCount; }
     return true;
   }, IntPtr.Zero);
   if (namedCount == 1) edit = named;
   else if (namedCount != 0 || editCount != 1) edit = IntPtr.Zero;
   IntPtr ok = GetDlgItem(picker, 1);
   uint okOwner = 0;
   if (ok != IntPtr.Zero) GetWindowThreadProcessId(ok, out okOwner);
   IntPtr sent;
   if (edit == IntPtr.Zero || ok == IntPtr.Zero || okOwner != pid ||
       SetControlText(edit, 12, IntPtr.Zero, path, 0x22, 1500, out sent) == IntPtr.Zero || sent == IntPtr.Zero)
     throw new InvalidOperationException("The owned model picker filename field was not set.");
   var echoed = new StringBuilder(path.Length + 2);
   UIntPtr size;
   if (SendMessageTimeout(edit, 13, new UIntPtr((uint)echoed.Capacity), echoed, 0x22, 1500, out size) == IntPtr.Zero ||
       size.ToUInt64() != (ulong)path.Length || !String.Equals(echoed.ToString(), path, StringComparison.Ordinal))
     throw new InvalidOperationException("The owned model picker did not echo the fixture path.");
   if (FindModelPicker(editor, pid) != picker || !IsWindowEnabled(ok) || !PostMessage(picker, 0x0111, new IntPtr(1), ok))
     throw new InvalidOperationException("The owned model picker could not accept the fixture.");
 }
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
 private static bool HasStaticText(IntPtr dialog, string expected) {
   bool matches = false;
   EnumChildWindows(dialog, (h, unused) => {
     if (!String.Equals(ClassName(h), "Static", StringComparison.OrdinalIgnoreCase)) return true;
     var text = new StringBuilder(128);
     UIntPtr length;
     IntPtr sent = SendMessageTimeout(h, 0x000D, new UIntPtr((uint)text.Capacity), text, 0x0022, 150, out length);
     matches = sent != IntPtr.Zero && String.Equals(text.ToString().Trim().Replace("\r\n", "\n"), expected, StringComparison.Ordinal);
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
 public static bool ConfirmFixtureDialog(uint pid, string expectedComment) {
   IntPtr editor = FindEditor(pid);
   if (editor == IntPtr.Zero) return false;
   bool accepted = false;
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid || ClassName(h) != "#32770" || !IsWindowVisible(h) ||
         GetWindow(h, 4) != editor) return true;
     if (!HasFixtureTitle(h) || !HasStaticText(h, expectedComment)) return true;
     IntPtr ok = GetDlgItem(h, 1);
     if (ok == IntPtr.Zero || GetDlgItem(h, 2) == IntPtr.Zero) return true;
     accepted = PostMessage(h, 0x0111, new IntPtr(1), ok);
     return false;
   }, IntPtr.Zero);
   return accepted;
 }
 private static bool IsNoAudioNotice(IntPtr dialog) {
   var title = new StringBuilder(128);
   GetWindowText(dialog, title, title.Capacity);
   // Match the title and exact text; button IDs are not required to close this one warning.
   if (title.Length != 0) return false;
   return HasStaticText(dialog, "Cannot make DirectSound!!") ||
          HasStaticText(dialog, "Failed cooperate DirectSound!!") ||
          HasStaticText(dialog, "DirectSound\u304c\u751f\u6210\u3067\u304d\u307e\u305b\u3093\nDirectSound\u306e\u5229\u7528\u304c\u4e0d\u53ef\u80fd\u3067\u3059");
 }
 public static bool AcknowledgeNoAudio(uint pid) {
   IntPtr editor = FindEditor(pid);
   if (editor == IntPtr.Zero) return false;
   bool accepted = false;
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid || ClassName(h) != "#32770" || !IsWindowVisible(h) ||
         GetWindow(h, 4) != editor || !IsNoAudioNotice(h)) return true;
     accepted = PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero);
     return false;
   }, IntPtr.Zero);
   return accepted;
 }
 private static string SafeText(string value) {
   value = value.Trim().Replace('\r', ' ').Replace('\n', ' ').Replace('\t', ' ');
   if (value.Length == 0) return "<empty>";
   if (value.Length > 160 || value.Contains("\\") || value.Contains("/") || value.Contains("@") ||
       !System.Text.RegularExpressions.Regex.IsMatch(value, @"\A[\p{L}\p{N}\p{Zs}\.\-_:!,?()。！？、：]+\z"))
     return "<omitted>";
   return value;
 }
 public static void WriteStartupDialogDiagnostic(uint pid, string phase) {
   IntPtr editor = FindEditor(pid);
   if (editor == IntPtr.Zero) return;
   EnumWindows((h, unused) => {
     uint ownerPid;
     GetWindowThreadProcessId(h, out ownerPid);
     if (ownerPid != pid || ClassName(h) != "#32770" || !IsWindowVisible(h) ||
         GetWindow(h, 4) != editor) return true;
     var caption = new StringBuilder(256);
     GetWindowText(h, caption, caption.Capacity);
     Console.WriteLine("DTD {0} owned startup dialog caption: {1}", phase, SafeText(caption.ToString()));
     int reported = 0;
     EnumChildWindows(h, (child, data) => {
       if (!String.Equals(ClassName(child), "Static", StringComparison.OrdinalIgnoreCase)) return true;
       var text = new StringBuilder(256);
       UIntPtr length;
       IntPtr sent = SendMessageTimeout(child, 0x000D, new UIntPtr((uint)text.Capacity), text, 0x0022, 150, out length);
       if (sent != IntPtr.Zero && length.ToUInt64() > 0) {
         Console.WriteLine("DTD {0} owned startup dialog text: {1}", phase, SafeText(text.ToString()));
         ++reported;
       }
       return reported < 3;
     }, IntPtr.Zero);
     return false;
   }, IntPtr.Zero);
 }
 public static string DescribeEditorWindows(uint pid) {
   int editor = 0, visibleEditor = 0, dialogs = 0, other = 0;
   int visibleDialogs = 0, ownedDialogs = 0, fixtureTitles = 0, fixtureTexts = 0, okCancel = 0, noAudio = 0, direct3d = 0, hud = 0, modelOpenError = 0, otherTitle = 0;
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
       if (HasStaticText(h, "DTD-owned smoke fixture")) ++fixtureTexts;
       if (GetDlgItem(h, 1) != IntPtr.Zero && GetDlgItem(h, 2) != IntPtr.Zero) ++okCancel;
       var caption = new StringBuilder(128);
       GetWindowText(h, caption, caption.Capacity);
       if (IsNoAudioNotice(h)) ++noAudio;
       else if (caption.ToString() == "Direct3D::Init") ++direct3d;
       else if (caption.ToString() == "InitFont") ++hud;
       else if (caption.ToString() == "open file") ++modelOpenError;
       else if (!HasFixtureTitle(h)) ++otherTitle;
     } else ++other;
     return true;
   }, IntPtr.Zero);
   return String.Format("editor={0}; visibleEditor={1}; dialogs={2}; other={3}; visibleDialogs={4}; ownedDialogs={5}; fixtureTitle={6}; fixtureText={7}; okCancel={8}; noAudio={9}; direct3d={10}; hud={11}; modelOpenError={12}; otherTitle={13}", editor, visibleEditor, dialogs, other, visibleDialogs, ownedDialogs, fixtureTitles, fixtureTexts, okCancel, noAudio, direct3d, hud, modelOpenError, otherTitle);
 }
}
'@
}
$pmxMarkerDir=$null
$pmxMarkerPath=$null
function Start-DtdMatchedChild {
 param([switch]$Direct,[switch]$CpuCase,[switch]$One,[string]$Marker,[string]$Mode='default',[switch]$PoseChild)
 $names=@('OMP_NUM_THREADS','DTD_VALIDATION_PMX_SKINNING','DTD_VALIDATION_PMX_MARKER','DTD_VALIDATION_PMX_FIXTURE','DTD_VALIDATION_POSE_TRACE_FILE','DTD_VALIDATION_POSE_CYCLES','DTD_VALIDATION_POSE_ORDER','DTD_OWNED_PIPELINE_TAPE','DTD_VALIDATION_PUMP_TRACE_FILE','DTD_VALIDATION_PUMP_DETAIL','DTD_OWNED_ADAPTER_TAPE')
 $saved=@{}
 foreach ($n in $names) { $saved[$n]=[Environment]::GetEnvironmentVariable($n,'Process') }
 try {
  foreach ($n in $names) { Remove-Item -LiteralPath ("Env:"+$n) -ErrorAction SilentlyContinue }
  if ($CpuCase -and $One) { $env:OMP_NUM_THREADS='1' }
  if ($PoseChild) {
   if ($null -ne [Environment]::GetEnvironmentVariable('DTD_VALIDATION_POSE_ORDER','Process')) { throw 'Baseline pose scout inherited a candidate order mode.' }
   if (!$posePath -or (Test-Path -LiteralPath $posePath)) { throw 'Expected a fresh owned pose path.' }
   if ($env:DTD_OWNED_TEXTURE_LOOKUP_MODE -ceq 'H') {
    # Dedicated H mode does not opt into residual/pose tapes.
   } elseif ($ResidualScout) {
    $env:DTD_OWNED_PIPELINE_TAPE=$posePath
    $env:DTD_VALIDATION_PUMP_TRACE_FILE=Join-Path (Split-Path -Parent $posePath) 'pump.csv'
   $env:DTD_VALIDATION_PUMP_DETAIL=if ($env:DTD_VMD_TAPE -ceq '1' -or $env:DTD_VMD_PACKED_BOUNDARY_TAPE -ceq '1') {'0'} else {'1'}
   if ($env:DTD_DIRECT_THREAD_PROBE -ceq '1') { $env:DTD_OWNED_ADAPTER_TAPE=Join-Path (Split-Path -Parent $posePath) 'adapter.csv' }
   } else { $env:DTD_VALIDATION_POSE_TRACE_FILE=$posePath }
   if ($PoseCycles) { $env:DTD_VALIDATION_POSE_CYCLES='1' }
  }
  if ($Marker) {
   $env:DTD_VALIDATION_PMX_MARKER=$Marker
   $env:DTD_VALIDATION_PMX_FIXTURE=$model
   if ($Mode -cne 'default') { $env:DTD_VALIDATION_PMX_SKINNING=$Mode }
  }
  if ((!$CpuCase -or !$One) -and $null -ne [Environment]::GetEnvironmentVariable('OMP_NUM_THREADS','Process')) {
   throw 'Non-global diagnostic case inherited OMP_NUM_THREADS.'
  }
  if ((!$Marker -or $Mode -ceq 'default') -and $null -ne [Environment]::GetEnvironmentVariable('DTD_VALIDATION_PMX_SKINNING','Process')) {
   throw 'Default or no-argument diagnostic child inherited a local mode.'
  }
  if ($Direct) {
   return (Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -ArgumentList ('"{0}"' -f $model) -PassThru)
  }
  return (Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -PassThru)
 } finally {
  foreach ($n in $names) {
   if ($null -eq $saved[$n]) { Remove-Item -LiteralPath ("Env:"+$n) -ErrorAction SilentlyContinue }
   else { [Environment]::SetEnvironmentVariable($n,$saved[$n],'Process') }
  }
 }
}


function Finish-OwnedPoseChild {
 param($Process,[IntPtr]$Editor,[hashtable]$Window)
 if ($Process.HasExited -or $Process.Id -ne $Window.pid -or
     $Process.StartTime.ToFileTimeUtc() -ne $Window.process_created_100ns -or
     [DtdPublicWindow]::EditorThread($Editor,[uint32]$Process.Id) -ne $Window.window_tid -or
     ![DtdPublicWindow]::PostPoseClose($Editor,[uint32]$Process.Id)) {
  throw 'Cannot close verified pose editor; no accepted capture.'
 }
 $until=[Diagnostics.Stopwatch]::StartNew()
 $confirmed=$false
 while (!$Process.WaitForExit(100)) {
  if ($until.Elapsed.TotalSeconds -ge 12) { throw 'Graceful pose capture did not finish; no accepted capture.' }
  if (!$confirmed) { $confirmed=[DtdPublicWindow]::ConfirmOwnedPoseQuit($Editor,[uint32]$Process.Id) }
 }
 $f=Get-Item -LiteralPath $posePath
 if ($Process.ExitCode -ne 0 -or $f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -le 0 -or $f.Length -gt 5000000) {
  throw 'Pose output missing/invalid or child did not exit normally.'
 }
 # Footer, marker PID and exact bounds are checked by pose_parse.py before use.
 $Window | ConvertTo-Json -Depth 8 -Compress | Set-Content -LiteralPath $poseMeta -Encoding utf8
}
$app=$null
# On this disposable runner, emit only the matching owned process's crash summary.
function Write-OwnedEditorCrashSummary {
 param([int]$ProcessId,[datetime]$NotBefore,[string]$Executable,[int]$ExitCode)
 $clock=[Diagnostics.Stopwatch]::StartNew()
 $knownModules=@('MikuDanceStudio.exe','ntdll.dll','kernelbase.dll','user32.dll','d3d9.dll','d3d10warp.dll','d3dx9_43.dll','d3d9on12.dll','dsound.dll','ucrtbase.dll','vcruntime140.dll','vcomp140.dll')
 do {
  $events=@(Get-WinEvent -FilterHashtable @{ LogName='Application'; ProviderName='Application Error'; Id=1000; StartTime=$NotBefore } -MaxEvents 16 -ErrorAction SilentlyContinue)
  foreach ($event in $events) {
   try {
    $fields=@{}
    foreach ($entry in ([xml]$event.ToXml()).Event.EventData.Data) { $fields[$entry.Name]=[string]$entry.'#text' }
    if ($fields.AppName -ine 'MikuDanceStudio.exe' -or
        ($fields.AppPath -and $fields.AppPath -ine $Executable)) { continue }
    $eventEditorPid=if ($fields.ProcessId -match '^0[xX]([a-fA-F0-9]+)$') { [Convert]::ToUInt32($Matches[1],16) }
                    elseif ($fields.ProcessId -match '^\d+$') { [uint32]$fields.ProcessId }
                    else { continue }
    if ($eventEditorPid -ne $ProcessId) { continue }
    $code=if ($fields.ExceptionCode -match '^(?:0x)?([A-Fa-f0-9]{8})$') { '0x'+$Matches[1].ToUpperInvariant() } else { 'unavailable' }
    $module=if ($fields.ModuleName -in $knownModules) { $fields.ModuleName.ToLowerInvariant() } else { 'other-or-unknown' }
    Write-Host "Owned editor crash event: exit=$ExitCode exception=$code module=$module"
    return
   } catch {
    # Ignore unrelated or malformed diagnostic events without revealing their text.
   }
  }
  Start-Sleep -Milliseconds 400
 } while ($clock.Elapsed.TotalSeconds -lt 6)
 Write-Host "Owned editor crash event not available within the diagnostic window (exit=$ExitCode)."
}


# Raw ETL and WPT data are runner-local; only bounded aggregates go to stdout.
function Invoke-DtdWpt($tool,[string[]]$arguments) {
 $PSNativeCommandUseErrorActionPreference=$false
 $lines=@(& $tool @arguments 2>&1)
 [pscustomobject]@{ Code=$LASTEXITCODE; Lines=$lines }
}
function Add-DtdTraceMark($trace,[int]$i) {
 $tag="dtd-$($trace.Token)-$i"
 $q0=[Diagnostics.Stopwatch]::GetTimestamp()
 $m=Invoke-DtdWpt $trace.Tool @('-m',$tag)
 $q1=[Diagnostics.Stopwatch]::GetTimestamp()
 if ($m.Code -eq 0 -and $q1 -gt $q0) { [pscustomobject]@{ Q0=$q0; Q1=$q1 } }
}


# Observe the stock D3D9 API events independently; never alter the render path.
# Event identities: Intel PresentMon's Microsoft_Windows_D3D9 provider schema.
function Get-DtdWallClockBracket {
 $q0=[Diagnostics.Stopwatch]::GetTimestamp()
 $fileTime=[DateTime]::UtcNow.ToFileTimeUtc()
 $q1=[Diagnostics.Stopwatch]::GetTimestamp()
 [pscustomobject]@{ Q0=$q0; Q1=$q1; FileTime=$fileTime }
}
function Write-DtdPresentSummary($presentTrace,$first,$last,$windows) {
 if ($windows.Count -ne 3 -or $first.Q1 -ge $windows[0].inner_begin -or $last.Q0 -le $windows[-1].inner_end) { return }
 $ticksPerQpc=1e7/[Diagnostics.Stopwatch]::Frequency
 $delta=$last.FileTime-$first.FileTime
 $lo=($last.Q0-$first.Q1)*$ticksPerQpc-300000
 $hi=($last.Q1-$first.Q0)*$ticksPerQpc+300000
 if ($delta -lt $lo -or $delta -gt $hi -or
     ($last.Q1-$last.Q0)*$ticksPerQpc -gt 100000 -or ($first.Q1-$first.Q0)*$ticksPerQpc -gt 100000) {
  Write-Host 'D3D9 timing: clock bracket rejected.'
  return
 }
 $timeline=@(foreach ($w in $windows) {
  if ($w.frequency -ne [Diagnostics.Stopwatch]::Frequency -or $w.pid -ne $windows[0].pid -or $w.window_tid -ne $windows[0].window_tid) { return }
  @{
   Label=$w.label
   Start=$first.FileTime+[long](($w.inner_begin-$first.Q0)*$ticksPerQpc)+1500000
   End=$first.FileTime+[long](($w.inner_end-$first.Q0)*$ticksPerQpc)-1500000
   Begins=0; Ends=0; Ambiguous=0; Pending=[long]0; Times=[Collections.Generic.List[double]]::new()
  }
 })
 if ($timeline.Count -ne 3) { return }
 $eventCount=0
 $provider=[Guid]'783aca0a-790e-4d7f-8451-aa850511c6b9'
 Get-WinEvent -Path $presentTrace -Oldest -ErrorAction SilentlyContinue | ForEach-Object {
  $event=$_
  try {
   if ($event.ProviderId -ne $provider -or $event.Id -notin 1,2 -or
       $event.ProcessId -ne $windows[0].pid -or $event.ThreadId -ne $windows[0].window_tid -or !$event.TimeCreated) { return }
   $eventCount++
   $stamp=$event.TimeCreated.ToFileTimeUtc()
   foreach ($phase in $timeline) {
    if ($stamp -lt $phase.Start -or $stamp -ge $phase.End) { continue }
    if ($event.Id -eq 1) {
     $phase.Begins++
     if ($phase.Pending -ne 0) { $phase.Ambiguous++ }
     $phase.Pending=$stamp
    } else {
     $phase.Ends++
     if ($phase.Pending -gt 0 -and $stamp -ge $phase.Pending) { $phase.Times.Add(($stamp-$phase.Pending)/10000.0) }
     $phase.Pending=0
    }
   }
  } finally { $event.Dispose() }
 }
 if ($eventCount -eq 0) { Write-Host 'D3D9 timing: no matched runtime events; not zero present rate.'; return }
 foreach ($phase in $timeline) {
  $sorted=@($phase.Times | Sort-Object)
  $seconds=($phase.End-$phase.Start)/1e7
  $valid=$phase.Ambiguous -eq 0 -and $sorted.Count -ge 5 -and $sorted.Count -ge ([Math]::Max($phase.Begins,$phase.Ends)-2)
  [ordered]@{ phase=$phase.Label; present_calls_per_second=[Math]::Round($phase.Begins/$seconds,2); paired_calls=$sorted.Count;
             api_p95_ms=$(if ($valid) { [Math]::Round($sorted[[int][Math]::Ceiling(.95*$sorted.Count)-1],3) } else {$null});
             qualification='D3D9 API call starts and paired return times, not compositor frames or GPU execution.' } | ConvertTo-Json -Compress | Write-Host
 }
}
function Read-DtdModules($app) {
 $out=@{}
 $app.Refresh()
 if ($app.HasExited) { return $out }
 foreach ($m in $app.Modules) {
  try {
   $base=[uint64]$m.BaseAddress.ToInt64()
   $size=[uint64]$m.ModuleMemorySize
   if ($base -gt 0 -and $size -gt 0) {
    $out["$base/$size/$($m.ModuleName.ToLowerInvariant())"]=@{ Base=$base; End=($base+$size); Name=$m.ModuleName.ToLowerInvariant() }
   }
  } catch {
   # An inaccessible module range is not attributed.
  } finally { $m.Dispose() }
 }
 return $out
}
function Write-DtdHotSampleGroups($dump,$target,$hot,$clock,[long]$begin,[long]$end,$known,$moduleStart,$moduleEnd) {
 $hotSet=@{}
 foreach ($thread in $hot) { $hotSet[[int]$thread.Tid]=$true }
 $images=@(foreach ($key in $moduleStart.Keys) {
  if ($moduleEnd.ContainsKey($key)) { $moduleStart[$key] }
 })
 $rows=0; $pidRows=0; $hotRows=0; $leaf=@{}
 $head='^\s*SampledProfile\s*,\s*(?<time>\d+(?:\.\d+)?)\s*,\s*"?MikuDanceStudio(?:\.exe)?\s*\((?<pid>\d+)\)"?\s*,\s*(?<tid>\d+)\s*,\s*(?<pc>[^,]*)'
 foreach ($line in [IO.File]::ReadLines($dump)) {
  if (!$line.TrimStart().StartsWith('SampledProfile,',[StringComparison]::OrdinalIgnoreCase) -and
      !$line.TrimStart().StartsWith('SampledProfile ',[StringComparison]::OrdinalIgnoreCase)) { continue }
  $rows++
  $m=[regex]::Match($line,$head,[Text.RegularExpressions.RegexOptions]::IgnoreCase)
  if (!$m.Success -or [int]$m.Groups['pid'].Value -ne $target.pid) { continue }
  $stamp=[double]::Parse($m.Groups['time'].Value,[Globalization.CultureInfo]::InvariantCulture)*$clock.Scale
  if ($stamp -lt $begin -or $stamp -ge $end) { continue }
  $pidRows++
  if (!$hotSet.ContainsKey([int]$m.Groups['tid'].Value)) { continue }
  $hotRows++
  $name=''
  $pc=$m.Groups['pc'].Value.Trim().Trim('"')
  if ($pc -match '^(?i)0x([a-f0-9]{1,16})$') {
   $address=[Convert]::ToUInt64($Matches[1],16)
   foreach ($image in $images) {
    if ($image.Base -le $address -and $address -lt $image.End) {
     if ($name) { $name=''; break }
     $name=$image.Name
    }
   }
  } elseif ($pc -match '(?i)^([a-z0-9_.-]+\.(?:dll|exe|sys))!') {
   $name=$Matches[1].ToLowerInvariant()
  }
  $group=if (!$name) {'unknown'} elseif ($known.ContainsKey($name)) {$known[$name]} else {'other'}
  $leaf[$group]++
 }
 [ordered]@{ sampled_profile_rows=$rows; target_samples_in_stopped_range=$pidRows; hot_samples_in_stopped_range=$hotRows;
             stable_user_module_ranges=$images.Count; sampled_hot_ip_groups=$leaf;
             qualification='Unweighted sampled instruction-pointer rows for stopped hot thread IDs with validated CPU lifetimes; not whole stacks.' } | ConvertTo-Json -Depth 4 | Write-Host
}
function Write-DtdStoppedTrace($trace,$marks,$windows,$moduleStart=@{},$moduleEnd=@{}) {
 if ($marks.Count -ne 4 -or ($windows.Count -notin 1,3)) { Write-Host 'Trace: incomplete phase or mark brackets.'; return }
 $etl=Join-Path $trace.Dir 'cpu.etl'
 $dump=Join-Path $trace.Dir 'local.csv'
 $r=Invoke-DtdWpt $trace.Tool @('-i',$etl,'-o',$dump,'-a','dumper')
 if ($r.Code -ne 0 -or !(Test-Path -LiteralPath $dump -PathType Leaf)) {
  $rawKernel=Join-Path $trace.Dir 'kernel.etl'
  if (!(Test-Path -LiteralPath $rawKernel -PathType Leaf)) { Write-Host "Trace: local mark export unavailable (code=$($r.Code))."; return }
  $etl=$rawKernel
  $dump=Join-Path $trace.Dir 'kernel-local.csv'
  $r=Invoke-DtdWpt $trace.Tool @('-i',$etl,'-o',$dump,'-a','dumper')
  if ($r.Code -ne 0 -or !(Test-Path -LiteralPath $dump -PathType Leaf)) { Write-Host "Trace: raw kernel fallback unavailable (code=$($r.Code))."; return }
  Write-Host 'Trace: local analysis reads the captured kernel file instead of the merged file.'
 }
 $stamp=@{}
 $pattern='^\s*[^,]+,\s*(?<t>\d+(?:\.\d+)?)\s*,.*[ ,"]dtd-'+[regex]::Escape($trace.Token)+'-(?<n>[1-4])(?=[ ,"]|$)'
 foreach ($line in [IO.File]::ReadLines($dump)) {
  if ($line -notlike "*$($trace.Token)*") { continue }
  $m=[regex]::Match($line,$pattern)
  if (!$m.Success) { continue }
  $index=[int]$m.Groups['n'].Value
  if (!$stamp.ContainsKey($index)) { $stamp[$index]=[Collections.Generic.HashSet[double]]::new() }
  $null=$stamp[$index].Add([double]::Parse($m.Groups['t'].Value,[Globalization.CultureInfo]::InvariantCulture))
  if ($stamp[$index].Count -gt 32) { Write-Host 'Trace: too many distinct mark records.'; return }
 }
 if ($stamp.Count -ne 4) { Write-Host "Trace: matched $($stamp.Count) of 4 marks."; return }
 $origin=$marks[0].Q0
 $rate=[Diagnostics.Stopwatch]::Frequency/1e6
 # Multiple export rows may describe the same mark. Keep one timestamp
 # per equal row, then accept only one bounded clock band satisfying all
 # four actual command brackets. Do not select a duplicate by row order.
 Write-Host ('Trace: distinct mark records per command='+((1..4 | ForEach-Object {$stamp[$_].Count}) -join ','))
 $clocks=@(foreach ($scale in 1,1000) {
  $bands=@([pscustomobject]@{ Lo=[double]::NegativeInfinity; Hi=[double]::PositiveInfinity })
  for ($i=0;$i -lt 4;$i++) {
   $markLo=($marks[$i].Q0-$origin)/$rate
   $markHi=($marks[$i].Q1-$origin)/$rate
   if ($markHi-$markLo -gt 250000 -or ($i -gt 0 -and $marks[$i].Q0 -le $marks[$i-1].Q1)) { $bands=@(); break }
   $candidates=@(foreach ($band in $bands) {
    foreach ($value in $stamp[$i+1]) {
     $lo=[Math]::Max($band.Lo,$value*$scale-$markHi-1000)
     $hi=[Math]::Min($band.Hi,$value*$scale-$markLo+1000)
     if ($lo -le $hi) { [pscustomobject]@{ Lo=$lo; Hi=$hi; Scale=$scale } }
    }
   })
   $merged=[Collections.Generic.List[object]]::new()
   foreach ($band in ($candidates | Sort-Object Lo)) {
    if ($merged.Count -eq 0 -or $band.Lo -gt $merged[$merged.Count-1].Hi) { $merged.Add($band) }
    else { $merged[$merged.Count-1].Hi=[Math]::Max($merged[$merged.Count-1].Hi,$band.Hi) }
   }
   $bands=@($merged.ToArray())
   if ($bands.Count -eq 0 -or $bands.Count -gt 32) { $bands=@(); break }
  }
  $bands
 })
 if ($clocks.Count -ne 1 -or ($clocks[0].Hi-$clocks[0].Lo) -gt 250000 -or $marks[1].Q1 -ge $windows[0].inner_begin -or $marks[2].Q0 -le $windows[-1].inner_end) { Write-Host 'Trace: clock mapping rejected.'; return }
 $target=if ($windows.Count -eq 1) { $windows[0] } else { $windows[1] }
 if ($target.label -cne 'ray-off-stopped' -or $target.frequency -ne [Diagnostics.Stopwatch]::Frequency) { return }
 $begin=[long][Math]::Ceiling(($target.inner_begin-$origin)/$rate+$clocks[0].Hi+100000)
 $end=[long][Math]::Floor(($target.inner_end-$origin)/$rate+$clocks[0].Lo-100000)
 if ($begin -lt 0 -or ($end-$begin) -lt 8000000) { Write-Host 'Trace: stopped interval insufficient.'; return }
 Write-Host 'Trace: four marks and the stopped interval are aligned.'
 $stats=Invoke-DtdWpt $trace.Tool @('-i',$etl,'-a','tracestats','-timespan')
 $loss=Get-DtdEtwLossStatus -ExitCode $stats.Code -Lines $stats.Lines
 Write-Host ('Trace: loss_status={0}; tracestats_exit={1}.' -f $loss,$stats.Code)
 if ($loss -ceq 'lost') { Write-Host 'Trace: known loss; do not attribute.'; return }
 if ($loss -cne 'verified') { Write-Host 'Trace: loss status unknown; do not attribute.'; return }
 $lossOk=$true
 $range=@('-range',"$($begin)us","$($end)us")
 $known=@{'mikudancestudio.exe'='dtd';'vcomp140.dll'='openmp';'libomp.dll'='openmp';'d3d10warp.dll'='warp';'d3d12warp.dll'='warp';'d3d9.dll'='dx9';'d3d9on12.dll'='dx9';'dxgi.dll'='dxgi';'dsound.dll'='audio';'ntdll.dll'='windows';'kernelbase.dll'='windows';'ntoskrnl.exe'='windows'}
 $prev=$env:_NT_SYMBOL_PATH
 $env:_NT_SYMBOL_PATH=''
 try {
  $p=Invoke-DtdWpt $trace.Tool (@('-i',$etl,'-a','profile','-detail')+$range)
  $groups=@{}
  foreach ($raw in $p.Lines) {
   if ([string]$raw -notmatch '(?i)\bMikuDanceStudio(?:\.exe)?\s+\((\d+)\),\s*(\d+),\s*\d+(?:\.\d+)?,\s*(.*?)\s*$' -or [int]$Matches[1] -ne $target.pid) { continue }
   $weight=[long]$Matches[2]
   $name=[IO.Path]::GetFileName($Matches[3].Trim('"')).ToLowerInvariant()
   $bucket=if (!$name -or $name -eq 'unknown') { 'unknown' } elseif ($known.ContainsKey($name)) { $known[$name] } else { 'other' }
   $groups[$bucket]+=$weight
  }
  $totalWeight=[double]($groups.Values | Measure-Object -Sum).Sum
  if ($null -ne $target.process_cpu -and $target.process_cpu -lt 0.01 -and $totalWeight -gt 0) {
   Write-Host 'Trace: target rows disagree with essentially idle process counters; do not attribute.'
   return
  }
  $hot=@($target.threads | Where-Object { $_.Tid -ne $target.window_tid -and $_.Total -gt 0 } | Sort-Object Total -Descending | Select-Object -First 5)
  Write-DtdHotSampleGroups $dump $target $hot $clocks[0] $begin $end $known $moduleStart $moduleEnd
  $stackCode=-1
  $seen=@{}
  if ($hot.Count -gt 0) {
   $arguments=@('-i',$etl,'-a','stack','-butterfly','10')+$range+@('-pid',"$($target.pid)",'-tid')+@($hot | ForEach-Object { "$($_.Tid)" })
   $st=Invoke-DtdWpt $trace.Tool $arguments
   $stackCode=$st.Code
   foreach ($raw in $st.Lines) {
    foreach ($name in $known.Keys) {
     if ([string]$raw -match ('(?i)\b'+[regex]::Escape($name)+'!')) { $seen[$known[$name]]=$true }
    }
   }
  }
  [ordered]@{ phase='ray-off-stopped'; zero_loss_verified=$lossOk; module_report_code=$p.Code; sampled_module_weights=$groups;
             hot_thread_count=$hot.Count; stack_report_code=$stackCode; hot_stack_groups_present=@($seen.Keys | Sort-Object);
             qualification='Process-wide module weights and presence in filtered stacks; no per-thread weight claim.' } | ConvertTo-Json -Depth 4 | Write-Host
 } finally { $env:_NT_SYMBOL_PATH=$prev }
}


function Read-EmptyThreadTimes($process) {
 $process.Refresh()
 $out=@{}
 foreach ($thread in $process.Threads) {
  try {
   $birth=$thread.StartTime.ToFileTimeUtc()
   $out["$($thread.Id):$birth"]=@{ Tid=$thread.Id; Total=$thread.TotalProcessorTime.TotalSeconds }
  } catch {
   # A thread that cannot be matched in the two snapshots is not attributed.
  } finally { $thread.Dispose() }
 }
 return $out
}
function Measure-EmptyDtd($process,[IntPtr]$editor) {
 $pidValue=[uint32]$process.Id
 if ($PoseDirectory) {
  $readyClock=[Diagnostics.Stopwatch]::StartNew()
  $posted=$false
  $readySamples=0
  $why='not-observed'
  do {
   if ($process.HasExited) { throw 'Owned pose editor exited before normal mode could be checked.' }
   $why=[DtdPublicWindow]::PoseMenuState($editor,$pidValue)
   if ($why -ceq 'ready') { $readySamples++ } else { $readySamples=0 }
   if ($readySamples -ge 2) { break }
   if ($why -ceq 'mme-checked' -and !$posted) {
    $posted=$true
    if (![DtdPublicWindow]::EmptyModeValid($editor,$pidValue,$true)) { throw 'Owned pose editor MME-off command could not be posted.' }
   }
   Start-Sleep -Milliseconds 200
  } while ($readyClock.Elapsed.TotalSeconds -lt 10)
  if ($readySamples -lt 2) { throw ("Owned pose editor normal / MME-off readback unavailable: "+$why) }
  Write-Host 'Owned pose editor normal / MME-off state confirmed twice.'
 } else {
  $tid=[DtdPublicWindow]::EditorThread($editor,$pidValue)
  if ($tid -eq 0 -or ![DtdPublicWindow]::EmptyModeValid($editor,$pidValue,$true)) { throw 'Empty editor was not in the expected normal mode.' }
  Start-Sleep -Milliseconds 750
 }
 $tid=[DtdPublicWindow]::EditorThread($editor,$pidValue)
 if ($tid -eq 0 -or ![DtdPublicWindow]::EmptyModeValid($editor,$pidValue,$false)) { throw 'Empty editor MME-off state was not confirmed.' }
 $process.Refresh()
 $lifetime=$process.StartTime.ToFileTimeUtc()
 $outer0=[Diagnostics.Stopwatch]::GetTimestamp()
 [long]$processTicksStart=$process.TotalProcessorTime.Ticks
 $start=Read-EmptyThreadTimes $process
 $q0=[Diagnostics.Stopwatch]::GetTimestamp()
 Start-Sleep -Seconds 12
 $q1=[Diagnostics.Stopwatch]::GetTimestamp()
 $end=Read-EmptyThreadTimes $process
 $process.Refresh()
 if ($process.HasExited -or $process.StartTime.ToFileTimeUtc() -ne $lifetime -or
     [DtdPublicWindow]::EditorThread($editor,$pidValue) -ne $tid -or ![DtdPublicWindow]::EmptyModeValid($editor,$pidValue,$false)) {
  throw 'Empty editor identity or graphics state changed.'
 }
 [long]$processTicksEnd=$process.TotalProcessorTime.Ticks
 $outer1=[Diagnostics.Stopwatch]::GetTimestamp()
 if ($processTicksEnd -lt $processTicksStart) { throw 'Native process CPU counter regressed.' }
 [double]$used=($processTicksEnd-$processTicksStart)/10000000.0
 $threads=@(foreach ($key in $start.Keys) {
  if ($end.ContainsKey($key) -and $end[$key].Total -ge $start[$key].Total) {
    @{ Tid=$start[$key].Tid; Total=($end[$key].Total-$start[$key].Total) }
  }
 })
 $rate=[Diagnostics.Stopwatch]::Frequency
 $uiSeconds=($threads | Where-Object { $_.Tid -eq $tid } | Measure-Object -Sum Total).Sum
 $seenSeconds=($threads | Measure-Object -Sum Total).Sum
 Write-Host ('Empty control: logical_cpu={0:F3}; ui_share={1}; thread_coverage={2}.' -f ($used*$rate/($outer1-$outer0)),$(if ($used -gt 0) {[Math]::Round($uiSeconds/$used,3)} else {'n/a'}),$(if ($used -gt 0) {[Math]::Round($seenSeconds/$used,3)} else {'n/a'}))
 @{ label='ray-off-stopped'; pid=$pidValue; process_created_100ns=$lifetime; window_tid=$tid; outer_begin=$outer0; outer_end=$outer1; inner_begin=$q0; inner_end=$q1; frequency=$rate; threads=$threads; process_cpu=$used }
}
$traceState=$null
$traceOwn=$false
$presentOwn=$false
$presentName=$null
$presentFile=$null
try {
 if (($CpuGrid -or $EmptyTrace) -and !$PmxCpuOnly) {
  $wpt=Join-Path $([Environment]::GetFolderPath('ProgramFilesX86')) 'Windows Kits/10/Windows Performance Toolkit/xperf.exe'
  if (!(Test-Path -LiteralPath $wpt -PathType Leaf)) { Write-Host 'Trace: xperf unavailable.' }
  else {
   $check=Invoke-DtdWpt 'logman.exe' @('query','-ets')
   if ($check.Code -ne 0 -or ($check.Lines -match '(?i)NT Kernel Logger')) { Write-Host 'Trace: logger ownership precondition not met.' }
   else {
    $token=[Guid]::NewGuid().ToString('N')
    $dir=Join-Path $env:RUNNER_TEMP "dtd-cpu-$token"
    $null=New-Item -ItemType Directory -Path $dir
    $traceState=@{ Tool=$wpt; Dir=$dir; Token=$token }
    $start=Invoke-DtdWpt $wpt @('-on','PROC_THREAD+LOADER+PROFILE','-stackwalk','Profile','-BufferSize','256','-MinBuffers','16','-MaxBuffers','64','-f',(Join-Path $dir 'kernel.etl'))
    $traceOwn=$start.Code -eq 0
    Write-Host "Trace: owned session started=$traceOwn."
    if ($CpuGrid) {
     $presentName="DTD-D3D9-$token"
     $presentFile=Join-Path $dir 'present.etl'
     $presentStart=Invoke-DtdWpt 'logman.exe' @('create','trace',$presentName,'-p','Microsoft-Windows-D3D9','0x2','0xff','-o',$presentFile,'-ct','perf','-ets')
     $presentOwn=$presentStart.Code -eq 0
     Write-Host "D3D9 timing: owned session started=$presentOwn (code=$($presentStart.Code))."
    }
   }
  }
 }
 if ($PmxCpuOnly -and ($CpuGrid -or $EmptyTrace)) {
  Write-Host 'Measurement mode=cpu_only; Present API, displayed FPS and ETW stacks not measured.'
 }
 $startedAt=Get-Date
 if ($VerifyPmxMarker) {
  $pmxMarkerDir=Join-Path $root ('pmx-team-'+[guid]::NewGuid().ToString('N'))
  $null=New-Item -ItemType Directory -Path $pmxMarkerDir -ErrorAction Stop
  $pmxMarkerPath=Join-Path $pmxMarkerDir 'team.json'
 }
 $app=Start-DtdMatchedChild -Direct:$DirectStartup -CpuCase:([bool]$CpuGrid) -One:$OneWorkerControl -Marker $pmxMarkerPath -Mode $PmxLocalMode -PoseChild:([bool]$PoseDirectory)
 $limit=[Diagnostics.Stopwatch]::StartNew()
 $confirmed=$false
 $audioNotice=$false
 $modelPickerOpened=$false
 $modelPathSubmitted=$false
 $textureAsked=$false
 $shadowAsked=$false
 $shadowChecked=0
 $shadowObservedWindow=[IntPtr]::Zero
 $shadowObservedTid=0
 $ready=$false
 do {
  Start-Sleep -Milliseconds 400
  $app.Refresh()
  if ($app.HasExited) {
   Write-OwnedEditorCrashSummary -ProcessId $app.Id -NotBefore $startedAt -Executable $exe -ExitCode $app.ExitCode
   throw "Editor exited at startup (exit $($app.ExitCode))."
  }
  if (!$audioNotice -and [DtdPublicWindow]::AcknowledgeNoAudio([uint32]$app.Id)) {
   $audioNotice=$true
   Write-Host 'Acknowledged the runner-only DirectSound unavailable notice; audio is not part of this visual test.'
  }
  if (!$confirmed -and [DtdPublicWindow]::ConfirmFixtureDialog([uint32]$app.Id,$fixtureComment)) {
   $confirmed=$true
   Write-Host 'Accepted the expected owned-model information dialog.'
  }
  $hwnd=[DtdPublicWindow]::FindEditor([uint32]$app.Id)
  $editorVisible=$hwnd -ne [IntPtr]::Zero -and [DtdPublicWindow]::IsWindowVisible($hwnd)
  $editorEnabled=$editorVisible -and [DtdPublicWindow]::IsWindowEnabled($hwnd)
  if ($EmptyTrace -and $editorEnabled) {
   $ready=$true
   break
  }
  if (!$DirectStartup -and !$modelPickerOpened -and $editorEnabled) {
   if ($env:DTD_OWNED_TEXTURE_LOOKUP_MODE -cin ('S','C','H')) {
    $status=[DtdPublicWindow]::PoseMenuState($hwnd,[uint32]$app.Id)
    if ($status -ceq 'mme-checked') {
     if (!$textureAsked) {
      $textureAsked=$true
      if (![DtdPublicWindow]::EmptyModeValid($hwnd,[uint32]$app.Id,$true)) { throw 'Texture scout could not set MME-off.' }
     }
     continue
    }
    if ($status -cne 'ready') { continue }
    $tid=[DtdPublicWindow]::EditorThread($hwnd,[uint32]$app.Id)
    if ($tid -eq 0) { throw 'Texture scout editor lost ownership.' }
    if ($shadowObservedWindow -eq [IntPtr]::Zero) { $shadowObservedWindow=$hwnd; $shadowObservedTid=$tid }
    elseif ($shadowObservedWindow -ne $hwnd -or $shadowObservedTid -ne $tid) { throw 'Texture scout editor identity changed.' }
    $shadow=[DtdPublicWindow]::TextureSelfShadowState($hwnd,[uint32]$app.Id)
    if ($shadow -ceq 'on-enabled') {
     $shadowChecked=0
     if (!$shadowAsked) {
      if (![DtdPublicWindow]::PostTextureSelfShadowOff($hwnd,[uint32]$app.Id)) { throw 'Owned stock self-shadow command did not post.' }
      $shadowAsked=$true
     }
     continue
    }
    if ($shadow -cne 'off') { throw ('Owned self-shadow menu state unavailable: '+$shadow) }
    if ((++$shadowChecked) -lt 2) { continue }
    Write-Host 'Owned fixed-path scout confirmed MME and self-shadow disabled.'
   }
   if (![DtdPublicWindow]::OpenModelPicker($hwnd,[uint32]$app.Id)) { throw 'Could not open the native Load Model picker.' }
   $modelPickerOpened=$true
   Write-Host 'Empty editor is visible; loading the owned model from its native button.'
   continue
  }
  if (!$DirectStartup -and $modelPickerOpened -and !$modelPathSubmitted -and $editorVisible) {
   $picker=[DtdPublicWindow]::FindModelPicker($hwnd,[uint32]$app.Id)
   if ($picker -ne [IntPtr]::Zero) {
    [DtdPublicWindow]::SubmitModelPicker($hwnd,[uint32]$app.Id,$picker,$model)
    $modelPathSubmitted=$true
    Write-Host 'The owned model picker accepted the generated fixture path.'
   }
  }
  $ready=$editorEnabled -and $confirmed -and ($DirectStartup -or $modelPathSubmitted)
 } while (!$ready -and $limit.Elapsed.TotalSeconds -lt 40)
 if (!$ready) {
  if (!$DirectStartup) {
   $windowState=[DtdPublicWindow]::DescribeEditorWindows([uint32]$app.Id)
   throw "Empty-first model load timed out (visible=$editorVisible; pickerOpened=$modelPickerOpened; pathSubmitted=$modelPathSubmitted; fixtureConfirmed=$confirmed; $windowState)."
  }
  $windowState=[DtdPublicWindow]::DescribeEditorWindows([uint32]$app.Id)
  [DtdPublicWindow]::WriteStartupDialogDiagnostic([uint32]$app.Id,'model')
  # A no-argument control separates editor initialization from loading the test PMX.
  # It cannot turn a failure of the primary model test into a pass.
  Stop-Process -Id $app.Id -Force
  if (!$app.WaitForExit(3000)) { throw 'The owned test editor did not exit for the control launch.' }
  $app=$null
  $app=Start-DtdMatchedChild
  $controlClock=[Diagnostics.Stopwatch]::StartNew()
  $controlState='no visible editor'
  do {
   Start-Sleep -Milliseconds 400
   $app.Refresh()
   if ($app.HasExited) {
    $controlState="editor exited ($($app.ExitCode))"
    break
   }
   $controlWindow=[DtdPublicWindow]::FindEditor([uint32]$app.Id)
   if ($controlWindow -and [DtdPublicWindow]::IsWindowVisible($controlWindow)) {
    $controlState='visible editor'
    break
   }
  } while ($controlClock.Elapsed.TotalSeconds -lt 10)
  if (!$app.HasExited -and $controlState -ne 'visible editor') {
   [DtdPublicWindow]::WriteStartupDialogDiagnostic([uint32]$app.Id,'empty')
  }
  Write-Host "DTD empty-editor control: $controlState"
  throw "No visible editor window ($windowState; acceptedFixtureDialog=$confirmed)."
 }

 if ($EmptyTrace) {
  $marks=@()
  if ($traceOwn) {
   $marks+=Add-DtdTraceMark $traceState 1
   Start-Sleep -Milliseconds 200
   $marks+=Add-DtdTraceMark $traceState 2
  }
  $emptyWindows=@(Measure-EmptyDtd $app $hwnd)
  if ($PoseDirectory) { $poseWindow=$emptyWindows[0] }
  if ($traceOwn) {
   $marks+=Add-DtdTraceMark $traceState 3
   Start-Sleep -Milliseconds 200
   $marks+=Add-DtdTraceMark $traceState 4
   $stop=Invoke-DtdWpt $traceState.Tool @('-stop','NT Kernel Logger','-d',(Join-Path $traceState.Dir 'cpu.etl'))
   $traceOwn=$false
   if ($stop.Code -eq 0) {
    try { Write-DtdStoppedTrace $traceState @($marks | Where-Object { $null -ne $_ }) $emptyWindows }
    catch { Write-Host 'Empty CPU trace: analysis unsupported or counters unavailable.' }
   } else { Write-Host 'Empty CPU trace: owned session stop/merge failed.' }
  }
  return
 }
 $hits=0
 $viewportAttempts=0
 $viewportNote="not observed"
 for ($attempt=0; $attempt -lt 6 -and $hits -lt 120; ++$attempt) {
  Start-Sleep -Seconds 2
  $app.Refresh()
  if ($app.HasExited) {
   Write-OwnedEditorCrashSummary -ProcessId $app.Id -NotBefore $startedAt -Executable $exe -ExitCode $app.ExitCode
   throw "Editor exited before the viewport sample (exit $($app.ExitCode))."
  }
  $hwnd=[DtdPublicWindow]::FindEditor([uint32]$app.Id)
  if (!$hwnd -or ![DtdPublicWindow]::IsWindowVisible($hwnd)) {
   $viewportNote="no visible same-process editor"
   continue
  }
  if ([DtdPublicWindow]::IsIconic($hwnd)) {
   $null=[DtdPublicWindow]::ShowWindowAsync($hwnd,9)
   $viewportNote="editor minimized"
   continue
  }
  $null=[DtdPublicWindow]::SetForegroundWindow($hwnd)
  $dim=[DtdPublicWindow+R]::new()
  $pt=[DtdPublicWindow+P]::new()
  if (![DtdPublicWindow]::GetClientRect($hwnd,[ref]$dim)) {
   $viewportNote="client rectangle unavailable"
   continue
  }
  if (![DtdPublicWindow]::ClientToScreen($hwnd,[ref]$pt)) {
   $viewportNote="client-to-screen mapping unavailable"
   continue
  }
  $w=$dim.Right-$dim.Left
  $h=$dim.Bottom-$dim.Top
  if ($w -lt 640 -or $h -lt 420) {
   $viewportNote="client too small ($w x $h)"
   continue
  }
  ++$viewportAttempts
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
 if ($viewportAttempts -eq 0) {
  $windowState=[DtdPublicWindow]::DescribeEditorWindows([uint32]$app.Id)
  throw "Cannot locate a stable editor viewport ($viewportNote; $windowState)."
 }
 if ($hits -lt 120) { throw 'Owned colored PMX was not verified on screen.' }
 Write-Host "PASS: visible DTD and owned model pixels (sampled pixels=$hits)"
 if ($PoseDirectory -and !$CpuGrid) {
  $poseWindow=Measure-EmptyDtd $app $hwnd
  return
 }
 if ($env:DTD_OWNED_TEXTURE_LOOKUP_MODE -cin ('S','C','H')) {
   if (!$CpuGrid -or !$ResidualScout -or !$PmxCpuOnly -or !$PoseDirectory -or $OneWorkerControl -or $VerifyPmxMarker -or
       $env:DTD_OWNED_TEXTURE_LOOKUP_OUT -cne (Join-Path $poseDir.FullName 'lookup.json')) { throw 'Texture scout requires dedicated owned scope.' }
   $pidValue=[uint32]$app.Id
   $tid=[DtdPublicWindow]::EditorThread($hwnd,$pidValue)
   if ($tid -eq 0 -or $hwnd -ne $shadowObservedWindow -or $tid -ne $shadowObservedTid -or [DtdPublicWindow]::TextureSelfShadowState($hwnd,$pidValue) -cne 'off') { throw 'Texture scout verified fixed controls were not preserved.' }
   $timeout=[Diagnostics.Stopwatch]::StartNew()
   $complete=$false
   do {
    if ($app.HasExited) { throw 'Editor exited before its texture scout receipt.' }
    if (Test-Path -LiteralPath $env:DTD_OWNED_TEXTURE_LOOKUP_OUT -PathType Leaf) {
     try {
      $file=[IO.File]::Open($env:DTD_OWNED_TEXTURE_LOOKUP_OUT,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
      try {
       if ($file.Length -gt 8192) { throw 'Texture scout receipt oversize.' }
       $reader=[IO.StreamReader]::new($file)
       try { $native=$reader.ReadToEnd() | ConvertFrom-Json }
       finally { $reader.Dispose() }
       if ($native.complete -eq $true -and $native.pid -eq $pidValue -and $native.tid -eq $tid) { $complete=$true; break }
      } finally { $file.Dispose() }
     } catch [System.IO.IOException] {}
    }
    Start-Sleep -Milliseconds 100
   } while ($timeout.Elapsed.TotalSeconds -lt 12)
   if (!$complete -or [DtdPublicWindow]::TextureSelfShadowState($hwnd,$pidValue) -cne 'off') { throw 'No closed owned fixed-path scout receipt.' }
   if ($reloadReceipt) {
    # Validate the already exclusively read, closed pre-reload H receipt before any command.
    if ($native.schema -ne 1 -or $native.mode -cne 'H' -or $native.draws -ne 16 -or $native.warm -ne 4 -or
        $native.errors -ne 0 -or $native.cycles -ne 0 -or $native.visits.Count -ne 1 -or
        $native.visits[0].Count -ne 3 -or $native.visits[0][0] -ne 0 -or $native.visits[0][1] -ne 19 -or
        $native.visits[0][2] -ne 16 -or $native.bins.Count -ne 20) { throw 'Held reload requires an accepted stock H prelude.' }
    for($i=0;$i -lt 20;++$i) {
     $b=$native.bins[$i]; $expected=if($i -in 4,19){3840}else{0}
     if($b.Count -ne 5 -or $b[0] -ne [Math]::Floor($i/5.0) -or $b[1] -ne ($i%5) -or
        $b[2] -ne $expected -or $b[3] -lt $b[2] -or $b[4] -lt 0 -or $b[4] -gt 10000 -or
        $b[3] -gt ($b[2]*$b[4])) { throw 'Held reload prelude role counts did not qualify.' }
    }
    $h=$native.shadow; $v=$native.provenance; $pub=$native.publication
    if($h.stock_only -ne $true -or $h.would_hit -lt 1 -or $h.would_hit -gt 7680 -or
       $h.would_hit -ne $h.exact -or $h.mismatch -ne 0 -or $h.callback_conflict -ne 0 -or
       $h.not_seeded -lt 0 -or $h.bounded_key_skip -lt 0 -or $v.windows -ne 16 -or $v.clean -ne 16 -or
       $v.reasons.Count -ne 5 -or $v.writer_begins.Count -ne 5 -or $v.writer_ends.Count -ne 5 -or
       $v.writer_begins[0] -ne 1 -or $v.writer_begins[1] -lt 480 -or $v.writer_begins[2] -ne 0 -or
       $v.writer_begins[3] -ne 0 -or $v.writer_begins[4] -ne 0) { throw 'Held reload prelude shadow or provenance did not qualify.' }
    foreach($i in 0..4) {
     if($v.reasons[$i] -ne 0 -or $v.writer_begins[$i] -ne $v.writer_ends[$i]) { throw 'Held reload prelude writer balance rejected.' }
    }
    if($pub.root_configured -ne $true -or $pub.confirm -ne $true -or $pub.owned.Count -ne 2 -or
       $pub.owned[0] -ne 48 -or $pub.owned[1] -ne 48 -or $pub.references.Count -ne 2 -or
       $pub.references[0] -ne 192 -or $pub.references[1] -ne 192 -or $pub.duplicate -ne 0 -or
       $pub.failed -ne 0 -or $pub.malformed -ne 0 -or $pub.other_published -lt 0 -or $pub.other_failed -ne 0) {
      throw 'Held reload prelude texture publication did not qualify.'
    }
    $birth=$app.StartTime.ToUniversalTime().ToFileTimeUtc()
    if($birth -le 0 -or $app.HasExited -or (Test-Path -LiteralPath $reloadReceipt) -or
       ![DtdPublicWindow]::PostOwnedTextureRestore($hwnd,$pidValue,$tid)) {
      throw 'Held owned stock Restore textures command could not post.'
    }
    # No repeat. Poll only the fresh dedicated native sidecar after posting actual stock command.
    $reloadClock=[Diagnostics.Stopwatch]::StartNew()
    $reload=$null
    do {
     if($app.HasExited -or $app.StartTime.ToUniversalTime().ToFileTimeUtc() -ne $birth -or
        [DtdPublicWindow]::FindEditor($pidValue) -ne $hwnd) { throw 'Held reload lost owned editor.' }
     if(Test-Path -LiteralPath $reloadReceipt) {
      $item=Get-Item -LiteralPath $reloadReceipt -Force
      if($item -isnot [IO.FileInfo] -or $item.LinkType -or $item.Length -gt 8192) { throw 'Held reload sidecar file is not bounded and owned.' }
      try {
       $rf=[IO.File]::Open($item.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
       try {
        if($rf.Length -lt 1 -or $rf.Length -gt 8192){throw 'Held closed reload sidecar size rejected.'}
        $rr=[IO.StreamReader]::new($rf)
        try { $reload=$rr.ReadToEnd() | ConvertFrom-Json -ErrorAction Stop }
        finally { $rr.Dispose() }
       } finally { $rf.Dispose() }
      } catch [System.IO.IOException] {}
      if($null -ne $reload){break}
     }
     Start-Sleep -Milliseconds 100
    } while($reloadClock.Elapsed.TotalSeconds -lt 15)
    if($null -eq $reload -or $reload.schema -ne 1 -or $reload.complete -ne $true -or
       $reload.qualified -ne $true -or $reload.pid -ne $pidValue -or $reload.tid -ne $tid -or
       $reload.calls -ne 1 -or $reload.released.Count -ne 2 -or $reload.recreated.Count -ne 2 -or
       $reload.released[0] -ne 48 -or $reload.released[1] -ne 48 -or
       $reload.recreated[0] -ne 48 -or $reload.recreated[1] -ne 48 -or $reload.duplicate -ne 0 -or
       $reload.failed -ne 0 -or $reload.other -lt 0 -or $reload.epoch_advance -ne 2 -or
       $reload.balanced -ne $true -or $reload.after_stock_draw -ne $true -or $reload.hint_consulted -ne $false -or
       [DtdPublicWindow]::EditorThread($hwnd,$pidValue) -ne $tid -or
       [DtdPublicWindow]::TextureSelfShadowState($hwnd,$pidValue) -cne 'off') {
      throw 'Held reload native lifetime receipt did not qualify.'
    }
    [ordered]@{status='owned_stock_restore_textures_lifetime';released_own_main=48;released_own_toon=48;
      recreated_own_main=48;recreated_own_toon=48;epoch_advance=2;after_stock_draw=$true;hint_consulted=$false;
      scope='Stock menu reload in same owned process after 16 closed stock-only shadow draws; no reset, reuse, timing or raster equivalence claim.'} |
      ConvertTo-Json -Depth 4 -Compress | Write-Host
   }
   @{pid=$pidValue;tid=$tid;birth=$app.StartTime.ToUniversalTime().ToFileTimeUtc();green=$hits;normal_effects_off=$true} |
    ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $poseDir.FullName 'texture-ui.json') -Encoding utf8
   return
 }
 if ($CpuGrid -and $env:DTD_VMD_PACKED_BOUNDARY_TAPE -ceq '1') {
   if (!$ResidualScout -or !$PmxCpuOnly -or !$PoseDirectory -or $VerifyPmxMarker -or $OneWorkerControl -or
       (Get-FileHash -LiteralPath $model -Algorithm SHA256).Hash.ToLowerInvariant() -cne '3a1063587d5061e97f1d2d31e930da8ab777f798b14e07947f26e9b1d6a9048d' -or
       $env:DTD_VMD_PACKED_BOUNDARY_OUTPUT -cne (Join-Path $poseDir.FullName 'vmd-boundary.bin') -or
       $env:DTD_VMD_TAPE -ceq '1' -or $env:DTD_VMD_TAIL_HINT -ceq '1' -or $env:DTD_VMD_PACKED_TAPE -ceq '1') {
       throw 'Owned boundary VMD requires dedicated sources and stock tail mode.'
   }
   . (Join-Path $PSScriptRoot 'Import-DtdOwnedVmdBoundary.ps1')
   $vmdWitness=Import-DtdOwnedVmdOnly -Editor $app -Window $hwnd -Motion $CpuMotion
   $poseWindow=@{pid=$vmdWitness.pid;window_tid=$vmdWitness.ui_tid;process_created_100ns=$vmdWitness.process_created_100ns;vmd_import=$vmdWitness}
   return
 }
 if ($CpuGrid -and $env:DTD_VMD_TAPE -ceq '1') {
   if (!$ResidualScout -or !$PmxCpuOnly -or !$PoseDirectory -or $VerifyPmxMarker -or $OneWorkerControl -or
       (Get-FileHash -LiteralPath $model -Algorithm SHA256).Hash.ToLowerInvariant() -cne '2abdae8d082cad899a7fd8fa959fd468313a498563c781ccfc5f41bd45ca590f' -or
       $env:DTD_VMD_TAPE_OUTPUT -cne (Join-Path $poseDir.FullName 'vmd-load.bin')) {
       throw 'Owned VMD probe requires exact dedicated model and paths.'
   }
   . (Join-Path $PSScriptRoot 'Import-DtdOwnedVmdOnly.ps1')
   $vmdWitness=Import-DtdOwnedVmdOnly -Editor $app -Window $hwnd -Motion $CpuMotion
   $poseWindow=@{pid=$vmdWitness.pid;window_tid=$vmdWitness.ui_tid;process_created_100ns=$vmdWitness.process_created_100ns;vmd_import=$vmdWitness}
   return
 }
 if ($CpuGrid) {
   if ($VerifyPmxMarker) {
    $markerClock=[Diagnostics.Stopwatch]::StartNew()
    $closed=$false
    do {
     if ($app.HasExited) { throw 'Diagnostic editor exited before the marker.' }
     if (Test-Path -LiteralPath $pmxMarkerPath -PathType Leaf) {
      try {
       $stream=[IO.File]::Open($pmxMarkerPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
       $stream.Dispose()
       $closed=$true
       break
      } catch {
       $base=$_.Exception.GetBaseException()
       if ($base -isnot [IO.IOException] -or ($base.HResult -band 0xffff) -notin 2,3,32) { throw }
      }
     }
     Start-Sleep -Milliseconds 80
    } while ($markerClock.Elapsed.TotalSeconds -lt 4)
    if (!$closed) { throw 'Diagnostic PMX marker missing before timing.' }
    $wantOne=if ($OneWorkerControl) { 'true' } else { 'false' }
    $rowText=python (Join-Path $PSScriptRoot 'verify_pmx_marker.py') $pmxMarkerPath $app.Id $PmxLocalMode $wantOne
    if ($LASTEXITCODE -ne 0) { throw 'Invalid diagnostic PMX marker; no measured score.' }
    $verifiedMarker=$rowText | ConvertFrom-Json -ErrorAction Stop
    $row=$verifiedMarker.marker
    $uiTid=[DtdPublicWindow]::EditorThread($hwnd,[uint32]$app.Id)
    if ($row.thread -ne $uiTid) { throw 'PMX marker UI thread mismatch.' }
    if ((Get-FileHash -LiteralPath $CpuMotion -Algorithm SHA256).Hash -cne $PmxIdentity['shared-loop.vmd']) { throw 'Pinned VMD changed before playback.' }
    Write-Host ("PMX timing gate, initial dispatch only: "+($row | ConvertTo-Json -Compress))
    Start-Sleep -Seconds 1
   }
   . (Join-Path $PSScriptRoot 'Invoke-PublicDtdCpuAba.ps1')
   $traceMarks=@()
   $moduleStart=@{}; $moduleEnd=@{}
   if ($traceOwn) {
    try { $moduleStart=Read-DtdModules $app } catch { Write-Host 'Trace: opening module snapshot unavailable.' }
    $traceMarks+=Add-DtdTraceMark $traceState 1
    Start-Sleep -Milliseconds 200
    $traceMarks+=Add-DtdTraceMark $traceState 2
   }
   $wallBefore=Get-DtdWallClockBracket
   try { $windows=@(Invoke-PublicDtdCpuAba -Editor $app -Window $hwnd -Motion $CpuMotion) }
   catch {
    $app.Refresh()
    if ($app.HasExited) {
     Write-OwnedEditorCrashSummary -ProcessId $app.Id -NotBefore $startedAt -Executable $exe -ExitCode $app.ExitCode
     throw "Editor process exited during the CPU case (exit $($app.ExitCode))."
    }
    [DtdPublicWindow]::WriteStartupDialogDiagnostic([uint32]$app.Id,'cpu-case')
    throw
   }
   $wallAfter=Get-DtdWallClockBracket
   if ($presentOwn) {
    $result=Invoke-DtdWpt 'logman.exe' @('stop',$presentName,'-ets')
    $presentOwn=$false
    if ($result.Code -eq 0 -and (Test-Path -LiteralPath $presentFile -PathType Leaf)) {
     try { Write-DtdPresentSummary $presentFile $wallBefore $wallAfter $windows }
     catch { Write-Host 'D3D9 timing: local ETW export unsupported.' }
    } else { Write-Host 'D3D9 timing: owned session stop failed or incomplete.' }
   }
   if ($traceOwn) {
    $traceMarks+=Add-DtdTraceMark $traceState 3
    Start-Sleep -Milliseconds 200
    $traceMarks+=Add-DtdTraceMark $traceState 4
    try { $moduleEnd=Read-DtdModules $app } catch { Write-Host 'Trace: closing module snapshot unavailable.' }
    $stop=Invoke-DtdWpt $traceState.Tool @('-stop','NT Kernel Logger','-d',(Join-Path $traceState.Dir 'cpu.etl'))
    $traceOwn=$false
    if ($stop.Code -eq 0) {
     try { Write-DtdStoppedTrace $traceState @($traceMarks | Where-Object { $null -ne $_ }) $windows $moduleStart $moduleEnd }
     catch { Write-Host 'Trace: analysis unsupported or counters unavailable.' }
    } else { Write-Host 'Trace: owned session stop/merge failed.' }
   }
   if ($windows.Count -ne 3) { throw 'Incomplete A/B/A Windows measurement.' }
   if ($ResidualScout) {
    if (($windows.label -join '|') -cne 'ray-off-play-a|ray-off-stopped|ray-off-play-b') { throw 'Residual phase order invalid.' }
    foreach ($row in $windows) {
     if ($row.process_created_100ns -ne $app.StartTime.ToFileTimeUtc() -or $row.pid -ne $app.Id -or $row.window_tid -ne [DtdPublicWindow]::EditorThread($hwnd,[uint32]$app.Id)) { throw 'Residual phase identity drifted.' }
    }
    $poseWindow=@{}
    foreach ($k in $windows[1].Keys) { $poseWindow[$k]=$windows[1][$k] }
    $poseWindow['residual_windows']=@($windows)
   }
   $records=foreach ($phase in $windows) {
     $record=Join-Path $root ($phase.label+'.json')
     $phase | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $record -Encoding utf8 -ErrorAction Stop
     $record
   }
   try { python (Join-Path $PSScriptRoot 'public_cpu_summary.py') @records }
   finally { foreach ($record in $records) { Remove-Item -LiteralPath $record -Force } }
   if ($VerifyPmxMarker) {
    $PmxEvidenceBus[$PmxCaseIndex]=[ordered]@{
     case=$PmxCaseIndex; pid=$app.Id; thread=$uiTid;
     birth=$app.StartTime.ToUniversalTime().ToFileTimeUtc();
     sha256=$verifiedMarker.sha256; raw_b64=$verifiedMarker.raw_b64
    }
   }
 }
} finally {
 try {
  try {
   if ($presentOwn) { $null=Invoke-DtdWpt 'logman.exe' @('stop',$presentName,'-ets') }
  } finally {
   if ($traceOwn) { $null=Invoke-DtdWpt $traceState.Tool @('-stop','NT Kernel Logger','-d',(Join-Path $traceState.Dir 'cpu.etl')) }
  }
 } finally {
  try {
   if ($PoseDirectory -and $poseWindow) {
    try { Finish-OwnedPoseChild -Process $app -Editor $hwnd -Window $poseWindow }
    finally {
     # Timeout/crash cleanup is never accepted as a diagnostic capture.
     if (!$app.HasExited) { $app.Kill(); $null=$app.WaitForExit(3000) }
    }
   } elseif ($app -and !$app.HasExited) {
    $null=$app.CloseMainWindow()
    if (!$app.WaitForExit(2000)) {
     Stop-Process -Id $app.Id -Force
     if (!$app.WaitForExit(3000)) { throw 'Owned diagnostic editor did not exit.' }
    }
   }
  } finally {
   if ($traceState) { Remove-Item -LiteralPath $traceState.Dir -Recurse -Force -ErrorAction SilentlyContinue }
   if ($pmxMarkerDir -and (!$app -or $app.HasExited)) {
    Remove-Item -LiteralPath $pmxMarkerDir -Recurse -Force -ErrorAction SilentlyContinue
   }
  }
 }
}

