#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#define NOMINMAX
#include <windows.h>
#include <processsnapshot.h>
#include <tlhelp32.h>
#include <array>
#include <vector>
#include <string>
#include <sstream>
#include <algorithm>
#include <cstdint>
#include <cwchar>
#include <climits>
#if !defined(_M_X64)
#error native x64 only
#endif

using U=std::uint64_t;
struct H {HANDLE h{};~H(){if(h&&h!=INVALID_HANDLE_VALUE)CloseHandle(h);}};
struct S {HPSS h{};~S(){if(h)PssFreeSnapshot(GetCurrentProcess(),h);}};
struct M {HPSSWALK h{};~M(){if(h)PssWalkMarkerFree(h);}};
static U ft(FILETIME x){return (U(x.dwHighDateTime)<<32)|x.dwLowDateTime;}
static U qpc(){LARGE_INTEGER v{};return QueryPerformanceCounter(&v)?v.QuadPart:0;}
static U number(const wchar_t* x){U n=0; if(!*x)return 0;for(;*x;++x){if(*x<L'0'||*x>L'9'||n>(ULLONG_MAX-9)/10)return 0;n=n*10+(*x-L'0');}return n;}
static bool env_is(const wchar_t* name,const wchar_t* value){wchar_t buf[40]{};return GetEnvironmentVariableW(name,buf,DWORD(std::size(buf)))&&wcscmp(buf,value)==0;}
struct Mod{
    std::uintptr_t lo,hi;unsigned category;
    bool operator==(const Mod& v)const{return lo==v.lo&&hi==v.hi&&category==v.category;}
};
static constexpr std::array<const wchar_t*,16> known={
    L"mikudancestudio.exe",L"ntdll.dll",L"vcomp140.dll",L"d3d9.dll",L"d3d9on12.dll",
    L"d3d10warp.dll",L"d3d12warp.dll",L"dxgi.dll",L"d3d11.dll",L"d3d12.dll",L"dxcore.dll",
    L"kernel32.dll",L"kernelbase.dll",L"ucrtbase.dll",L"user32.dll",L"win32u.dll"};
static std::vector<Mod> modules(DWORD pid) {
    H h{CreateToolhelp32Snapshot(TH32CS_SNAPMODULE,pid)};std::vector<Mod> out;
    if(h.h==INVALID_HANDLE_VALUE)return out;
    MODULEENTRY32W e{};e.dwSize=sizeof(e);
    if(!Module32FirstW(h.h,&e))return out;
    do {
        auto i=std::find_if(known.begin(),known.end(),[&](auto n){return !_wcsicmp(e.szModule,n);});
        if(i==known.end())continue;
        const auto lo=reinterpret_cast<std::uintptr_t>(e.modBaseAddr);
        if(!lo||!e.modBaseSize||lo+e.modBaseSize<=lo)return {};
        out.push_back({lo,lo+e.modBaseSize,unsigned(i-known.begin())+1});
    }while(Module32NextW(h.h,&e));
    if(GetLastError()!=ERROR_NO_MORE_FILES)return {};
    std::sort(out.begin(),out.end(),[](const Mod&a,const Mod&b){return a.lo<b.lo;});
    if(out.empty()||std::none_of(out.begin(),out.end(),[](Mod m){return m.category==1;}))return {};
    for(std::size_t i=1;i<out.size();++i)if(out[i-1].hi>out[i].lo)return {};
    return out;
}

int wmain(int argc,wchar_t** argv){
    if(argc!=5||!env_is(L"GITHUB_ACTIONS",L"true")||!env_is(L"RUNNER_ENVIRONMENT",L"github-hosted"))return 2;
    const U p=number(argv[1]), birth=number(argv[2]);if(!p||p>MAXDWORD||!birth)return 2;
    const auto pid=DWORD(p);
    H h{OpenProcess(PROCESS_QUERY_INFORMATION|PROCESS_VM_READ|SYNCHRONIZE,FALSE,pid)};if(!h.h)return 3;
    wchar_t image[32768]{};DWORD n=DWORD(std::size(image));
    FILETIME b{},e{},k{},u{};
    if(!QueryFullProcessImageNameW(h.h,0,image,&n)||_wcsicmp(image,argv[3])||
       !GetProcessTimes(h.h,&b,&e,&k,&u)||ft(b)!=birth||WaitForSingleObject(h.h,0)!=WAIT_TIMEOUT)return 3;
    const wchar_t* leaf=wcsrchr(image,L'\\');if(!leaf||_wcsicmp(leaf+1,L"MikuDanceStudio.exe"))return 3;
    auto map=modules(pid);if(map.empty())return 4;
    LARGE_INTEGER freq{};if(!QueryPerformanceFrequency(&freq)||freq.QuadPart<=0)return 4;
    std::ostringstream js;
    js<<"{\"pid\":"<<pid<<",\"birth\":"<<birth<<",\"frequency\":"<<freq.QuadPart<<",\"samples\":[";
    unsigned attempts=0,failed=0,emitted=0;
    for(unsigned j=0;j<48;++j){
        S snap;M walk; const auto begin=qpc();
        const DWORD rc=PssCaptureSnapshot(h.h,PSS_CAPTURE_FLAGS(PSS_CAPTURE_THREADS|PSS_CAPTURE_THREAD_CONTEXT),CONTEXT_CONTROL,&snap.h);
        const auto end=qpc();++attempts;
        if(rc!=ERROR_SUCCESS||!begin||end<begin||PssWalkMarkerCreate(nullptr,&walk.h)!=ERROR_SUCCESS){++failed;Sleep(105+j%31);continue;}
        if(emitted++)js<<',';
        js<<'['<<begin<<','<<end<<",[";
        bool first=true;
        for(unsigned z=0;z<192;++z){
            PSS_THREAD_ENTRY row{};
            const auto w=PssWalkSnapshot(snap.h,PSS_WALK_THREADS,walk.h,&row,sizeof(row));
            if(w==ERROR_NO_MORE_ITEMS)break;
            if(w!=ERROR_SUCCESS||z==191)return 5;
            if(row.ProcessId!=pid||!row.ThreadId||row.ExitStatus!=STILL_ACTIVE||ft(row.CreateTime)<birth||
               !row.ContextRecord||row.SizeOfContextRecord<sizeof(CONTEXT)||
               (row.ContextRecord->ContextFlags&CONTEXT_CONTROL)!=CONTEXT_CONTROL)continue;
            const auto ip=row.ContextRecord->Rip;
            const auto it=std::find_if(map.begin(),map.end(),[&](Mod m){return m.lo<=ip&&ip<m.hi;});
            const auto bucket=it==map.end()?0u:it->category;
            if(!first)js<<',';first=false;
            js<<'['<<row.ThreadId<<','<<ft(row.CreateTime)<<','<<ft(row.UserTime)<<','<<ft(row.KernelTime)<<','<<bucket<<']';
        }
        js<<"]]";
        Sleep(105+j%31);
    }
    if(map!=modules(pid)||WaitForSingleObject(h.h,0)!=WAIT_TIMEOUT||!GetProcessTimes(h.h,&b,&e,&k,&u)||ft(b)!=birth)return 6;
    js<<"],\"attempts\":"<<attempts<<",\"failed\":"<<failed<<"}\n";
    const auto payload=js.str();if(payload.size()>300000)return 7;
    H file{CreateFileW(argv[4],GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr)};
    if(file.h==INVALID_HANDLE_VALUE)return 7;
    DWORD wrote=0;return WriteFile(file.h,payload.data(),DWORD(payload.size()),&wrote,nullptr)&&wrote==payload.size()?0:7;
}
