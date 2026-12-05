param([ValidateSet('time','cycles')][string]$Mode='time')
$ErrorActionPreference='Stop'
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
 throw 'Use only on the disposable Windows validation runner.'
}
if (!('DtdProbeClockCalibration' -as [type])) {
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class DtdProbeClockCalibration {
    [StructLayout(LayoutKind.Sequential)] struct FT { public UInt32 lo,hi; }
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentThread();
    [DllImport("kernel32.dll")] static extern UInt32 GetCurrentThreadId();
    [DllImport("kernel32.dll")] static extern bool GetThreadTimes(IntPtr t,out FT a,out FT b,out FT k,out FT u);
    [DllImport("kernel32.dll")] static extern bool QueryThreadCycleTime(IntPtr t,out UInt64 ticks);
    static UInt64 Pair(FT f) { return ((UInt64)f.hi<<32)|f.lo; }
    static UInt64 Read(bool cycles) {
        var t=GetCurrentThread();
        if (cycles) {
            UInt64 x; if (!QueryThreadCycleTime(t,out x)) throw new InvalidOperationException("Cycle clock unavailable."); return x;
        }
        FT a,b,k,u;
        if (!GetThreadTimes(t,out a,out b,out k,out u)) throw new InvalidOperationException("UI CPU accounting clock unavailable.");
        checked { return Pair(k)+Pair(u); }
    }
    static volatile int sink;
    static void Compute(int count) {
        int a=17; unchecked { for(int i=0;i<count;++i) a=(a ^ i)*1664525+1013904223; }
        sink=a;
    }
    static UInt64[] Summary(int[] loops,bool cycles) {
        UInt64 zeros=0, smallest=0, largest=0, sum=0;
        UInt32 tid=GetCurrentThreadId();
        for (int i=0;i<loops.Length;i++) {
            var a=Read(cycles); if (loops[i]>0) Compute(loops[i]); var b=Read(cycles);
            if (GetCurrentThreadId()!=tid || b<a) throw new InvalidOperationException("Clock reversal or migrated owner identity.");
            var d=b-a;
            if (d==0) ++zeros;
            else if(smallest==0 || d<smallest) smallest=d;
            if (d>largest) largest=d;
            checked { sum+=d; }
        }
        return new UInt64[]{(UInt64)loops.Length,zeros,smallest,largest,sum};
    }
    public static UInt64[][] Run(bool cycles) {
        Compute(20000); if (sink==Int32.MinValue) throw new InvalidOperationException("Unexpected calibration state."); Read(cycles);
        var empty=new int[1024]; var shortWork=new int[128]; var batch=new int[16];
        for(int i=0;i<shortWork.Length;++i) shortWork[i]=4000;
        for(int i=0;i<batch.Length;++i) batch[i]=2000000;
        return new UInt64[][]{Summary(empty,cycles),Summary(shortWork,cycles),Summary(batch,cycles)};
    }
}
'@
}
$r=[DtdProbeClockCalibration]::Run($Mode -ceq 'cycles')
function Describe($row) {
 return @{samples=$row[0];zero=$row[1];observed_min_nonzero=$row[2];observed_max=$row[3];sum=$row[4]}
}
@{mode=$Mode;empty=(Describe $r[0]);short_work=(Describe $r[1]);batch_work=(Describe $r[2]);
  verified_bounds=$false;
  qualification='Observed diagnostics only: clock units not resolution; not upper bounds, not product-stage costs.'} |
 ConvertTo-Json -Depth 5 -Compress
