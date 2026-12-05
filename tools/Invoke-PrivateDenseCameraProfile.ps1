# Existing public hosted owned-editor harness must launch each fresh child with
# DTD_OWNED_CAMERA_IMPORT_TAPE pointing to its private RUNNER_TEMP case file.
# Call this while initial fixture is still open; ordinary harness owns close.
function Invoke-PrivateDenseCameraProfile {
 [CmdletBinding()]
 param([Parameter(Mandatory)][Diagnostics.Process]$Editor,
       [Parameter(Mandatory)][IntPtr]$Window,
       [Parameter(Mandatory)][string]$Motion,
       [Parameter(Mandatory)][string]$Tape)
 if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) {
     throw 'Private camera profile requires disposable hosted Windows.'
 }
 $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
 $motionFile=Get-Item -LiteralPath $Motion
 $sealedPath=[IO.Path]::GetFullPath($Tape)
 $sealedParent=Get-Item -LiteralPath (Split-Path -Parent $sealedPath)
 if ($motionFile -isnot [IO.FileInfo] -or $motionFile.LinkType -or
     !$motionFile.FullName.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -or
     $sealedParent -isnot [IO.DirectoryInfo] -or $sealedParent.LinkType -or
     !$sealedPath.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -or
     (Split-Path -Leaf $sealedPath) -cne 'camera-import.json' -or (Test-Path -LiteralPath $sealedPath)) {
     throw 'Private camera profile runner file scope.'
 }
 $pin=@{
   'camera-8000-asc.vmd'='CD0819CD82295CBD30216C5D1867BF996C1CC0C6301B96A35FCADB2F584EDCF9';
   'camera-8000-desc.vmd'='698D526BA461A23F2F6131240D0D83E22BD23036A3AD8C62E24B63DC0F18880C'
 }
 if (!$pin.ContainsKey($motionFile.Name) -or (Get-FileHash -LiteralPath $motionFile.FullName -Algorithm SHA256).Hash -cne $pin[$motionFile.Name]) {
     throw 'Private camera profile motion is not the pinned dense pair.'
 }
 if (!('DtdOwnedCameraLoad' -as [type])) {
 Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class DtdOwnedCameraLoad {
    delegate bool EnumProc(IntPtr w,IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc fn,IntPtr p);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w,out uint p);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr w,uint cmd);
    [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr w,int id);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
    [DllImport("user32.dll")] static extern IntPtr GetMenu(IntPtr w);
    [DllImport("user32.dll")] static extern uint GetMenuState(IntPtr w,uint id,uint flags);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr p,IntPtr after,string cls,string title);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr w);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr w,StringBuilder s,int n);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr w,StringBuilder s,int n);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr w,uint msg,IntPtr wp,IntPtr lp);
    [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW")] static extern IntPtr Send(IntPtr w,uint msg,IntPtr wp,IntPtr lp,uint f,uint t,out IntPtr result);
    [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] static extern IntPtr SetText(IntPtr w,uint msg,IntPtr wp,string lp,uint f,uint t,out IntPtr result);
    [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] static extern IntPtr ReadText(IntPtr w,uint msg,IntPtr wp,StringBuilder lp,uint f,uint t,out IntPtr result);
    static long Command(IntPtr w,uint msg,IntPtr arg) {
        if(w==IntPtr.Zero||Send(w,msg,arg,IntPtr.Zero,0x22,1500,out IntPtr r)==IntPtr.Zero)
            throw new InvalidOperationException("Owned camera control timed out.");
        return r.ToInt64();
    }
    static uint Owner(IntPtr w,uint pid) {
        var tid=GetWindowThreadProcessId(w,out uint p);
        if(tid==0||p!=pid)throw new InvalidOperationException("Owned camera window changed.");
        return tid;
    }
    public static uint Editor(IntPtr w,uint pid) {
        var tid=Owner(w,pid);
        var cls=new StringBuilder(80);
        GetClassName(w,cls,cls.Capacity);
        if(!IsWindowVisible(w)||!IsWindowEnabled(w)||cls.ToString()!="Polygon Movie Maker")
            throw new InvalidOperationException("Expected live owned editor.");
        return tid;
    }
    static IntPtr Control(IntPtr w,int id,uint pid) {
        IntPtr c=GetDlgItem(w,id);Owner(c,pid);return c;
    }
    static string Read(IntPtr c,int max) {
        var s=new StringBuilder(max);
        if(ReadText(c,13,new IntPtr(max),s,0x22,1500,out IntPtr n)==IntPtr.Zero||
           n.ToInt64()!=s.Length||s.Length>=max-1)
            throw new InvalidOperationException("Owned camera control readback failed.");
        return s.ToString();
    }
    public static void SelectCamera(IntPtr w,uint pid) {
        Editor(w,pid);
        var combo=Control(w,436,pid);
        if(Command(combo,0x147,IntPtr.Zero)!=0) {
            if(Command(combo,0x14e,IntPtr.Zero)!=0||!PostMessage(w,0x111,new IntPtr((1<<16)|436),combo))
                throw new InvalidOperationException("Could not select camera/light combo row.");
        }
    }
    public static bool Ready(IntPtr w,uint pid) {
        Editor(w,pid);
        var menu=GetMenu(w);
        uint normal=menu==IntPtr.Zero?UInt32.MaxValue:GetMenuState(menu,299,0);
        return normal!=UInt32.MaxValue&&(normal&8u)==0&&
               Command(Control(w,436,pid),0x147,IntPtr.Zero)==0 &&
               Command(Control(w,408,pid),0xf0,IntPtr.Zero)==0 &&
               Read(Control(w,554,pid),32).Trim()=="0";
    }
    public static void Open(IntPtr w,uint pid) {
        if(!Ready(w,pid)||!PostMessage(w,0x111,new IntPtr(209),IntPtr.Zero))
            throw new InvalidOperationException("Owned camera motion picker not allowed.");
    }
    public static IntPtr Picker(IntPtr w,uint pid) {
        IntPtr chosen=IntPtr.Zero;int count=0;
        EnumWindows((h,ignore)=>{
            GetWindowThreadProcessId(h,out uint p);
            if(p!=pid||!IsWindowVisible(h)||GetWindow(h,4)!=w)return true;
            var cls=new StringBuilder(32);var title=new StringBuilder(128);
            GetClassName(h,cls,cls.Capacity);GetWindowText(h,title,title.Capacity);
            if(cls.ToString()=="#32770"&&(title.ToString()=="load motion data"||
              title.ToString()=="\u30E2\u30FC\u30B7\u30E7\u30F3\u30C7\u30FC\u30BF\u8AAD\u8FBC")) {
                chosen=h;++count;
            }
            return true;
        },IntPtr.Zero);
        if(count>1)throw new InvalidOperationException("Multiple owned camera motion pickers.");
        return chosen;
    }
    public static void Submit(IntPtr editor,IntPtr picker,uint pid,string path) {
        if(Picker(editor,pid)!=picker)throw new InvalidOperationException("Camera motion picker changed.");
        var edit=GetDlgItem(picker,0x480);
        if(edit==IntPtr.Zero) {
            var combo=Control(picker,0x47c,pid);
            edit=FindWindowEx(combo,IntPtr.Zero,"Edit",null);
        }
        Owner(edit,pid);var ok=Control(picker,1,pid);
        if(SetText(edit,12,IntPtr.Zero,path,0x22,1500,out IntPtr done)==IntPtr.Zero||done==IntPtr.Zero||
           Read(edit,512)!=path||!IsWindowEnabled(ok)||Picker(editor,pid)!=picker||
           !PostMessage(picker,0x111,new IntPtr(1),ok))
            throw new InvalidOperationException("Owned camera filename could not be confirmed.");
    }
}
'@
 }
 if (!('DtdCpuWindow' -as [type])) { $null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdCpuWindow.owned-vmd.cs') }
 $Editor.Refresh()
 if ($Editor.HasExited -or $Editor.ProcessName -cne 'MikuDanceStudio') { throw 'Camera profile editor identity unavailable.' }
 $pidNumber=[uint32]$Editor.Id
 $birth=$Editor.StartTime.ToFileTimeUtc()
 $tid=[DtdOwnedCameraLoad]::Editor($Window,$pidNumber)
 [DtdOwnedCameraLoad]::SelectCamera($Window,$pidNumber)
 $clock=[Diagnostics.Stopwatch]::StartNew()
 do {
   Start-Sleep -Milliseconds 100
   $ready=[DtdOwnedCameraLoad]::Ready($Window,$pidNumber)
 } until ($ready -or $clock.Elapsed.TotalSeconds -ge 5)
 if (!$ready) { throw 'Camera profile did not establish paused frame zero.' }
 [DtdCpuWindow]::OpenMotionPicker($Window)
 $clock.Restart()
 do {
   Start-Sleep -Milliseconds 100
   $picker=[DtdCpuWindow]::FindMotionPicker($Window,$pidNumber)
 } until ($picker -or $clock.Elapsed.TotalSeconds -ge 10)
 if (!$picker) { throw 'Owned camera motion picker unavailable.' }
 [DtdCpuWindow]::SubmitMotionPicker($Window,$pidNumber,$picker,$motionFile.FullName)
 $clock.Restart()
 do {
   Start-Sleep -Milliseconds 250
   $Editor.Refresh()
   if ($Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $birth) { throw 'Camera profile editor generation changed.' }
   $f=Get-Item -LiteralPath $sealedPath -ErrorAction SilentlyContinue
   $sealed=$f -is [IO.FileInfo] -and !$f.LinkType -and $f.Length -gt 0 -and $f.Length -lt 8192
 } until ($sealed -or $clock.Elapsed.TotalSeconds -ge 120)
 if (!$sealed -or [DtdOwnedCameraLoad]::Editor($Window,$pidNumber) -ne $tid -or
     ![DtdOwnedCameraLoad]::Ready($Window,$pidNumber) -or
     (Get-FileHash -LiteralPath $motionFile.FullName -Algorithm SHA256).Hash -cne $pin[$motionFile.Name]) {
     throw 'Owned camera profile post-load proof not established.'
 }
 python "$PSScriptRoot/read_owned_camera_import.py" $sealedPath $motionFile.FullName $pidNumber $tid
 if ($LASTEXITCODE -ne 0) { throw 'Camera profile reducer rejected ownership or evidence.' }
}
