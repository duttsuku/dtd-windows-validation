using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Globalization;
public static class DtdZero8RangeUi {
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
  private static IntPtr Owned(IntPtr editor,int id,uint pid,uint tid) {
     var h=GetDlgItem(editor,id);
     uint p;
     if(h==IntPtr.Zero||GetWindowThreadProcessId(h,out p)!=tid||p!=pid)
         throw new InvalidOperationException("Selector owned control not found.");
     return h;
  }
  public static void SetRange(IntPtr editor,uint pid,uint tid) {
     foreach(int id in new int[]{409,410}) {
         var edit=Owned(editor,id,pid,tid); IntPtr q;
         string value=id==409?"0":"130";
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

  public static bool RangesEnabled(IntPtr editor,uint pid,uint tid) {
     bool a=IsWindowEnabled(Owned(editor,409,pid,tid)), b=IsWindowEnabled(Owned(editor,410,pid,tid));
     return a && b;
  }
}
