// Windows AMD64; sanitized aggregate only, never leaves a private frame spool.
#include "owned_etl_path.hpp"
#include "native_profile_payload.hpp"
#include "classify_owned_leaf.hpp"
#include <evntrace.h>
#include <evntcons.h>
#include <tdh.h>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <cerrno>
#include <climits>
#include <cstring>
namespace {
using U=dtd_leaf::U;
constexpr GUID prof{0xce1dbfb4,0x137e,0x4da6,{0x87,0xb0,0x3f,0x59,0xaa,0x10,0x2c,0xbc}};
constexpr GUID thread{0x3d6fa8d1,0xfe05,0x11d0,{0x9d,0xda,0x00,0xc0,0x4f,0xd7,0xba,0x7c}};
constexpr GUID image{0x2cb15d1d,0x5fc1,0x11d2,{0xab,0xe1,0x00,0xa0,0xc9,0x11,0xf5,0x18}};
dtd_leaf::Gate g;
unsigned buffers{},layouts{};
const char* first_layout="none";
ULONGLONG begin_ms{};
bool failed{};
constexpr ULONG MAX_BUFFERS=524288;
bool same(const GUID& a,const GUID& b){return std::memcmp(&a,&b,sizeof a)==0;}
bool parse(const wchar_t* p,U& out){
    if(!p||!*p)return false;
    for(auto q=p;*q;++q)if(*q<L'0'||*q>L'9')return false;
    wchar_t* end=nullptr;errno=0;out=std::wcstoull(p,&end,10);
    return !errno&&end&&!*end;
}
void miss(const char* which){if(!layouts)first_layout=which;++layouts;}
void WINAPI event(PEVENT_RECORD r) {
    if(!r||failed)return;
    const auto& e=r->EventHeader;
    const auto q=static_cast<U>(e.TimeStamp.QuadPart);
    if(q<g.trace_begin||q>=g.trace_end)return;
    const auto op=e.EventDescriptor.Opcode,ver=e.EventDescriptor.Version;
    const auto* p=static_cast<const unsigned char*>(r->UserData);
    const auto n=r->UserDataLength;
    const bool width64=(e.Flags&EVENT_HEADER_FLAG_64_BIT_HEADER)&&!(e.Flags&EVENT_HEADER_FLAG_32_BIT_HEADER);
    if(same(e.ProviderId,prof)&&op==46&&g.lo<=q&&q<g.hi) {
        dtd_export::Profile a{};
        if(!dtd_export::profile_v2(p,n,ver,width64,a)){miss("profile");return;}
        if(!a.non_process)g.profile(q,a.tid,a.ip);
    } else if(same(e.ProviderId,thread)&&(op==1||op==2)) {
        dtd_export::ThreadIds a{};
        if(!dtd_export::amd64_thread_ids(p,n,ver,width64,a)){miss("thread");return;}
        g.lifetime(q,a.pid,a.tid,op==1);
    } else if(same(e.ProviderId,image)&&(op==10||op==2)&&q<g.hi) {
        if(!p||!width64||n<20||ver<2){miss("image");return;}
        const auto pid=dtd_export::little(p+16,4);
        if(pid!=g.app)return;
        const auto base=dtd_export::little(p,8),size=dtd_export::little(p+8,8);
        if(!base||(op==10&&!size)){miss("image");return;}
        g.image(q,pid,base,size,op==10);
    }
    if(g.observed>250000)failed=true;
}
ULONG WINAPI buffer(PEVENT_TRACE_LOGFILEW b) {
    if(!b||b->LogfileHeader.EventsLost||b->LogfileHeader.BuffersLost||
       ++buffers>MAX_BUFFERS||GetTickCount64()-begin_ms>40000)failed=true;
    return failed?FALSE:TRUE;
}
int fail(const char* r){
    std::printf("{\"status\":\"owned_profile_leaf_unverified\",\"reason\":\"%s\","
                "\"first_layout\":\"%s\",\"layout_rejects\":%u,\"buffers\":%u}\n",
                r,first_layout,layouts,buffers);
    return 2;
}
void bins(const std::array<U,dtd_leaf::N>& a) {
    constexpr const char* names[]={"warp","dx9","ntdll","vcomp","dtd","dxgi","other","unknown"};
    std::putchar('{');
    for(unsigned i=0;i<dtd_leaf::N;i++)std::printf("%s\"%s\":%llu",i?",":"",names[i],static_cast<unsigned long long>(a[i]));
    std::putchar('}');
}
}
int wmain(int argc,wchar_t** argv) {
    // token,pid,hz,trace start/end,stopped start/end,TID count,TIDs,module count,
    // repeat each module: base,size,group number, confidence(1=name candidate;2=exact image).
    if(argc<11||argc>93)return fail("arguments");
    U hz{},nt{},nm{};
    if(!parse(argv[2],g.app)||g.app>UINT32_MAX||!parse(argv[3],hz)||!hz||
       !parse(argv[4],g.trace_begin)||!parse(argv[5],g.trace_end)||!parse(argv[6],g.lo)||
       !parse(argv[7],g.hi)||!parse(argv[8],nt)||nt<1||nt>16||argc<10+static_cast<int>(nt))return fail("arguments");
    g.nt=static_cast<unsigned>(nt);
    for(unsigned i=0;i<g.nt;i++)if(!parse(argv[9+i],g.tids[i].id))return fail("arguments");
    const auto m0=9+g.nt;
    if(!parse(argv[m0],nm)||nm>16||argc!=static_cast<int>(m0+1+4*nm))return fail("arguments");
    g.nm=static_cast<unsigned>(nm);
    for(unsigned i=0;i<g.nm;i++) {
        U b{},s{},c{},conf{};
        const auto k=m0+1+4*i;
        if(!parse(argv[k],b)||!parse(argv[k+1],s)||!parse(argv[k+2],c)||c>=dtd_leaf::Unknown||
           !parse(argv[k+3],conf)||conf<1||conf>2)return fail("arguments");
        g.mods[i].base=b;g.mods[i].size=s;g.mods[i].group=static_cast<unsigned>(c);g.mods[i].confidence=static_cast<unsigned>(conf);
    }
    if(!g.valid()||(g.trace_end-g.trace_begin)/hz>180)return fail("bounds");
    dtd_trace::OwnedTrace owned;
    if(!owned.open(argv[1],true))return fail("owned_path");
    auto path=owned.path;
    EVENT_TRACE_LOGFILEW f{};
    f.LogFileName=path.data();f.ProcessTraceMode=PROCESS_TRACE_MODE_EVENT_RECORD|PROCESS_TRACE_MODE_RAW_TIMESTAMP;
    f.EventRecordCallback=event;f.BufferCallback=buffer;
    auto h=OpenTraceW(&f);
    if(h==INVALID_PROCESSTRACE_HANDLE)return fail("open_trace");
    const auto& info=f.LogfileHeader;LARGE_INTEGER pc{};
    if(info.ReservedFlags!=1||info.PointerSize!=8||info.PerfFreq.QuadPart<=0||
       static_cast<U>(info.PerfFreq.QuadPart)!=hz||!QueryPerformanceFrequency(&pc)||static_cast<U>(pc.QuadPart)!=hz||
       info.EventsLost||info.BuffersLost||!info.BuffersWritten||info.StartTime.QuadPart<=0||
       info.EndTime.QuadPart<=info.StartTime.QuadPart){CloseTrace(h);return fail("header_clock_or_loss");}
    begin_ms=GetTickCount64();
    const auto result=ProcessTrace(&h,1,nullptr,nullptr),closed=CloseTrace(h);
    if(result!=ERROR_SUCCESS||closed!=ERROR_SUCCESS||failed||!buffers)return fail("consume_or_bound");
    if(layouts)return fail("event_layout");
    const auto o=g.finish();
    if(!o.observed)return fail("no_profile_rows");
    std::printf("{\"status\":\"owned_profile_leaf_counts\",\"profile_rows\":%llu,\"unverified_generation_rows\":%llu,"
                "\"unknown_image_rows\":%llu,\"verified_generations\":%u,\"verified_modules\":%u,"
                "\"candidate_modules\":%u,\"trusted_leaf\":",static_cast<unsigned long long>(o.observed),
                static_cast<unsigned long long>(o.ineligible),static_cast<unsigned long long>(o.unknown),
                o.good_generations,o.proof_modules,o.candidate_modules);
    bins(o.trusted);std::fputs(",\"candidate_leaf\":",stdout);bins(o.candidate);
    std::puts("}");
    return 0;
}
