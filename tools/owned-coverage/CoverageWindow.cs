using System;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;

public static class CoverageWindow {
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int L,T,R,B; }
    [StructLayout(LayoutKind.Sequential)] public struct Point { public int X,Y; }
    [DllImport("user32.dll")] private static extern IntPtr GetDlgItem(IntPtr h,int id);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr h,int command);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr h,out Rect r);
    [DllImport("user32.dll")] private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(IntPtr h);
    [DllImport("user32.dll")] private static extern bool GetClientRect(IntPtr h,out Rect r);
    [DllImport("user32.dll")] private static extern bool ClientToScreen(IntPtr h,ref Point p);
    [DllImport("user32.dll")] private static extern IntPtr WindowFromPoint(Point p);
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr h,uint message,IntPtr w,IntPtr l);
    [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW")]
    private static extern IntPtr SendTimeout(IntPtr h,uint message,IntPtr w,IntPtr l,uint f,uint ms,out IntPtr r);
    [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW", CharSet=CharSet.Unicode)]
    private static extern IntPtr ReadText(IntPtr h,uint message,IntPtr w,StringBuilder text,uint f,uint ms,out IntPtr r);
    private static int Query(IntPtr h,uint m,int w) {
        IntPtr r;
        if(h==IntPtr.Zero || SendTimeout(h,m,new IntPtr(w),IntPtr.Zero,0x22,1500,out r)==IntPtr.Zero)
            throw new InvalidOperationException("Native control not responsive");
        return r.ToInt32();
    }
    public static void SetPixelCoordinates(){
        if(SetThreadDpiAwarenessContext(new IntPtr(-4))==IntPtr.Zero)
            throw new InvalidOperationException("Cannot establish physical screen coordinates");
    }
    public static void Restore(IntPtr h) { ShowWindow(h,9); SetForegroundWindow(h); }
    public static bool VisibleOwned(IntPtr h,uint owner) {
        uint pid;
        return h!=IntPtr.Zero && GetWindowThreadProcessId(h,out pid)!=0 && pid==owner &&
            IsWindowVisible(h) && !IsIconic(h) && GetForegroundWindow()==h;
    }
    public static int Mode(IntPtr h) { return Query(GetDlgItem(h,436),0x147,0); }
    public static int ModelModes(IntPtr h) { return Query(GetDlgItem(h,436),0x146,0); }
    public static void Select(IntPtr h,int index) {
        if(index!=0 && index!=1 || ModelModes(h)!=2) throw new InvalidOperationException("Requires exactly one owned model");
        IntPtr combo=GetDlgItem(h,436);
        if(Query(combo,0x14E,index)!=index || !PostMessage(h,0x111,new IntPtr((1<<16)|436),combo))
            throw new InvalidOperationException("Model/camera panel selector did not accept index");
    }
    public static void RequireStopAtCursor(IntPtr h) {
        IntPtr c=GetDlgItem(h,413);
        if(Query(c,0xF0,0)!=0) throw new InvalidOperationException("Unexpected initial stop mode");
        Query(c,0xF5,0);
        if(Query(c,0xF0,0)!=1) throw new InvalidOperationException("Stop-at-cursor control not enabled");
    }
    public static int Frame(IntPtr h) {
        IntPtr ignored;
        var s=new StringBuilder(40);
        IntPtr edit=GetDlgItem(h,417);
        int value;
        if(ReadText(edit,0x0d,new IntPtr(s.Capacity),s,0x22,1500,out ignored)==IntPtr.Zero ||
           !int.TryParse(s.ToString().Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out value))
            throw new InvalidOperationException("No numeric stopped editor frame");
        return value;
    }
    public static int[] Viewport(IntPtr h,uint pid) {
        Rect r, last; Point origin=new Point();
        uint ctlPid;
        IntPtr control=GetDlgItem(h,559);
        if(!VisibleOwned(h,pid) || GetDpiForWindow(h)!=96 || !GetClientRect(h,out r) || !ClientToScreen(h,ref origin) ||
            control==IntPtr.Zero || !IsWindowVisible(control) || !GetWindowRect(control,out last) ||
            GetWindowThreadProcessId(control,out ctlPid)==0 || ctlPid!=pid)
            throw new InvalidOperationException("Owned normal viewport bounds unavailable");
        // Exact public 1e07d1c normal docked UI geometry: the last-frame button
        // is at sidebar-30, and an empty configuration defaults to 640x360.
        int sidebar=last.L-origin.X+30;
        int availableHeight=r.B-217, availableWidth=r.R-sidebar-9;
        if(sidebar<250 || availableHeight<200 || availableWidth<320)
            throw new InvalidOperationException("Unexpected normal client/sidebar size");
        int fittedWidth=availableHeight*640/360;
        int left, top, width, height;
        if(availableWidth>=fittedWidth){
            top=25; height=availableHeight;
            left=availableWidth/2+sidebar+9-fittedWidth/2;
            width=2*(fittedWidth/2);
        } else {
            int fittedHeight=availableWidth*360/640;
            left=sidebar+9; width=availableWidth;
            top=availableHeight/2-fittedHeight/2+25;
            height=2*(fittedHeight/2);
        }
        if(width<320 || height<175 || left+width>r.R || top+height>r.B)
            throw new InvalidOperationException("Unexpected computed viewport bounds");
        return new[]{origin.X+left,origin.Y+top,width,height};
    }
    public static bool OwnedCorners(int x,int y,int w,int h,uint required) {
        for(int j=0;j<7;++j) for(int i=0;i<7;++i) {
            var p=new Point{X=x+(w-1)*i/6,Y=y+(h-1)*j/6};
            uint pid;
            if(GetWindowThreadProcessId(WindowFromPoint(p),out pid)==0 || pid!=required) return false;
        }
        return true;
    }
}
