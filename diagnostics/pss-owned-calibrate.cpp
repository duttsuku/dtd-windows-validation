#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#define NOMINMAX
#include <windows.h>
#include <processsnapshot.h>
#include <tlhelp32.h>
#include <cstdint>
#include <cstdio>
#include <cwchar>
#include <string>
#include <array>
#include <algorithm>

#if !defined(_M_X64)
#error native x64 only
#endif

static std::uint64_t ticks(FILETIME x) {return (std::uint64_t(x.dwHighDateTime)<<32)|x.dwLowDateTime;}
struct Handle {
    HANDLE h{nullptr};
    ~Handle(){if(h&&h!=INVALID_HANDLE_VALUE)CloseHandle(h);}
};
struct Snap { HPSS h{}; ~Snap(){if(h)PssFreeSnapshot(GetCurrentProcess(),h);} };
struct Marker { HPSSWALK h{}; ~Marker(){if(h)PssWalkMarkerFree(h);} };

__declspec(noinline) static int calibration_child() {
    // Bounded CPU-only child self-exits; parent does not suspend or terminate it.
    volatile unsigned x=1;
    const auto deadline=GetTickCount64()+3000;
    while(GetTickCount64()<deadline)
        for(unsigned j=0;j<90000;++j)x=x*1664525u+1013904223u;
    return int(x&0u);
}
int wmain(int argc,wchar_t**argv) {
    if (argc==2 && wcscmp(argv[1],L"--fixed-child")==0) return calibration_child();
    if (argc!=1) return 1;
    wchar_t runner[32]{}, gh[16]{};
    if(!GetEnvironmentVariableW(L"RUNNER_ENVIRONMENT",runner,DWORD(std::size(runner)))||
       wcscmp(runner,L"github-hosted")!=0||
       !GetEnvironmentVariableW(L"GITHUB_ACTIONS",gh,DWORD(std::size(gh)))||wcscmp(gh,L"true")!=0) return 1;
    wchar_t image[32768]{};
    DWORD n=GetModuleFileNameW(nullptr,image,DWORD(std::size(image)));
    if(!n||n>=std::size(image)-1) return 1;
    std::wstring command=L"\""+std::wstring(image)+L"\" --fixed-child";
    STARTUPINFOW si{};si.cb=sizeof(si);
    PROCESS_INFORMATION pi{};
    if(!CreateProcessW(image,command.data(),nullptr,nullptr,FALSE,0,nullptr,nullptr,&si,&pi)) return 1;
    Handle process{pi.hProcess}, thread{pi.hThread};
    FILETIME born{},ex{},kernel{},user{};
    if(!GetThreadTimes(thread.h,&born,&ex,&kernel,&user)||!ticks(born))return 1;
    Sleep(220);
    Handle modules{CreateToolhelp32Snapshot(TH32CS_SNAPMODULE,pi.dwProcessId)};
    MODULEENTRY32W main{}; main.dwSize=sizeof main;
    if(modules.h==INVALID_HANDLE_VALUE||!Module32FirstW(modules.h,&main)||
       _wcsicmp(main.szExePath,image)||!main.modBaseSize)return 1;
    const auto lo=reinterpret_cast<std::uintptr_t>(main.modBaseAddr);
    const auto hi=lo+main.modBaseSize;
    unsigned same=0,owned=0,not_owned=0,failed=0,charged=0;
    DWORD first_error=0;std::array<ULONGLONG,12> duration{};
    std::uint64_t prior=0;
    for(unsigned k=0;k<duration.size();++k){
        Snap snap;Marker walk;
        auto t=GetTickCount64();
        DWORD rc=PssCaptureSnapshot(process.h,PSS_CAPTURE_FLAGS(PSS_CAPTURE_THREADS|PSS_CAPTURE_THREAD_CONTEXT),
                                    CONTEXT_CONTROL,&snap.h);
        duration[k]=GetTickCount64()-t;
        if(rc!=ERROR_SUCCESS){++failed;if(!first_error)first_error=rc;}
        else if(PssWalkMarkerCreate(nullptr,&walk.h)!=ERROR_SUCCESS){++failed;}
        else {
            for(unsigned j=0;j<256;++j){
                PSS_THREAD_ENTRY row{};
                rc=PssWalkSnapshot(snap.h,PSS_WALK_THREADS,walk.h,&row,sizeof row);
                if(rc!=ERROR_SUCCESS)break;
                if(row.ProcessId!=pi.dwProcessId||row.ThreadId!=pi.dwThreadId||
                   row.ExitStatus!=STILL_ACTIVE||ticks(row.CreateTime)!=ticks(born))continue;
                if(!row.ContextRecord||row.SizeOfContextRecord<sizeof(CONTEXT)||
                   (row.ContextRecord->ContextFlags&CONTEXT_CONTROL)!=CONTEXT_CONTROL)break;
                ++same;
                auto cpu=ticks(row.KernelTime)+ticks(row.UserTime);
                if(prior&&cpu>prior)++charged;
                prior=cpu;
                if(row.ContextRecord->Rip>=lo&&row.ContextRecord->Rip<hi)++owned;else ++not_owned;
                break;
            }
        }
        Sleep(73+(k*13)%23);
    }
    DWORD wait=WaitForSingleObject(process.h,4000);
    DWORD ec=1;
    if(wait!=WAIT_OBJECT_0||!GetExitCodeProcess(process.h,&ec)||ec!=0)return 1;
    const auto longest=*std::max_element(duration.begin(),duration.end());
    // Synthetic qualification only: not attributable target execution and not CPU share.
    std::printf("DTD_PSS_CALIBRATION {\"success\":%s,\"captures\":12,\"matched_control\":%u,"
                "\"own_image_ip\":%u,\"other_ip\":%u,\"capture_failed\":%u,"
                "\"cpu_advance_witnesses\":%u,\"coarse_max_ms\":%llu,\"first_error\":%lu}\n",
                same>=8&&owned>=6&&charged>=6?"true":"false",same,owned,not_owned,failed,charged,
                static_cast<unsigned long long>(longest),static_cast<unsigned long>(first_error));
    return 0;
}
