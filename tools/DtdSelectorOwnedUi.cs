using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Globalization;
public static class DtdSelectorOwnedUi {
  [DllImport("user32.dll")] private static extern bool InvalidateRect(IntPtr h,IntPtr rect,bool erase);
  [DllImport("user32.dll")] private static extern IntPtr GetDlgItem(IntPtr h,int id);
  [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr h);
  [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr h,uint c);
  [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
  [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW")] private static extern IntPtr Send(IntPtr h,uint m,IntPtr w,IntPtr l,uint flags,uint ms,out IntPtr r);
  [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] private static extern IntPtr SendText(IntPtr h,uint m,IntPtr w,string l,uint flags,uint ms,out IntPtr r);
  [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode)] private static extern IntPtr ReadText(IntPtr h,uint m,IntPtr w,[Out] StringBuilder l,uint flags,uint ms,out IntPtr r);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr h,StringBuilder s,int cap);
  public static bool Ready(IntPtr h,uint pid,uint tid,string leaf) {
     uint p;
     if(h==IntPtr.Zero||!IsWindowEnabled(h)||GetForegroundWindow()!=h||
        GetWindowThreadProcessId(h,out p)!=tid||p!=pid||tid==0)return false;
     var s=new StringBuilder(512);
     if(GetWindowText(h,s,s.Capacity)<=0)return false;
     var title=s.ToString();
     return title.IndexOf(leaf,StringComparison.OrdinalIgnoreCase)>=0 && title.IndexOf('*')<0;
  }
  public static void RequestOwnedPaint(IntPtr h,uint pid,uint tid,string leaf) {
     if(!Ready(h,pid,tid,leaf)||!InvalidateRect(h,IntPtr.Zero,false))
         throw new InvalidOperationException("Owned frame paint request was not accepted.");
  }
  private static IntPtr Owned(IntPtr editor,int id,uint pid,uint tid) {
     var h=GetDlgItem(editor,id);
     uint p;
     if(h==IntPtr.Zero||GetWindowThreadProcessId(h,out p)!=tid||p!=pid)
         throw new InvalidOperationException("Selector owned control not found.");
     return h;
  }
  public static int Frame(IntPtr editor,uint pid,uint tid,bool engine) {
     var edit=Owned(editor,554,pid,tid); IntPtr q;
     if(engine&&Send(editor,0x111,(IntPtr)555,Owned(editor,555,pid,tid),0x22,1200,out q)==IntPtr.Zero)
         throw new InvalidOperationException("Selector engine-frame echo unavailable.");
     var s=new StringBuilder(32); int frame;
     if(ReadText(edit,13,(IntPtr)s.Capacity,s,0x22,1200,out q)==IntPtr.Zero||
        !Int32.TryParse(s.ToString().Trim(),NumberStyles.None,CultureInfo.InvariantCulture,out frame)||frame<0||frame>300)
         throw new InvalidOperationException("Selector native frame echo invalid.");
     return frame;
  }
  public static void SetRange(IntPtr editor,uint pid,uint tid) {
     foreach(int id in new int[]{409,410}) {
         var edit=Owned(editor,id,pid,tid); IntPtr q;
         string value=id==409?"6":"18";
         if(!IsWindowEnabled(edit)||SendText(edit,12,IntPtr.Zero,value,0x22,1200,out q)==IntPtr.Zero||q==IntPtr.Zero)
             throw new InvalidOperationException("Owned playback range could not be set.");
         var s=new StringBuilder(16);
         if(ReadText(edit,13,(IntPtr)s.Capacity,s,0x22,1200,out q)==IntPtr.Zero||s.ToString().Trim()!=value)
             throw new InvalidOperationException("Owned playback range not echoed.");
     }
     IntPtr r;
     if(Send(Owned(editor,411,pid,tid),0x00F0,IntPtr.Zero,IntPtr.Zero,0x22,1200,out r)==IntPtr.Zero||r!=IntPtr.Zero)
         throw new InvalidOperationException("Owned scene loops playback unexpectedly.");
  }
  public static void Seek(IntPtr editor,uint pid,uint tid,int frame) {
     if(frame!=6&&frame!=10&&frame!=11&&frame!=12)
         throw new InvalidOperationException("Unexpected authored timeline sample.");
     var edit=Owned(editor,554,pid,tid); IntPtr q;
     if(SendText(edit,12,IntPtr.Zero,frame.ToString(CultureInfo.InvariantCulture),0x22,1200,out q)==IntPtr.Zero||
        q==IntPtr.Zero||
        Send(editor,0x111,(IntPtr)553,Owned(editor,553,pid,tid),0x22,1200,out q)==IntPtr.Zero||
        Frame(editor,pid,tid,true)!=frame)
         throw new InvalidOperationException("Selector stock seek did not settle.");
  }
}
