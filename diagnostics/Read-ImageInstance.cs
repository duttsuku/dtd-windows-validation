using System;
using System.Runtime.InteropServices;

public static class DtdModuleInstance {
    [DllImport("kernel32.dll",SetLastError=true)]
    static extern bool ReadProcessMemory(IntPtr h,IntPtr a,[Out] byte[] b,UIntPtr n,out UIntPtr got);
    static uint U32(byte[] b,int p){return BitConverter.ToUInt32(b,p);}
    static ushort U16(byte[] b,int p){return BitConverter.ToUInt16(b,p);}
    static byte[] Get(IntPtr h,long lo,uint r,int n,int image) {
        if(n<1||r>Int32.MaxValue||(long)r+n>image)throw new InvalidOperationException();
        byte[] a=new byte[n]; UIntPtr got;
        if(!ReadProcessMemory(h,new IntPtr(checked(lo+r)),a,new UIntPtr((uint)n),out got)||got.ToUInt64()!=(ulong)n)
            throw new InvalidOperationException();
        return a;
    }
    // Mapped offsets are RVA. Return only into private metadata, not stdout.
    public static string Codeview(IntPtr process,long baseAddress,int imageSize) {
        if(baseAddress<0x10000||imageSize<4096||imageSize>128*1024*1024)throw new InvalidOperationException();
        byte[] d=Get(process,baseAddress,0,64,imageSize);
        if(U16(d,0)!=0x5A4D)throw new InvalidOperationException();
        uint nt=U32(d,60);
        if(nt<64||nt>4096)throw new InvalidOperationException();
        byte[] h=Get(process,baseAddress,nt,24+168,imageSize);
        if(U32(h,0)!=0x4550||U16(h,4)!=0x8664||U16(h,24)!=0x20b||U16(h,20)<168||
           U32(h,24+56)!=(uint)imageSize||U32(h,24+108)<7)throw new InvalidOperationException();
        uint r=U32(h,24+112+48), n=U32(h,24+112+52);
        if(r==0||n<28||n>28*64||n%28!=0)throw new InvalidOperationException();
        byte[] dir=Get(process,baseAddress,r,(int)n,imageSize);
        string signature=null;
        for(int i=0;i<dir.Length;i+=28) {
            if(U32(dir,i+12)!=2)continue;
            uint size=U32(dir,i+16), cv=U32(dir,i+20);
            if(signature!=null||size<25||size>4096||cv==0)throw new InvalidOperationException();
            byte[] rsds=Get(process,baseAddress,cv,24,imageSize);
            if(U32(rsds,0)!=0x53445352||U32(rsds,20)==0)throw new InvalidOperationException();
            signature=BitConverter.ToString(rsds,4,16).Replace("-","").ToLowerInvariant()+":"+U32(rsds,20);
        }
        if(signature==null)throw new InvalidOperationException();
        return signature;
    }
}
