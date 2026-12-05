using System;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
public static class DtdOwnedPmdUi {
 [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h,out uint owner);
 [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr h,uint cmd);
 [DllImport("user32.dll")] private static extern IntPtr GetDlgItem(IntPtr h,int id);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW")] private static extern IntPtr Num(IntPtr h,uint msg,IntPtr w,IntPtr l,uint f,uint ms,out IntPtr r);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] private static extern IntPtr OutText(IntPtr h,uint msg,IntPtr w,[Out]StringBuilder l,uint f,uint ms,out IntPtr r);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] private static extern IntPtr InText(IntPtr h,uint msg,IntPtr w,string l,uint f,uint ms,out IntPtr r);
 public static void Verify(IntPtr editor,uint pid,uint tid) {
    uint actual;
    if(editor==IntPtr.Zero||GetWindowThreadProcessId(editor,out actual)!=tid||actual!=pid||
       !IsWindowVisible(editor)||!IsWindowEnabled(editor)||GetForegroundWindow()!=editor)
       throw new InvalidOperationException("Original foreground editor unavailable.");
 }
 public static bool EditorForeground(IntPtr editor) { return GetForegroundWindow()==editor; }
 public static bool PickerForeground(IntPtr dialog,IntPtr editor,uint pid) {
    uint actual;
    return dialog!=IntPtr.Zero&&GetWindowThreadProcessId(dialog,out actual)!=0&&actual==pid&&
       GetForegroundWindow()==dialog&&IsWindowVisible(dialog)&&GetWindow(dialog,4)==editor;
 }
 private static IntPtr Msg(IntPtr h,uint m,int w,IntPtr l) {
    IntPtr r;
    if(h==IntPtr.Zero||Num(h,m,new IntPtr(w),l,0x22,1400,out r)==IntPtr.Zero)
      throw new InvalidOperationException("Owned control did not respond.");
    return r;
 }
 private static string Text(IntPtr h,uint m,int w,int limit) {
    IntPtr r;var b=new StringBuilder(limit);
    if(h==IntPtr.Zero||OutText(h,m,new IntPtr(w),b,0x22,1400,out r)==IntPtr.Zero||
       r.ToInt64()<0||r.ToInt64()>=limit||b.Length!=r.ToInt32())
       throw new InvalidOperationException("Invalid owned control readback.");
    return b.ToString();
 }
 public static void SelectOwnedGrid(IntPtr h,uint pid,uint tid) {
    Verify(h,pid,tid);
    IntPtr combo=GetDlgItem(h,436);
    int n=Msg(combo,0x146,0,IntPtr.Zero).ToInt32();int pick=-1;
    if(n!=2)throw new InvalidOperationException("Unexpected fixture model layout.");
    for(int i=0;i<n;i++){
      int len=Msg(combo,0x149,i,IntPtr.Zero).ToInt32();
      if(len<0||len>=128)throw new InvalidOperationException("Unexpected fixture item.");
      if(Text(combo,0x148,i,len+1)=="DTD PMD Control") {
        if(pick>=0)throw new InvalidOperationException("Owned model label is ambiguous.");
        pick=i;
      }
    }
    if(pick<=0||Msg(combo,0x14e,pick,IntPtr.Zero).ToInt32()!=pick)
      throw new InvalidOperationException("Owned fixture was not available.");
    Msg(h,0x111,(1<<16)|436,combo); // same CBN_SELCHANGE path as UI
    VerifySelectedGrid(h,pid,tid);
 }
 public static void VerifySelectedGrid(IntPtr h,uint pid,uint tid) {
    Verify(h,pid,tid);
    IntPtr combo=GetDlgItem(h,436);
    int n=Msg(combo,0x147,0,IntPtr.Zero).ToInt32();
    if(n<=0 || Msg(combo,0x149,n,IntPtr.Zero).ToInt32()!=15 || Text(combo,0x148,n,16)!="DTD PMD Control")
        throw new InvalidOperationException("Owned fixture is no longer the selected model.");
 }
 public static int CurrentFrame(IntPtr h) {
    int i;string s=Text(GetDlgItem(h,417),13,48,48).Trim();
    if(!Int32.TryParse(s,NumberStyles.None,CultureInfo.InvariantCulture,out i)||i<0)
       throw new InvalidOperationException("Editor frame readout is unavailable.");
    return i;
 }
 public static void Seek(IntPtr h,uint pid,uint tid,int target) {
    VerifySelectedGrid(h,pid,tid);
    if(target<0||target>12000)throw new InvalidOperationException("Unexpected requested fixture frame.");
    IntPtr r,e=GetDlgItem(h,554),b=GetDlgItem(h,553);
    if(e==IntPtr.Zero||b==IntPtr.Zero||InText(e,12,IntPtr.Zero,target.ToString(CultureInfo.InvariantCulture),0x22,1400,out r)==IntPtr.Zero||r==IntPtr.Zero)
      throw new InvalidOperationException("Seek input unavailable.");
    Msg(h,0x111,553,b);
    if(CurrentFrame(h)!=target)throw new InvalidOperationException("Actual editor frame does not match the request.");
 }
 public static bool TryRootX(IntPtr h,out double x) {
    string t=Text(GetDlgItem(h,544),13,48,48).Trim();
    return Double.TryParse(t,NumberStyles.AllowLeadingSign|NumberStyles.AllowDecimalPoint,
       CultureInfo.InvariantCulture,out x)&&!Double.IsInfinity(x)&&!Double.IsNaN(x);
 }
 // Called only while waiting between the owned picker close and next stage.
 [DllImport("user32.dll",CharSet=CharSet.Unicode,ExactSpelling=true)] private static extern int GetClassNameW(IntPtr h,StringBuilder s,int size);
 private delegate bool WndEnum(IntPtr h,IntPtr data);
 [DllImport("user32.dll")] private static extern bool EnumWindows(WndEnum f,IntPtr data);
 [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr h,WndEnum f,IntPtr data);
 [DllImport("user32.dll")] private static extern IntPtr GetParent(IntPtr h);
 [DllImport("user32.dll",CharSet=CharSet.Unicode,ExactSpelling=true)] private static extern int GetWindowTextW(IntPtr h,StringBuilder s,int size);
 [DllImport("user32.dll",ExactSpelling=true)] private static extern bool PostMessageW(IntPtr h,uint m,IntPtr w,IntPtr l);
 public static bool ConfirmPmdFixture(IntPtr editor,uint pid,uint tid) {
    var d=GetForegroundWindow();
    uint owner;
    if(d==IntPtr.Zero||d==editor||GetWindowThreadProcessId(editor,out owner)!=tid||owner!=pid||
       GetWindowThreadProcessId(d,out owner)!=tid||owner!=pid||GetWindow(d,4)!=editor||!IsWindowVisible(d))return false;
    var cls=new StringBuilder(32); var title=new StringBuilder(64);
    if(GetClassNameW(d,cls,cls.Capacity)<=0||cls.ToString()!="#32770"||
       GetWindowTextW(d,title,title.Capacity)<=0)return false;
    if(title.ToString()!="model infomation"&&title.ToString()!="\u30e2\u30c7\u30eb\u60c5\u5831")return false;
    int matches=0;
    EnumChildWindows(d,(h,_)=>{
        uint current;
        var kind=new StringBuilder(32);var read=new StringBuilder(100);
        if(GetWindowThreadProcessId(h,out current)==tid&&current==pid&&GetParent(h)==d&&
           GetClassNameW(h,kind,kind.Capacity)>0&&kind.ToString()=="Static"&&
           GetWindowTextW(h,read,read.Capacity)>0&&read.ToString()=="DTD-owned PMD compatibility witness")++matches;
        return true;
    },IntPtr.Zero);
    var yes=GetDlgItem(d,1);var no=GetDlgItem(d,2);
    return matches==1&&yes!=IntPtr.Zero&&no!=IntPtr.Zero&&IsWindowVisible(yes)&&IsWindowEnabled(yes)&&
       GetWindowThreadProcessId(yes,out owner)==tid&&owner==pid&&GetForegroundWindow()==d&&GetWindow(d,4)==editor&&
       PostMessageW(d,0x111,new IntPtr(1),yes);
 }
 public static bool NoOwnedModal(IntPtr editor,uint pid) {
    bool modal=false;
    EnumWindows((w,_)=>{
      uint p;
      if(w==editor||GetWindowThreadProcessId(w,out p)==0||p!=pid||!IsWindowVisible(w)||
         GetWindow(w,4)!=editor)return true;
      var k=new StringBuilder(32);
      if(GetClassNameW(w,k,k.Capacity)>0&&k.ToString()=="#32770"){modal=true;return false;}
      return true;
    },IntPtr.Zero);
    return !modal;
 }
 public static void InvokeFrame41History(IntPtr h,uint pid,uint tid,int command) {
    VerifySelectedGrid(h,pid,tid);
    if(!ButtonEnabled(h,command))throw new InvalidOperationException("Disabled owned history command.");
    IntPtr b=GetDlgItem(h,command); uint actual;
    if(GetWindowThreadProcessId(b,out actual)!=tid||actual!=pid)
       throw new InvalidOperationException("History control owner changed.");
    Msg(h,0x111,command,b);
 }
 public static bool ButtonEnabled(IntPtr editor,int command) {
    if(command!=400&&command!=401)throw new InvalidOperationException("Unexpected history button.");
    IntPtr w=GetDlgItem(editor,command);
    if(w==IntPtr.Zero)throw new InvalidOperationException("Owned history button is missing.");
    return IsWindowEnabled(w);
 }
 public static int EngineFrameEcho(IntPtr editor,uint pid,uint tid) {
    VerifySelectedGrid(editor,pid,tid);
    IntPtr set=GetDlgItem(editor,555);
    if(set==IntPtr.Zero)throw new InvalidOperationException("Known Set frame control unavailable.");
    // 555 writes current engine frame into 554; we do not set 554 here.
    Msg(editor,0x111,555,set);
    int f;
    if(!Int32.TryParse(Text(GetDlgItem(editor,554),13,32,32).Trim(),NumberStyles.None,
                      CultureInfo.InvariantCulture,out f)||f<0||f>12000)
        throw new InvalidOperationException("Current engine frame echo did not parse.");
    return f;
 }

 public static void RequireWritableComboItem(IntPtr editor,uint pid,uint tid,int id,string label) {
    VerifySelectedGrid(editor,pid,tid);
    if(id!=443&&id!=519)throw new InvalidOperationException("Unexpected fixture combo.");
    IntPtr combo=GetDlgItem(editor,id);
    uint owner;
    if(combo==IntPtr.Zero||GetWindowThreadProcessId(combo,out owner)!=tid||owner!=pid||!IsWindowEnabled(combo))
        throw new InvalidOperationException("Owned selector unavailable.");
    int count=Msg(combo,0x146,0,IntPtr.Zero).ToInt32(), pick=-1;
    if(count<1||count>8)throw new InvalidOperationException("Unexpected selector item count.");
    for(int i=0;i<count;++i){
        int len=Msg(combo,0x149,i,IntPtr.Zero).ToInt32();
        if(len<0||len>=80)throw new InvalidOperationException("Unexpected selector item shape.");
        if(Text(combo,0x148,i,len+1)==label){
            if(pick>=0)throw new InvalidOperationException("Owned selector label ambiguous.");
            pick=i;
        }
    }
    if(pick<0||Msg(combo,0x14e,pick,IntPtr.Zero).ToInt32()!=pick)
        throw new InvalidOperationException("Owned selector missing.");
    Msg(editor,0x111,(1<<16)|id,combo); // only CBN_SELCHANGE to read actual logical selection
    if(Msg(combo,0x147,0,IntPtr.Zero).ToInt32()!=pick ||
       Text(combo,0x148,pick,label.Length+1)!=label)
        throw new InvalidOperationException("Owned selector item changed.");
 }
 public static bool CheckState(IntPtr editor,int id){
    if(id!=439&&id!=444&&id!=445)throw new InvalidOperationException("Unexpected fixture check control.");
    int state=Msg(GetDlgItem(editor,id),0xf0,0,IntPtr.Zero).ToInt32();
    if(state!=0&&state!=1)throw new InvalidOperationException("Fixture control state unavailable.");
    return state==1;
 }
 public static double LiftValue(IntPtr editor){
    string s=Text(GetDlgItem(editor,521),13,24,24).Trim();double d;
    if(!Double.TryParse(s,NumberStyles.AllowDecimalPoint|NumberStyles.AllowLeadingSign,
        CultureInfo.InvariantCulture,out d)||Double.IsInfinity(d)||Double.IsNaN(d))
        throw new InvalidOperationException("Fixture Lift numeric field unavailable.");
    return d;
 }
 public static bool IsOtherOwnedModal(IntPtr editor,uint pid) {
    IntPtr h=GetForegroundWindow();uint owner;
    return h!=IntPtr.Zero&&h!=editor&&GetWindowThreadProcessId(h,out owner)!=0&&owner==pid&&
       GetWindow(h,4)==editor;
 }
}
