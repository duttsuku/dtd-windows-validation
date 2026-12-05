using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;

public static class DtdDirectThreadCpu {
    [StructLayout(LayoutKind.Sequential)] struct FT { public uint lo, hi; public ulong N {get{return ((ulong)hi<<32)|lo;}} }
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetProcessTimes(IntPtr h, out FT c,out FT e,out FT k,out FT u);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetThreadTimes(IntPtr h,out FT c,out FT e,out FT k,out FT u);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool GetExitCodeThread(IntPtr h,out uint code);
    [DllImport("kernel32.dll", SetLastError=true)] static extern uint GetProcessId(IntPtr h);
    [DllImport("kernel32.dll", SetLastError=true)] static extern uint GetProcessIdOfThread(IntPtr h);
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr OpenThread(uint access,bool inherit,uint tid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("ntdll.dll")] static extern int NtQueryInformationThread(IntPtr h,int kind,out IntPtr value,int size,out int got);
    const uint Query=0x0040, Limited=0x0800;
    const int Win32Start=9, MaxThreads=512;
    static readonly HashSet<string> Modules=new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
        "MikuDanceStudio.exe","vcomp140.dll","libomp.dll","libiomp5md.dll","d3d9.dll","d3d9on12.dll",
        "d3d10warp.dll","d3d11.dll","d3d12.dll","dxgi.dll","dxcore.dll","ntdll.dll","kernel32.dll",
        "kernelbase.dll","ucrtbase.dll","user32.dll","win32u.dll","msvcp140.dll","vcruntime140.dll" };
    public sealed class Row {
        public uint tid {get;set;} public ulong birth {get;set;} public ulong user {get;set;} public ulong kernel {get;set;}
        public string module {get;set;} public ulong? rva {get;set;}
    }
    public sealed class Snapshot {
        public int schema {get;set;} public uint pid {get;set;} public uint ui_tid {get;set;}
        public ulong birth {get;set;} public ulong user {get;set;} public ulong kernel {get;set;}
        public long begin {get;set;} public long end {get;set;} public long process_begin {get;set;} public long process_end {get;set;}
        public long frequency {get;set;} public int enumerated {get;set;} public int missed {get;set;}
        public bool address_requested {get;set;} public List<Row> rows {get;set;}
    }
    sealed class ModuleSpan { public string name; public ulong first; public ulong bytes; }
    static ulong Ptr(IntPtr x){ return unchecked((ulong)x.ToInt64()); }
    static ModuleSpan[] ReadModules(Process p) {
        var list=new List<ModuleSpan>();
        try {
            var ms=p.Modules;
            if(ms.Count>512) return new ModuleSpan[0];
            foreach(ProcessModule m in ms) {
                try {
                    if(m.ModuleMemorySize>0 && Modules.Contains(m.ModuleName))
                        list.Add(new ModuleSpan{name=m.ModuleName.ToLowerInvariant(),
                            first=Ptr(m.BaseAddress),bytes=(ulong)m.ModuleMemorySize});
                } finally { m.Dispose(); }
            }
        } catch(System.ComponentModel.Win32Exception){ return new ModuleSpan[0]; }
          catch(InvalidOperationException){ return new ModuleSpan[0]; }
          catch(NotSupportedException){ return new ModuleSpan[0]; }
        return list.ToArray();
    }
    static void ProcessCounters(Process p,IntPtr h,Snapshot s) {
        s.process_begin=Stopwatch.GetTimestamp();
        FT c,e,k,u;
        if(!GetProcessTimes(h,out c,out e,out k,out u))throw new InvalidOperationException("owned process times unavailable");
        s.process_end=Stopwatch.GetTimestamp();
        if(c.N==0||c.N!=(ulong)p.StartTime.ToFileTimeUtc())throw new InvalidOperationException("owned process generation changed");
        s.birth=c.N; s.user=u.N; s.kernel=k.N;
    }
    public static Snapshot Take(Process p,int expectedUi,bool before,bool startLabels) {
        if(p==null||expectedUi<=0||p.Id<=0||p.HasExited)throw new InvalidOperationException("invalid owned editor");
        IntPtr handle=p.Handle;
        uint pid=(uint)p.Id;
        if(GetProcessId(handle)!=pid)throw new InvalidOperationException("owned handle mismatch");
        var s=new Snapshot{schema=1,pid=pid,ui_tid=(uint)expectedUi,frequency=Stopwatch.Frequency,
            begin=Stopwatch.GetTimestamp(),address_requested=startLabels,rows=new List<Row>()};
        if(before) ProcessCounters(p,handle,s);
        p.Refresh();
        var ts=p.Threads;
        s.enumerated=ts.Count;
        if(s.enumerated==0||s.enumerated>MaxThreads)throw new InvalidOperationException("owned thread count out of bounds");
        var modules=startLabels?ReadModules(p):new ModuleSpan[0];
        var ids=new HashSet<uint>();
        foreach(ProcessThread t in ts) {
            try {
                int id=t.Id;
                if(id<=0||!ids.Add((uint)id))throw new InvalidOperationException("owned thread identity repeated");
                IntPtr h=startLabels?OpenThread(Query,false,(uint)id):IntPtr.Zero;
                bool addressPermitted=h!=IntPtr.Zero;
                if(h==IntPtr.Zero)h=OpenThread(Limited,false,(uint)id);
                if(h==IntPtr.Zero){++s.missed;continue;}
                try {
                    FT c,e,k,u; uint exit;
                    if(GetProcessIdOfThread(h)!=pid||!GetExitCodeThread(h,out exit)||exit!=259||
                        !GetThreadTimes(h,out c,out e,out k,out u)||c.N==0||
                        !GetExitCodeThread(h,out exit)||exit!=259){++s.missed;continue;}
                    var row=new Row{tid=(uint)id,birth=c.N,user=u.N,kernel=k.N};
                    if(addressPermitted) {
                        try {
                            IntPtr addr; int got;
                            if(NtQueryInformationThread(h,Win32Start,out addr,IntPtr.Size,out got)==0 && (got==0||got==IntPtr.Size)){
                                ulong a=Ptr(addr); ModuleSpan match=null; bool ambiguous=false;
                                foreach(var span in modules) if(a>=span.first && a-span.first<span.bytes) {
                                    if(match!=null){ambiguous=true;break;} match=span;
                                }
                                if(match!=null&&!ambiguous){row.module=match.name;row.rva=a-match.first;}
                            }
                        } catch(EntryPointNotFoundException) {} catch(DllNotFoundException) {}
                    }
                    s.rows.Add(row);
                } finally {CloseHandle(h);}
            } finally {t.Dispose();}
        }
        if(!before) ProcessCounters(p,handle,s);
        s.end=Stopwatch.GetTimestamp();
        if(p.HasExited||GetProcessId(handle)!=pid)throw new InvalidOperationException("owned editor ended during snapshot");
        return s;
    }
}
