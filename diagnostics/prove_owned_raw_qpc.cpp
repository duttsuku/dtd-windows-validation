// An independent native raw-QPC calibration, with no app or logger changes.
// "anchor" burns one owned thread for ~35 ms, outside all measured phases.
// "verify" consumes an immutable caller-pinned merged ETL and publishes counts only.
#include "owned_etl_path.hpp"
#include "kernel_stack_payload.hpp"
#include <evntrace.h>
#include <evntcons.h>
#include <cwchar>
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <limits>
#include <cstdlib>

namespace {
using U=unsigned long long;
constexpr GUID perf{0xce1dbfb4,0x137e,0x4da6,{0x87,0xb0,0x3f,0x59,0xaa,0x10,0x2c,0xbc}};
constexpr GUID thread{0x3d6fa8d1,0xfe05,0x11d0,{0x9d,0xda,0x00,0xc0,0x4f,0xd7,0xba,0x7c}};
struct Anchor {
    U pid{},tid{},before{},work_begin{},work_end{},after{};
    unsigned starts{},ends{},samples{},inside{};
};
Anchor first,last;
U hz{},started{};
unsigned buffers{},profile_rows{},bad_layout{};
bool failed{};
bool same(const GUID& a,const GUID& b){return std::memcmp(&a,&b,sizeof a)==0;}
bool number(const wchar_t* x,U& v){
    if(!x||!*x)return false;
    for(auto p=x;*p;++p)if(*p<L'0'||*p>L'9')return false;
    wchar_t* e=nullptr;errno=0;v=std::wcstoull(x,&e,10);
    return !errno&&e&&!*e&&v>0&&v<=0x7fffffffffffffffULL;
}
U qpc(){LARGE_INTEGER t{};return QueryPerformanceCounter(&t)&&t.QuadPart>0?static_cast<U>(t.QuadPart):0;}
U frequency(){LARGE_INTEGER t{};return QueryPerformanceFrequency(&t)&&t.QuadPart>0?static_cast<U>(t.QuadPart):0;}
int fail(const char* why){
    std::printf("{\"status\":\"raw_qpc_anchor_unverified\",\"reason\":\"%s\",\"profile_rows\":%u,"
                "\"layout_rejects\":%u,\"inside_pre\":%u,\"inside_post\":%u,"
                "\"lifetime_pre\":%u,\"lifetime_post\":%u}\n",why,profile_rows,bad_layout,first.inside,last.inside,
                first.starts+first.ends,last.starts+last.ends);
    return 2;
}
DWORD WINAPI anchor_spin(void* ptr) {
    auto& a=*static_cast<Anchor*>(ptr);
    a.tid=GetCurrentThreadId();
    a.work_begin=qpc();
    if(!a.work_begin||!hz)return 1;
    volatile U sink=1;
    for(U n=0; n<100000000; ++n) {
        sink=sink*1664525+1013904223;
        if((n&511)==0) {
            a.work_end=qpc();
            if(a.work_end>a.work_begin&&a.work_end-a.work_begin>=hz*35/1000) break;
        }
    }
    (void)sink;
    return a.work_end>a.work_begin&&a.work_end-a.work_begin>=hz*35/1000?0:1;
}
int emit() {
    hz=frequency();Anchor a{};a.pid=GetCurrentProcessId();a.before=qpc();
    if(!hz||!a.before)return fail("anchor_clock");
    DWORD tid=0;
    HANDLE h=CreateThread(nullptr,0,anchor_spin,&a,0,&tid);
    if(!h)return fail("anchor_thread");
    if(WaitForSingleObject(h,2000)!=WAIT_OBJECT_0)std::exit(fail("anchor_timeout"));
    Sleep(40);a.after=qpc();DWORD code=1;
    const bool ok=GetExitCodeThread(h,&code)&&!code&&a.tid==tid;
    CloseHandle(h);
    if(!ok||a.before>a.work_begin||a.work_begin>=a.work_end||a.work_end>a.after||
       a.after-a.before>hz/2) return fail("anchor_duration");
    // PRIVATE capture into parent variables only; never write this stdout to console.
    std::printf("{\"status\":\"private_raw_qpc_anchor\",\"frequency\":%llu,\"pid\":%llu,\"tid\":%llu,"
                "\"before\":%llu,\"work_begin\":%llu,\"work_end\":%llu,\"after\":%llu}\n",
                hz,a.pid,a.tid,a.before,a.work_begin,a.work_end,a.after);
    return 0;
}
bool input(wchar_t** args,Anchor& a){
    return number(args[0],a.pid)&&a.pid<=UINT32_MAX&&number(args[1],a.tid)&&a.tid<=UINT32_MAX&&
           number(args[2],a.before)&&number(args[3],a.work_begin)&&number(args[4],a.work_end)&&
           number(args[5],a.after)&&a.before<=a.work_begin&&a.work_begin<a.work_end&&a.work_end<=a.after&&
           a.after-a.before<=hz/2;
}
void observe_thread(Anchor& a,U pid,U tid,U q,unsigned op) {
    if(tid!=a.tid||q<a.before||q>a.after)return;
    if(pid!=a.pid){failed=true;return;}
    if(op==1&&q<=a.work_begin)++a.starts;
    else if(op==2&&q>=a.work_end)++a.ends;
    else failed=true;
}
void observe_sample(Anchor& a,U tid,U q) {
    if(tid!=a.tid||q<a.before||q>a.after)return;
    ++a.samples;
    if(q>=a.work_begin&&q<=a.work_end)++a.inside;
}
void WINAPI event(PEVENT_RECORD r){
    if(!r||failed)return;
    const auto& e=r->EventHeader;
    const auto q=static_cast<U>(e.TimeStamp.QuadPart);
    if(q<first.before||q>last.after)return;
    const auto op=e.EventDescriptor.Opcode;
    const auto p=static_cast<const unsigned char*>(r->UserData);
    const auto n=r->UserDataLength;
    if(same(e.ProviderId,perf)&&op==46) {
        ++profile_rows;
        // x64 classic SampledProfile: pointer, uint32 TID, optional count/reserved DWORD.
        if(!p||(n!=12&&n!=16)||!dtd_export::little(p,8)){++bad_layout;return;}
        const auto tid=dtd_export::little(p+8,4);
        observe_sample(first,tid,q);observe_sample(last,tid,q);
    } else if(same(e.ProviderId,thread)&&(op==1||op==2)) {
        // Version >=2 classic Thread events begin with payload PID and TID.
        if(!p||n<8||e.EventDescriptor.Version<2){++bad_layout;return;}
        const auto pid=dtd_export::little(p,4),tid=dtd_export::little(p+4,4);
        observe_thread(first,pid,tid,q,op);observe_thread(last,pid,tid,q,op);
    }
}
ULONG WINAPI buffer(PEVENT_TRACE_LOGFILEW b){
    if(!b||b->LogfileHeader.EventsLost||b->LogfileHeader.BuffersLost||++buffers>524288||
       GetTickCount64()-started>40000)failed=true;
    return failed?FALSE:TRUE;
}
bool sufficient(const Anchor& a){return a.starts==1&&a.ends==1&&a.inside>=2&&a.samples>=a.inside;}
}
int wmain(int argc,wchar_t** argv) {
    if(argc==2&&std::wcscmp(argv[1],L"anchor")==0)return emit();
    if(argc!=18||std::wcscmp(argv[1],L"verify")!=0)return fail("arguments");
    U phase_begin{},phase_end{};
    if(!number(argv[3],hz)||hz!=frequency()||hz>10000000000ULL||
       !number(argv[4],phase_begin)||!number(argv[5],phase_end)||
       !input(argv+6,first)||!input(argv+12,last)||first.tid==last.tid||
       first.after>=phase_begin||phase_begin>=phase_end||phase_end>=last.before)
        return fail("anchor_brackets");
    dtd_trace::OwnedTrace source;
    if(!source.open(argv[2],true))return fail("owned_path");
    auto path=source.path;EVENT_TRACE_LOGFILEW f{};
    f.LogFileName=path.data();
    f.ProcessTraceMode=PROCESS_TRACE_MODE_EVENT_RECORD|PROCESS_TRACE_MODE_RAW_TIMESTAMP;
    f.EventRecordCallback=event;f.BufferCallback=buffer;
    auto h=OpenTraceW(&f);
    if(h==INVALID_PROCESSTRACE_HANDLE)return fail("open_trace");
    const auto& b=f.LogfileHeader;
    if(b.ReservedFlags!=1||b.PerfFreq.QuadPart<=0||static_cast<U>(b.PerfFreq.QuadPart)!=hz||
       b.PointerSize!=8||b.EventsLost||b.BuffersLost||b.BuffersWritten==0||
       b.StartTime.QuadPart<=0||b.EndTime.QuadPart<=b.StartTime.QuadPart) {
        CloseTrace(h);return fail("header_clock_or_loss");
    }
    started=GetTickCount64();
    const auto processed=ProcessTrace(&h,1,nullptr,nullptr);
    const auto closed=CloseTrace(h);
    if(processed!=ERROR_SUCCESS||closed!=ERROR_SUCCESS||!buffers||failed)return fail("consume_or_lifetime");
    if(bad_layout)return fail("event_layout");
    if(!sufficient(first)||!sufficient(last))return fail("anchor_events_missing");
    std::printf("{\"status\":\"raw_qpc_anchors_verified\",\"inside_pre\":%u,\"inside_post\":%u}\n",first.inside,last.inside);
    return 0;
}
