using System;
using System.IO;
using System.Runtime.InteropServices;

// Owned Windows validation only. A bounded PE-header and code-slice identity
// witness for a disk image already verified by Authenticode. Not a PDB resolver.
public static class DtdSignedMappedSlice {
    [DllImport("kernel32.dll",SetLastError=true)] static extern IntPtr OpenProcess(uint a, bool inherit, uint pid);
    [DllImport("kernel32.dll",SetLastError=true)] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll",SetLastError=true)]
    static extern bool ReadProcessMemory(IntPtr h,IntPtr a,[Out] byte[] b,UIntPtr n,out UIntPtr got);
    static uint U32(byte[] b,int p){return BitConverter.ToUInt32(b,p);}
    static ushort U16(byte[] b,int p){return BitConverter.ToUInt16(b,p);}
    static byte[] Disk(FileStream src,long p,int n) {
        if (p<0||n<1||n>16384||p>src.Length-n) throw new IOException();
        var b=new byte[n];src.Position=p;int read=0;
        while(read<n){int x=src.Read(b,read,n-read);if(x<=0)throw new IOException();read+=x;}
        return b;
    }
    static bool Same(IntPtr h,long map,uint va,byte[] disk,int bytes) {
        if ((long)va+disk.Length>bytes) return false;
        var b=new byte[disk.Length];UIntPtr n;
        if(!ReadProcessMemory(h,new IntPtr(checked(map+va)),b,new UIntPtr((uint)b.Length),out n)||
            n.ToUInt64()!=(ulong)b.Length) return false;
        for(int i=0;i<b.Length;i++)if(b[i]!=disk[i])return false;
        return true;
    }
    public static string Check(uint pid,long map,int bytes,FileStream disk) {
        if(pid==0||map<0x10000||bytes<4096||bytes>128*1024*1024||disk==null||
           disk.Length<4096||disk.Length>128*1024*1024)return "invalid_scope";
        var h=OpenProcess(0x410,false,pid);
        if(h==IntPtr.Zero)return "process_read_unavailable";
        try {
            byte[] dos=Disk(disk,0,64);
            uint pe=U32(dos,60);
            if(U16(dos,0)!=0x5A4D||pe<64||pe>4096)return "pe_layout_unverified";
            byte[] nt=Disk(disk,pe,24);
            int sections=U16(nt,6),opt=U16(nt,20);
            if(U32(nt,0)!=0x4550||U16(nt,4)!=0x8664||sections<1||sections>96||opt<112||opt>512)
                return "pe_layout_unverified";
            int header=(int)pe+24+opt+40*sections;
            byte[] fileHeader=Disk(disk,0,header);
            if(U16(fileHeader,(int)pe+24)!=0x20b||U32(fileHeader,(int)pe+24+56)!=(uint)bytes)
                return "pe_layout_unverified";
            if(!Same(h,map,0,fileHeader,bytes))return "mapped_header_differs";
            for(int j=0;j<sections;j++) {
                int pos=(int)pe+24+opt+j*40;
                uint virt=U32(fileHeader,pos+8), va=U32(fileHeader,pos+12);
                uint rawSize=U32(fileHeader,pos+16),rawAt=U32(fileHeader,pos+20);
                uint flags=U32(fileHeader,pos+36);
                if((flags&0x20000000)==0) continue;
                uint length=Math.Min(rawSize,virt);
                if(va==0||rawAt<header||length<1024||(long)va+length>bytes||(long)rawAt+length>disk.Length)continue;
                uint[] offsets={64,length/3,2*(length/3)};
                foreach(uint at in offsets)if(!Same(h,map,va+at,Disk(disk,(long)rawAt+at,96),bytes))
                    return "mapped_code_differs";
                return "signed_image_slices_match";
            }
            return "executable_section_unavailable";
        } catch { return "proof_failed"; }
        finally { CloseHandle(h); }
    }
}
