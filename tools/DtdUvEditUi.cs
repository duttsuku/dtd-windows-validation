using System;
using System.Runtime.InteropServices;
using System.Globalization;
using System.Text;
public static class DtdUvEditUi {
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h,out uint owner);
 [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] private static extern IntPtr GetDlgItem(IntPtr h,int id);
 [DllImport("user32.dll")] private static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32.dll")] private static extern uint GetMenuState(IntPtr menu,uint id,uint flags);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW")] private static extern IntPtr Send(IntPtr h,uint m,IntPtr w,IntPtr l,uint f,uint ms,out IntPtr r);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] private static extern IntPtr Text(IntPtr h,uint m,IntPtr w,[Out] StringBuilder l,uint f,uint ms,out IntPtr r);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] private static extern IntPtr SetText(IntPtr h,uint m,IntPtr w,string l,uint f,uint ms,out IntPtr r);
 public static uint Verify(IntPtr h,uint pid) {
   uint p;uint tid=GetWindowThreadProcessId(h,out p);
   if(h==IntPtr.Zero||tid==0||p!=pid||!IsWindowVisible(h)||!IsWindowEnabled(h)||GetForegroundWindow()!=h)
      throw new InvalidOperationException("Owned UV editor not foreground and ready.");
   return tid;
 }
 private static IntPtr Msg(IntPtr h,uint m,int w,IntPtr l) {
   IntPtr r;
   if(h==IntPtr.Zero||Send(h,m,new IntPtr(w),l,0x22,1400,out r)==IntPtr.Zero)
      throw new InvalidOperationException("Owned UV editor control timed out.");
   return r;
 }
 private static string Read(IntPtr h,uint m,int wi,int len) {
   var b=new StringBuilder(len); IntPtr r;
   if(h==IntPtr.Zero||Text(h,m,new IntPtr(wi),b,0x22,1400,out r)==IntPtr.Zero||
       r.ToInt64()<0||r.ToInt64()>=len||r.ToInt32()!=b.Length)
      throw new InvalidOperationException("Owned UV editor text unavailable.");
   return b.ToString();
 }
 private static bool CheckMenu(IntPtr h,uint id,uint fallback) {
   IntPtr m=GetMenu(h); if(m==IntPtr.Zero)throw new InvalidOperationException("Owned editor menu unavailable.");
   uint q=GetMenuState(m,id,0);
   if(q==UInt32.MaxValue && fallback!=0)q=GetMenuState(m,fallback,0);
   if(q==UInt32.MaxValue)throw new InvalidOperationException("Owned editor mode menu unavailable.");
   return (q&8)!=0;
 }
 private static int Find(IntPtr combo,string text) {
   int n=Msg(combo,0x146,0,IntPtr.Zero).ToInt32();int pick=-1;
   if(n<1||n>128)throw new InvalidOperationException("Unexpected owned UV selector count.");
   for(int j=0;j<n;++j) {
       int l=Msg(combo,0x149,j,IntPtr.Zero).ToInt32();
       if(l<0||l>160)throw new InvalidOperationException("Unexpected owned UV selector label.");
       if(Read(combo,0x148,j,l+1)==text) {
           if(pick>=0)throw new InvalidOperationException("Ambiguous owned UV selector label.");
           pick=j;
       }
   }
   if(pick<0)throw new InvalidOperationException("Owned UV selector label missing.");
   return pick;
 }
 private static void Select(IntPtr h,int control,string name) {
   IntPtr c=GetDlgItem(h,control);int i=Find(c,name);
   if(control==436&&i<=0)throw new InvalidOperationException("Expected actual synthetic PMX selection.");
   if(Msg(c,0x14e,i,IntPtr.Zero).ToInt32()!=i)throw new InvalidOperationException("Owned UV selection failed.");
   Msg(h,0x111,(1<<16)|control,c);
   if(Msg(c,0x147,0,IntPtr.Zero).ToInt32()!=i)throw new InvalidOperationException("Owned UV selection drifted.");
 }
 public static void StoppedNormal(IntPtr h,uint p) {
   Verify(h,p);
   if(Msg(GetDlgItem(h,408),0xf0,0,IntPtr.Zero).ToInt32()!=0||CheckMenu(h,299,0)||CheckMenu(h,40006,40020))
      throw new InvalidOperationException("Expected MME-off normal stopped editor.");
 }
 public static void Configure(IntPtr h,uint p,int frame) {
   Verify(h,p);
   if(CheckMenu(h,40006,40020))Msg(h,0x111,40006,IntPtr.Zero);
   StoppedNormal(h,p);
   Select(h,436,"DTD CPU grid"); GoFrame(h,p,frame);
 }
 public static void GoFrame(IntPtr h,uint p,int frame) {
   Verify(h,p);
   IntPtr r, e=GetDlgItem(h,554),b=GetDlgItem(h,553);
   if(frame<0||frame>12000||e==IntPtr.Zero||b==IntPtr.Zero||
      SetText(e,12,IntPtr.Zero,frame.ToString(CultureInfo.InvariantCulture),0x22,1400,out r)==IntPtr.Zero||r==IntPtr.Zero)
       throw new InvalidOperationException("Owned UV frame request could not be entered.");
   Msg(h,0x111,553,b);
   if(UvCurrentFrame(h,p)!=frame)throw new InvalidOperationException("Actual UV editor frame was not confirmed.");
 }
 public static int UvCurrentFrame(IntPtr h,uint p) {
   Verify(h,p);
   if(!Int32.TryParse(Read(GetDlgItem(h,417),13,32,32),NumberStyles.None,CultureInfo.InvariantCulture,out int f)||f<0||f>12000)
      throw new InvalidOperationException("Actual UV editor frame unavailable.");
   return f;
 }
 public static double OwnedUvPanel4(IntPtr h,uint p,string label,int pos) {
   StoppedNormal(h,p);
   if((label!="UVCase2"&&label!="UVCase1")||(pos!=0&&pos!=50))
       throw new InvalidOperationException("Unsupported owned UV slider input.");
   Select(h,519,label); IntPtr s=GetDlgItem(h,520);
   Msg(s,0x405,1,new IntPtr(pos)); Msg(h,0x114,8,s);
   if(Msg(s,0x400,0,IntPtr.Zero).ToInt32()!=pos||
      !Double.TryParse(Read(GetDlgItem(h,521),13,32,32).Trim(),NumberStyles.AllowDecimalPoint,
                       CultureInfo.InvariantCulture,out double w)||w!=pos/100.0)
       throw new InvalidOperationException("UV slider/input echo mismatch.");
   return w;
 }
}
