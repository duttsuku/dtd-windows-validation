using System;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;

public static class DtdOwnedPaceUi {
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
    [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr h,int id);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h,uint command);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int ht,uint flags);
    [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr h,uint flags);
    [DllImport("user32.dll",ExactSpelling=true)]
    static extern bool GetMonitorInfoW(IntPtr monitor,ref MonitorInfo info);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder t,int n);
    [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",ExactSpelling=true)]
    static extern IntPtr Num(IntPtr h,uint m,IntPtr w,IntPtr l,uint f,uint wait,out IntPtr result);
    [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode,ExactSpelling=true)]
    static extern IntPtr Set(IntPtr h,uint m,IntPtr w,string l,uint f,uint wait,out IntPtr result);
    [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW",CharSet=CharSet.Unicode,ExactSpelling=true)]
    static extern IntPtr Get(IntPtr h,uint m,IntPtr w,[Out]StringBuilder l,uint f,uint wait,out IntPtr result);
    [StructLayout(LayoutKind.Sequential)] struct Point { public int X,Y; }
    [StructLayout(LayoutKind.Sequential)] struct Rect { public int Left,Top,Right,Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct MonitorInfo { public uint Size; public Rect Monitor,Work; public uint Flags; }
    [StructLayout(LayoutKind.Sequential)] struct FileTime { public uint Low,High; }
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h,out Rect r);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h,out Rect r);
    [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr h,ref Point p);
    [DllImport("kernel32",ExactSpelling=true,CharSet=CharSet.Unicode)]
    static extern bool QueryFullProcessImageNameW(Microsoft.Win32.SafeHandles.SafeProcessHandle p,uint flags,
                                                  StringBuilder b,ref uint n);
    [DllImport("kernel32",ExactSpelling=true)]
    static extern uint GetProcessId(Microsoft.Win32.SafeHandles.SafeProcessHandle p);
    [DllImport("kernel32",ExactSpelling=true)]
    static extern bool GetProcessTimes(Microsoft.Win32.SafeHandles.SafeProcessHandle p,
                                            out FileTime birth,out FileTime exit,out FileTime kernel,out FileTime user);
    public static bool ExactProcessImage(Microsoft.Win32.SafeHandles.SafeProcessHandle p,uint pid,long birth,string exe) {
        FileTime b,x,k,u;
        if(p==null || p.IsInvalid || p.IsClosed || pid==0 || birth<=0 || GetProcessId(p)!=pid ||
           !GetProcessTimes(p,out b,out x,out k,out u) || (((ulong)b.High<<32)|b.Low)!=(ulong)birth) return false;
        var path=new StringBuilder(32768);
        uint n=(uint)path.Capacity;
        return QueryFullProcessImageNameW(p,0,path,ref n) && n>0 && n<32768 &&
           n==(uint)path.Length && String.Equals(path.ToString(),exe,StringComparison.OrdinalIgnoreCase);
    }
    public sealed class Viewport {
        public int Width,Height,Left,Top,Right,Bottom,Sidebar,ClientWidth,ClientHeight;
    }
    static Point Anchor(IntPtr editor,int id,uint pid,uint tid) {
        var c=GetDlgItem(editor,id);
        Rect r;
        uint actual;
        if(c==IntPtr.Zero || GetWindowThreadProcessId(c,out actual)!=tid || actual!=pid ||
           !GetWindowRect(c,out r) || r.Right<=r.Left || r.Bottom<=r.Top)
            throw new InvalidOperationException("paced_viewport_anchor");
        Point q=new Point{X=r.Left,Y=r.Top};
        if(!ScreenToClient(editor,ref q))
            throw new InvalidOperationException("paced_viewport_coords");
        return q;
    }
    public static Viewport DeclareViewport(IntPtr editor,uint pid,uint tid) {
        Rect rc;
        if(!Foreground(editor,pid,tid) || OwnedDialogs(editor,pid,tid)!=0 ||
           !GetClientRect(editor,out rc) || rc.Left!=0 || rc.Top!=0 ||
           rc.Right<760 || rc.Bottom<540 || rc.Right>1050 || rc.Bottom>780)
            throw new InvalidOperationException("paced_viewport_client");
        var scroll=Anchor(editor,427,pid,tid);  // ui_windowsize.cpp: left=sidebar-19
        var lower=Anchor(editor,536,pid,tid);   // ui_viewport_layout.cpp: inset+5, bottom+3
        var upper=Anchor(editor,557,pid,tid);   // ui_viewport_layout.cpp: right-140, top-22
        int side=scroll.X+19, availableH=rc.Bottom-217, availableW=rc.Right-side-9;
        // This isolated runtime excludes Data/mmconfig.ini; window_init's 640x360
        // no-config defaults are part of the exact public-source closure.
        int fittedW=availableH*640/360,l,t,r,b;
        if(availableW>=fittedW) {
            int center=availableW/2+side+9;
            l=center-fittedW/2; r=center+fittedW/2;
            t=25; b=rc.Bottom-192;
        } else {
            int fittedH=availableW*360/640;
            l=side+9; r=rc.Right;
            t=availableH/2-fittedH/2+25; b=availableH/2+fittedH/2+25;
        }
        if(side<250 || availableW<300 || r-l<300 || b-t<250 ||
           scroll.Y!=162 || lower.X!=side+14 || lower.Y!=b+3 ||
           upper.X!=rc.Right-140 || upper.Y!=t-22)
            throw new InvalidOperationException("paced_viewport_mismatch");
        return new Viewport{Width=r-l,Height=b-t,Left=l,Top=t,Right=r,Bottom=b,
                            Sidebar=side,ClientWidth=rc.Right,ClientHeight=rc.Bottom};
    }
    delegate bool Visit(IntPtr hwnd,IntPtr unused);
    [DllImport("user32.dll")] static extern bool EnumWindows(Visit f,IntPtr l);

    static int Msg(IntPtr h,uint m,int w,IntPtr l) {
        IntPtr r;
        if(h==IntPtr.Zero || Num(h,m,new IntPtr(w),l,0x22,1500,out r)==IntPtr.Zero)
            throw new InvalidOperationException("paced_control_timeout");
        return r.ToInt32();
    }
    static string Read(IntPtr h,uint m,int w,int limit) {
        var b=new StringBuilder(limit);
        IntPtr r;
        if(h==IntPtr.Zero || Get(h,m,new IntPtr(w),b,0x22,1500,out r)==IntPtr.Zero ||
            r.ToInt64()<0 || r.ToInt64()>=limit || b.Length!=r.ToInt32())
            throw new InvalidOperationException("paced_control_readback");
        return b.ToString();
    }
    static void Text(IntPtr h,string value) {
        IntPtr r;
        if(Set(h,0xc,IntPtr.Zero,value,0x22,1500,out r)==IntPtr.Zero || r==IntPtr.Zero ||
           Read(h,0xd,value.Length+1,value.Length+1)!=value)
            throw new InvalidOperationException("paced_control_echo");
    }
    static IntPtr Control(IntPtr editor,int id,uint pid,uint tid) {
        IntPtr h=GetDlgItem(editor,id);
        uint actual;
        if(h==IntPtr.Zero || GetWindowThreadProcessId(h,out actual)!=tid || actual!=pid ||
           !IsWindowEnabled(h) || !IsWindowVisible(h))
            throw new InvalidOperationException("paced_control_owner");
        return h;
    }
    public static int OwnedDialogs(IntPtr editor,uint pid,uint tid) {
        int count=0;
        EnumWindows((h,unused)=>{
            uint actual;
            if(h==editor || !IsWindowVisible(h) || GetWindowThreadProcessId(h,out actual)==0 ||
               actual!=pid) return true;
            var b=new StringBuilder(40);
            if(GetClassName(h,b,b.Capacity)>0 && b.ToString()=="#32770") {
                // Includes a same-process foreign/ambiguous modal, never silently skip it.
                ++count;
            }
            return true;
        },IntPtr.Zero);
        return count;
    }
    public static uint UniqueEditorThread(IntPtr editor,uint pid) {
        int editors=0;
        uint selectedThread=0;
        EnumWindows((h,unused)=>{
            uint actual;
            uint tid=GetWindowThreadProcessId(h,out actual);
            if(tid==0 || actual!=pid || !IsWindowVisible(h)) return true;
            var b=new StringBuilder(48);
            if(GetClassName(h,b,b.Capacity)>0 && b.ToString()=="Polygon Movie Maker") {
                ++editors;
                if(h==editor) selectedThread=tid;
            }
            return true;
        },IntPtr.Zero);
        return editors==1?selectedThread:0;
    }
    public static bool Foreground(IntPtr h,uint pid,uint tid) {
        uint actual;
        return h!=IntPtr.Zero && GetWindowThreadProcessId(h,out actual)==tid && actual==pid &&
            IsWindowVisible(h) && IsWindowEnabled(h) && !IsIconic(h) && GetForegroundWindow()==h &&
            UniqueEditorThread(h,pid)==tid;
    }
    public static bool Picker(IntPtr p,IntPtr editor,uint pid,uint tid) {
        uint actual;
        return p!=IntPtr.Zero && GetWindowThreadProcessId(p,out actual)==tid && actual==pid &&
            IsWindowVisible(p) && IsWindowEnabled(p) && GetForegroundWindow()==p &&
            GetWindow(p,4)==editor && OwnedDialogs(editor,pid,tid)==1;
    }
    public static void SetSize(IntPtr h,uint pid,uint tid) {
        if(h==IntPtr.Zero || UniqueEditorThread(h,pid)!=tid || tid==0)
            throw new InvalidOperationException("paced_size_identity");
        if(!Foreground(h,pid,tid) || IsZoomed(h))
            throw new InvalidOperationException("paced_size_foreground");
        const int margin=8, width=928, height=640;
        var monitor=MonitorFromWindow(h,0); // never select a different desktop/monitor as fallback
        MonitorInfo m=new MonitorInfo{Size=(uint)Marshal.SizeOf<MonitorInfo>()};
        if(monitor==IntPtr.Zero || !GetMonitorInfoW(monitor,ref m))
            throw new InvalidOperationException("paced_size_workarea_query");
        var work=m.Work;
        if(work.Left<0 || work.Top<0 ||
           (long)work.Right-work.Left<width+2*margin ||
           (long)work.Bottom-work.Top<height+2*margin)
            throw new InvalidOperationException("paced_size_workarea_fit");
        int x=work.Left+margin, y=work.Top+margin;
        if(!SetWindowPos(h,IntPtr.Zero,x,y,width,height,0x14))
            throw new InvalidOperationException("paced_size_setwindowpos");
        Rect outer,client;
        if(!GetWindowRect(h,out outer) || outer.Left!=x || outer.Top!=y ||
           outer.Right!=x+width || outer.Bottom!=y+height ||
           MonitorFromWindow(h,0)!=monitor)
            throw new InvalidOperationException("paced_size_placement");
        if(!Foreground(h,pid,tid))
            throw new InvalidOperationException("paced_size_post_foreground");
        if(!GetClientRect(h,out client) || client.Left!=0 || client.Top!=0 ||
           client.Right<760 || client.Bottom<540)
            throw new InvalidOperationException("paced_size_client_fit");
    }
    public static void Model(IntPtr h,uint pid,uint tid,bool select) {
        const string label="DTD Pace Grid";
        if(!Foreground(h,pid,tid) || OwnedDialogs(h,pid,tid)!=0)
            throw new InvalidOperationException("paced_editor_owner");
        IntPtr combo=Control(h,436,pid,tid);
        if(Msg(combo,0x146,0,IntPtr.Zero)!=2)
            throw new InvalidOperationException("paced_model_count");
        int n=Msg(combo,0x149,1,IntPtr.Zero);
        if(n!=label.Length || Read(combo,0x148,1,n+1)!=label)
            throw new InvalidOperationException("paced_model_label");
        if(select) {
            if(Msg(combo,0x14e,1,IntPtr.Zero)!=1)
                throw new InvalidOperationException("paced_model_select");
            Msg(h,0x111,(1<<16)|436,combo);
        }
        if(Msg(combo,0x147,0,IntPtr.Zero)!=1)
            throw new InvalidOperationException("paced_model_selection");
    }
    public static void Range(IntPtr h,uint pid,uint tid) {
        Model(h,pid,tid,false);
        IntPtr start=Control(h,409,pid,tid), stop=Control(h,410,pid,tid), loop=Control(h,411,pid,tid);
        Text(start,"0"); Text(stop,"1800");
        int check=Msg(loop,0xf0,0,IntPtr.Zero);
        if(check==1) Msg(loop,0x00f5,0,IntPtr.Zero); // ordinary BM_CLICK / BN_CLICKED
        if(Msg(loop,0xf0,0,IntPtr.Zero)!=0)
            throw new InvalidOperationException("paced_loop_state");
    }
    public static bool PlayingControls(IntPtr h,uint pid,uint tid) {
        if(!Foreground(h,pid,tid) || OwnedDialogs(h,pid,tid)!=0) return false;
        IntPtr start=GetDlgItem(h,409), stop=GetDlgItem(h,410);
        uint a,b;
        return start!=IntPtr.Zero && stop!=IntPtr.Zero &&
            GetWindowThreadProcessId(start,out a)==tid && GetWindowThreadProcessId(stop,out b)==tid &&
            a==pid && b==pid && !IsWindowEnabled(start) && !IsWindowEnabled(stop);
    }
    public static void SeekOutsideMeasurement(IntPtr h,uint pid,uint tid,int frame) {
        if(frame!=0 && frame!=1350) throw new InvalidOperationException("paced_seek_range");
        Model(h,pid,tid,false);
        IntPtr edit=Control(h,554,pid,tid), apply=Control(h,553,pid,tid);
        Text(edit,frame.ToString(CultureInfo.InvariantCulture));
        Msg(h,0x111,553,apply);
        var current=Control(h,417,pid,tid);
        int result;
        if(!Int32.TryParse(Read(current,0xd,24,24).Trim(),NumberStyles.None,
             CultureInfo.InvariantCulture,out result) || result!=frame)
            throw new InvalidOperationException("paced_seek_readback");
    }
}
