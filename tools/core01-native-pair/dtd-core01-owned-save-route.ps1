#requires -Version 5.1
# CORE01 route driver. Dot-source only in the authorized disposable native runner.
# No SendKeys, foreground edits, or ambient desktop interaction.
Set-StrictMode -Version Latest
if (-not ('Core01OwnedNative' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Collections.Generic;
public static class Core01OwnedNative {
 delegate bool E(IntPtr h, IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumWindows(E cb,IntPtr l);
 [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h,E cb,IntPtr l);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h,uint c);
 [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr h,int n);
 [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32.dll")] static extern uint GetMenuState(IntPtr m,uint id,uint f);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] static extern IntPtr Set(IntPtr h,uint m,IntPtr w,string s,uint f,uint n,out UIntPtr r);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] static extern IntPtr Read(IntPtr h,uint m,UIntPtr w,[Out] StringBuilder s,uint f,uint n,out UIntPtr r);
 [DllImport("user32.dll",EntryPoint="PostMessageW")] static extern bool Post(IntPtr h,uint m,IntPtr w,IntPtr l);
 static bool Same(IntPtr h,uint p,uint t) { uint q; return h!=IntPtr.Zero && GetWindowThreadProcessId(h,out q)==t && t!=0 && p==q; }
 static string Cls(IntPtr h) { var s=new StringBuilder(96); GetClassName(h,s,s.Capacity); return s.ToString(); }
 public static string Caption(IntPtr h) { var s=new StringBuilder(512); GetWindowText(h,s,s.Capacity); return s.ToString(); }
 public static uint Thread(IntPtr h,uint p) { uint q; uint t=GetWindowThreadProcessId(h,out q); return p==q && Cls(h)=="Polygon Movie Maker" && IsWindowVisible(h) ? t : 0; }
 public static bool Command(IntPtr h,uint p,uint t,uint id) {
  if ((id!=205 && id!=207 && id!=208) || Thread(h,p)!=t || !IsWindowEnabled(h)) return false;
  uint state=GetMenuState(GetMenu(h),id,0);
  return state!=uint.MaxValue && (state&3)==0 && Post(h,0x111,(IntPtr)id,IntPtr.Zero);
 }
 public static IntPtr Dialog(IntPtr editor,IntPtr parent,uint p,uint t,string title) {
  if(Thread(editor,p)!=t || !Same(parent,p,t)) return IntPtr.Zero;
  var hits=new List<IntPtr>();
  EnumWindows((h,l)=>{if(Same(h,p,t) && IsWindowVisible(h) && GetWindow(h,4)==parent && Cls(h)=="#32770" && Caption(h)==title) hits.Add(h);return true;},IntPtr.Zero);
  return hits.Count==1?hits[0]:IntPtr.Zero;
 }
 public static bool StaticEquals(IntPtr dlg,uint p,uint t,string expected) {
  int hits=0;
  EnumChildWindows(dlg,(h,l)=>{if(Same(h,p,t) && Cls(h)=="Static"){
    var s=new StringBuilder(256);UIntPtr n;
    if(Read(h,13,(UIntPtr)(uint)s.Capacity,s,0x22,250,out n)!=IntPtr.Zero &&
       s.ToString().Trim().Replace("\r\n","\n")==expected) ++hits;
  }return true;},IntPtr.Zero);
  return hits==1;
 }
 public static bool StaticSaveError(IntPtr dlg,uint p,uint t) {
  int hits=0;
  EnumChildWindows(dlg,(h,l)=>{if(Same(h,p,t) && Cls(h)=="Static"){
    var s=new StringBuilder(256);UIntPtr n;
    if(Read(h,13,(UIntPtr)(uint)s.Capacity,s,0x22,250,out n)!=IntPtr.Zero &&
       System.Text.RegularExpressions.Regex.IsMatch(s.ToString().Trim(),@"\ACannot save file:[0-9]+\z")) ++hits;
  }return true;},IntPtr.Zero);
  return hits==1;
 }
 public static bool Press(IntPtr e,IntPtr parent,IntPtr dlg,uint p,uint t,string title,int id) {
  if(dlg==IntPtr.Zero || Dialog(e,parent,p,t,title)!=dlg) return false;
  var b=GetDlgItem(dlg,id);
  return Same(b,p,t) && IsWindowVisible(b) && IsWindowEnabled(b) && Post(dlg,0x111,(IntPtr)id,b);
 }
 private static IntPtr FilenameControl(IntPtr dlg,uint p,uint t,out int namedCount,out int visibleCount) {
  var named=new List<IntPtr>(); var eligible=new List<IntPtr>();
  EnumChildWindows(dlg,(h,l)=>{if(Same(h,p,t)&&Cls(h)=="Edit"&&IsWindowVisible(h)&&IsWindowEnabled(h)){
    eligible.Add(h);
    if(GetDlgCtrlID(h)==0x480) {named.Add(h);return true;}
    for(var q=GetParent(h);q!=IntPtr.Zero&&q!=dlg;q=GetParent(q)){
      if(GetDlgCtrlID(q)==0x47c) {named.Add(h);break;}
    }
  }return true;},IntPtr.Zero);
  namedCount=named.Count;visibleCount=eligible.Count;
  // Same selection contract as the previously accepted owned PMX/VMD chooser:
  // one explicit classic/Explorer control; else no label and exactly one eligible edit.
  if(named.Count==1) return named[0];
  if(named.Count==0 && eligible.Count==1) return eligible[0];
  return IntPtr.Zero;
 }
 public static string FilenameCounts(IntPtr dlg,uint p,uint t) {
  if(!Same(dlg,p,t))return "unknown";
  int named,eligible; FilenameControl(dlg,p,t,out named,out eligible);
  return "named="+Math.Min(named,32)+" eligible="+Math.Min(eligible,32);
 }
 public static bool HasFilename(IntPtr dlg,uint p,uint t) {
  if(!Same(dlg,p,t))return false;
  int named,eligible; return FilenameControl(dlg,p,t,out named,out eligible)!=IntPtr.Zero;
 }
 public static bool Filename(IntPtr e,IntPtr dlg,uint p,uint t,string title,string path) {
  if(dlg==IntPtr.Zero || Dialog(e,e,p,t,title)!=dlg) return false;
  int named,eligible; var edit=FilenameControl(dlg,p,t,out named,out eligible);
  if(edit==IntPtr.Zero)return false;
  UIntPtr n;
  if(Set(edit,12,IntPtr.Zero,path,0x22,1200,out n)==IntPtr.Zero || n==UIntPtr.Zero) return false;
  var echoed=new StringBuilder(path.Length+2);
  return Read(edit,13,(UIntPtr)(uint)echoed.Capacity,echoed,0x22,1200,out n)!=IntPtr.Zero &&
         n.ToUInt64()==(ulong)path.Length && String.Equals(echoed.ToString(),path,StringComparison.Ordinal);
 }
}
'@
}
function Wait-Core01 {
    param($Ctx,[scriptblock]$Check,[int]$Milliseconds=6000)
    $timer=[Diagnostics.Stopwatch]::StartNew()
    while ($timer.ElapsedMilliseconds -lt $Milliseconds) {
        $Ctx.Process.Refresh()
        if ($Ctx.Process.HasExited -or $Ctx.Process.StartTime.ToUniversalTime().Ticks -ne $Ctx.Generation -or
            [Core01OwnedNative]::Thread($Ctx.Editor,$Ctx.Pid) -ne $Ctx.Tid) { throw 'owned-editor-identity' }
        $v=& $Check
        if ($null -ne $v -and $v) { return $v }
        Start-Sleep -Milliseconds 50
    }
    throw 'bounded-native-timeout'
}
function Open-Core01SavePicker {
    param($Ctx)
    if (-not [Core01OwnedNative]::Command($Ctx.Editor,$Ctx.Pid,$Ctx.Tid,208)) { throw 'saveas-menu-command' }
    return Wait-Core01 $Ctx {
        $h=[Core01OwnedNative]::Dialog($Ctx.Editor,$Ctx.Editor,$Ctx.Pid,$Ctx.Tid,'save file')
        if ($h -ne [IntPtr]::Zero -and [Core01OwnedNative]::HasFilename($h,$Ctx.Pid,$Ctx.Tid)) {$h}
    }
}
function Close-Core01Picker {
    param($Ctx,[IntPtr]$Dialog,[ValidateSet(1,2)][int]$Id)
    if (-not [Core01OwnedNative]::Press($Ctx.Editor,$Ctx.Editor,$Dialog,$Ctx.Pid,$Ctx.Tid,'save file',$Id)) { throw 'owned-picker-action' }
}
function Invoke-Core01SaveB {
    param($Ctx,[string]$B,[switch]$ExpectInstallFailure)
    $picker=Open-Core01SavePicker $Ctx
    if (-not [Core01OwnedNative]::Filename($Ctx.Editor,$picker,$Ctx.Pid,$Ctx.Tid,'save file',$B)) { throw 'picker-filename-readback' }
    Close-Core01Picker $Ctx $picker 1
    # Real OFN_OVERWRITEPROMPT: require exact owner, title, and body/name from
    # the vetted OS-language runner adapter; ambiguous ownership is unavailable.
    & $Ctx.ConfirmOwnedOverwrite $Ctx $picker $B
    if ($ExpectInstallFailure) {
        $errorBox=Wait-Core01 $Ctx {
            $h=[Core01OwnedNative]::Dialog($Ctx.Editor,$Ctx.Editor,$Ctx.Pid,$Ctx.Tid,'save file')
            if ($h -ne [IntPtr]::Zero -and [Core01OwnedNative]::StaticSaveError($h,$Ctx.Pid,$Ctx.Tid)) {$h}
        }
        if (-not [Core01OwnedNative]::Press($Ctx.Editor,$Ctx.Editor,$errorBox,$Ctx.Pid,$Ctx.Tid,'save file',1)) {
            throw 'owned-save-failure-dialog'
        }
    } else {
        $null=Wait-Core01 $Ctx { [Core01OwnedNative]::Caption($Ctx.Editor) -ceq ('MikuDanceStudio ['+$B+']') }
    }
}
function Confirm-Core01Dirty {
    param($Ctx)
    if (-not [Core01OwnedNative]::Command($Ctx.Editor,$Ctx.Pid,$Ctx.Tid,205)) {throw 'open-menu-command'}
    $dialog=Wait-Core01 $Ctx {
        $h=[Core01OwnedNative]::Dialog($Ctx.Editor,$Ctx.Editor,$Ctx.Pid,$Ctx.Tid,'open file data')
        if ($h -ne [IntPtr]::Zero -and [Core01OwnedNative]::StaticEquals($h,$Ctx.Pid,$Ctx.Tid,"There is a change point not preserved.`n`nAre you OK?")) {$h}
    }
    if (-not [Core01OwnedNative]::Press($Ctx.Editor,$Ctx.Editor,$dialog,$Ctx.Pid,$Ctx.Tid,'open file data',2)) {throw 'owned-dirty-cancel'}
    $null=Wait-Core01 $Ctx { [Core01OwnedNative]::Dialog($Ctx.Editor,$Ctx.Editor,$Ctx.Pid,$Ctx.Tid,'open file data') -eq [IntPtr]::Zero }
}

function Confirm-Core01Clean {
    param($Ctx)
    if (-not [Core01OwnedNative]::Command($Ctx.Editor,$Ctx.Pid,$Ctx.Tid,205)) {throw 'clean-open-menu-command'}
    $dialog=Wait-Core01 $Ctx {
        $h=[Core01OwnedNative]::Dialog($Ctx.Editor,$Ctx.Editor,$Ctx.Pid,$Ctx.Tid,'open file data')
        if ($h -ne [IntPtr]::Zero) {
            if ([Core01OwnedNative]::StaticEquals($h,$Ctx.Pid,$Ctx.Tid,"There is a change point not preserved.`n`nAre you OK?")) {throw 'successful-save-still-dirty'}
            if ([Core01OwnedNative]::HasFilename($h,$Ctx.Pid,$Ctx.Tid)) {$h}
        }
    }
    if (-not [Core01OwnedNative]::Press($Ctx.Editor,$Ctx.Editor,$dialog,$Ctx.Pid,$Ctx.Tid,'open file data',2)) {throw 'owned-clean-cancel'}
    $null=Wait-Core01 $Ctx { [Core01OwnedNative]::Dialog($Ctx.Editor,$Ctx.Editor,$Ctx.Pid,$Ctx.Tid,'open file data') -eq [IntPtr]::Zero }
}
function Confirm-Core01OwnedOverwrite {
    param($Ctx,[IntPtr]$Picker,[string]$Path,[string]$ExpectedTitle,[string]$ExpectedBody)
    # Pinned English OS observation; no default regex/title guessing.
    if ([IO.Path]::GetFileName($Path) -cne 'B.pmm' -or [string]::IsNullOrWhiteSpace($ExpectedTitle) -or
        -not $ExpectedBody.Contains('B.pmm')) {throw 'overwrite-expected-witness'}
    $dialog=Wait-Core01 $Ctx {
        $h=[Core01OwnedNative]::Dialog($Ctx.Editor,$Picker,$Ctx.Pid,$Ctx.Tid,$ExpectedTitle)
        if ($h -ne [IntPtr]::Zero -and [Core01OwnedNative]::StaticEquals($h,$Ctx.Pid,$Ctx.Tid,$ExpectedBody)) {$h}
    }
    if (-not [Core01OwnedNative]::Press($Ctx.Editor,$Picker,$dialog,$Ctx.Pid,$Ctx.Tid,$ExpectedTitle,6)) {
        throw 'owned-overwrite-not-confirmed'
    }
}
