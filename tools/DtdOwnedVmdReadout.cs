using System;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
public static class DtdOwnedVmdReadout {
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
    if(n<2||n>8)throw new InvalidOperationException("Unexpected fixture model layout.");
    for(int i=0;i<n;i++){
      int len=Msg(combo,0x149,i,IntPtr.Zero).ToInt32();
      if(len<0||len>=128)throw new InvalidOperationException("Unexpected fixture item.");
      if(Text(combo,0x148,i,len+1)=="DTD CPU grid") {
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
    if(n<=0 || Msg(combo,0x149,n,IntPtr.Zero).ToInt32()!=12 || Text(combo,0x148,n,13)!="DTD CPU grid")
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
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr h,StringBuilder name,int capacity);
 public static bool KnownPickerClosing(IntPtr editor,IntPtr original,uint pid,uint tid) {
    uint owner;
    if (original==IntPtr.Zero || GetForegroundWindow()!=original || IsWindowVisible(original) ||
        GetWindowThreadProcessId(original,out owner)!=tid || owner!=pid || GetWindow(original,4)!=editor) return false;
    var name=new StringBuilder(32);
    return GetClassName(original,name,name.Capacity)>0 && name.ToString()=="#32770";
 }
 // Called only while waiting between the owned picker close and next stage.
 public static bool IsOtherOwnedModal(IntPtr editor,uint pid) {
    IntPtr h=GetForegroundWindow();uint owner;
    return h!=IntPtr.Zero&&h!=editor&&GetWindowThreadProcessId(h,out owner)!=0&&owner==pid&&
       GetWindow(h,4)==editor;
 }
}
