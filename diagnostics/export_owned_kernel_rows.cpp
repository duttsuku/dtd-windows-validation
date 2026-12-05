// Offline x64 producer for a private owned ETL spool. No new ETW session.
#include "owned_etl_path.hpp"
#include "kernel_stack_payload.hpp"
#include <evntrace.h>
#include <evntcons.h>
#include <tdh.h>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <cerrno>
#include <cstring>
#include <string>
#include <vector>
#include <algorithm>

namespace {
constexpr GUID perf{0xce1dbfb4,0x137e,0x4da6,{0x87,0xb0,0x3f,0x59,0xaa,0x10,0x2c,0xbc}};
constexpr GUID thread{0x3d6fa8d1,0xfe05,0x11d0,{0x9d,0xda,0x00,0xc0,0x4f,0xd7,0xba,0x7c}};
constexpr GUID image{0x2cb15d1d,0x5fc1,0x11d2,{0xab,0xe1,0x00,0xa0,0xc9,0x11,0xf5,0x18}};
constexpr GUID stack{0xdef2fe46,0x7bd6,0x4b80,{0xbd,0x94,0xf5,0x7f,0xe2,0x0d,0x0c,0xe3}};
constexpr std::size_t max_rows=100000;
constexpr unsigned long long max_spool=12ULL*1024*1024;
struct State {
    HANDLE out=INVALID_HANDLE_VALUE;
    std::uint32_t pid{};
    unsigned long long low{},high{},bytes{};
    std::vector<std::uint32_t> tids;
    std::size_t rows{},warnings{},buffers{};
    ULONGLONG tick{};
    bool failed{};
} s;
bool same(REFGUID a,REFGUID b) noexcept {return std::memcmp(&a,&b,sizeof(GUID))==0;}
bool u64(const wchar_t* x,unsigned long long& out) {
    if(!x||!*x)return false;
    for(auto p=x;*p;++p)if(*p<L'0'||*p>L'9')return false;
    wchar_t* tail=nullptr; errno=0; out=std::wcstoull(x,&tail,10);
    return errno==0&&tail&&!*tail&&out>0&&out<=0x7fffffffffffffffULL;
}
bool tracked(unsigned long long id) {
    return id<=UINT32_MAX&&std::binary_search(s.tids.begin(),s.tids.end(),static_cast<std::uint32_t>(id));
}
bool in_range(unsigned long long q){return s.low<=q&&q<s.high;}
bool get(PEVENT_RECORD r,const wchar_t* name,unsigned long long& value,ULONG required=0,ULONG* size_out=nullptr) {
    PROPERTY_DATA_DESCRIPTOR d{};
    d.PropertyName=reinterpret_cast<ULONGLONG>(name); d.ArrayIndex=ULONG_MAX;
    ULONG size{};
    if(TdhGetPropertySize(r,0,nullptr,1,&d,&size)!=ERROR_SUCCESS||
       (required&&size!=required)||(size!=1&&size!=4&&size!=8))return false;
    unsigned char u[8]{};
    if(TdhGetProperty(r,0,nullptr,1,&d,size,u)!=ERROR_SUCCESS)return false;
    value=dtd_export::little(u,size);
    if(size_out)*size_out=size;
    return true;
}
bool write(const char* line,std::size_t n) {
    if(!n||s.rows>=max_rows||s.bytes+n>max_spool){s.failed=true;return false;}
    DWORD done{};
    if(!WriteFile(s.out,line,static_cast<DWORD>(n),&done,nullptr)||done!=n){s.failed=true;return false;}
    s.bytes+=n; ++s.rows; return true;
}
template<class... A> void row(const char* fmt,A... args) {
    char b[300]{};
    const int n=std::snprintf(b,sizeof b,fmt,args...);
    if(n<=0||static_cast<std::size_t>(n)>=sizeof b) {s.failed=true;return;}
    write(b,static_cast<std::size_t>(n));
}
void event_impl(PEVENT_RECORD r) {
    if(s.failed||!r) return;
    const auto& e=r->EventHeader;
    const auto op=e.EventDescriptor.Opcode;
    const auto raw=static_cast<unsigned long long>(e.TimeStamp.QuadPart);
    unsigned long long tid{},a{},b{},c{},d{};
    if(same(e.ProviderId,perf)&&op==46&&in_range(raw)) {
        if(!get(r,L"ThreadId",tid,4)){++s.warnings;return;}
        if(!tracked(tid))return;
        if(!get(r,L"InstructionPointer",a,8)||!a){++s.warnings;return;}
        row("{\"type\":\"sample\",\"qpc\":%llu,\"tid\":%llu,\"ip\":%llu}\n",raw,tid,a);
        return;
    }
    if(same(e.ProviderId,stack)&&op==32) {
        if(!get(r,L"EventTimeStamp",a,8)){if(in_range(raw))++s.warnings;return;}
        if(!in_range(a))return;
        if(!get(r,L"StackProcess",b,4)||!get(r,L"StackThread",tid,4)){++s.warnings;return;}
        if(b!=s.pid||!tracked(tid))return;
        ULONG width{};
        if(!get(r,L"Stack1",c,0,&width)){++s.warnings;return;}
        dtd_export::Stack decoded;
        if(!dtd_export::stack_walk(static_cast<const unsigned char*>(r->UserData),r->UserDataLength,width,
                                   a,static_cast<std::uint32_t>(b),static_cast<std::uint32_t>(tid),c,decoded)){
            ++s.warnings;return;
        }
        std::string line="{\"type\":\"stack\",\"qpc\":"+std::to_string(a)+",\"pid\":"+std::to_string(b)+
                         ",\"tid\":"+std::to_string(tid)+",\"frames\":[";
        for(std::size_t i=0;i<decoded.count;++i) {
            if(i)line+=",";
            line+=std::to_string(decoded.frames[i]);
        }
        line+="]}\n";
        write(line.data(),line.size());
        return;
    }
    if(!in_range(raw))return;
    if(same(e.ProviderId,image)&&(op==10||op==2||op==3||op==4)) {
        if(!get(r,L"ProcessId",a,4)){++s.warnings;return;}
        if(a!=s.pid)return;
        if(!get(r,L"ImageBase",b,8)||!get(r,L"ImageSize",c,8)||!b||!c){
            ++s.warnings;return;
        }
        const char* type=op==10?"image_load":op==2?"image_unload":"image_rundown";
        row("{\"type\":\"%s\",\"qpc\":%llu,\"pid\":%llu,\"base\":%llu,\"size\":%llu}\n",
            type,raw,a,b,c);
        return;
    }
    if(!same(e.ProviderId,thread))return;
    if(op==36) {
        if(!get(r,L"NewThreadId",a,4)||!get(r,L"OldThreadId",b,4)){++s.warnings;return;}
        if(!tracked(a)&&!tracked(b))return;
        if(!get(r,L"OldThreadState",c,1)){++s.warnings;return;}
        // Redact other TIDs from the private spool, including idle as zero.
        row("{\"type\":\"cswitch\",\"qpc\":%llu,\"new\":%llu,\"old\":%llu,\"state\":%llu}\n",
            raw,tracked(a)?a:0ULL,tracked(b)?b:0ULL,c);
    } else if(op==50) {
        if(!get(r,L"TThreadId",tid,4)){++s.warnings;return;}
        if(!tracked(tid))return;
        if(!get(r,L"Flag",a,1)){++s.warnings;return;}
        row("{\"type\":\"ready\",\"qpc\":%llu,\"tid\":%llu,\"flags\":%llu}\n",raw,tid,a);
    } else if(op==1||op==2||op==3||op==4) {
        if(!get(r,L"ProcessId",a,4)||!get(r,L"TThreadId",tid,4)){++s.warnings;return;}
        // Retain a foreign birth/death matching a tracked TID; the consumer
        // must reject reuse rather than silently marking the app worker.
        if(!tracked(tid))return;
        if(op==1&&!get(r,L"Win32StartAddr",d,8)){++s.warnings;return;}
        const char* type=op==1?"thread_start":op==2?"thread_end":"thread_rundown";
        row("{\"type\":\"%s\",\"qpc\":%llu,\"pid\":%llu,\"tid\":%llu,\"start_ip\":%llu}\n",
            type,raw,a,tid,d);
    }
}
void WINAPI on_event(PEVENT_RECORD r) {
    // Never allow C++ exceptions (e.g. allocation) to cross an SDK callback.
    try {event_impl(r);} catch(...) {s.failed=true;}
}
ULONG WINAPI on_buffer(PEVENT_TRACE_LOGFILEW b) {
    if(!b||b->LogfileHeader.EventsLost||b->LogfileHeader.BuffersLost||
       ++s.buffers>524288||GetTickCount64()-s.tick>40000||s.failed) {
        s.failed=true;return FALSE;
    }
    return TRUE;
}
int fail(){std::puts("{\"status\":\"worker_event_export_unverified\"}");return 2;}
}
int wmain(int argc,wchar_t** argv) {
    if(argc<7||argc>22)return fail();
    // token, pid, QPC freq, enclosing trace-low/wide-high, then tracked TIDs.
    unsigned long long pid{},freq{};
    if(!u64(argv[2],pid)||pid>UINT32_MAX||!u64(argv[3],freq)||!u64(argv[4],s.low)||!u64(argv[5],s.high)||
       s.low>=s.high||(s.high-s.low)/freq>180)return fail();
    s.pid=static_cast<std::uint32_t>(pid);
    for(int i=6;i<argc;++i) {
        unsigned long long t{};
        if(!u64(argv[i],t)||t>UINT32_MAX)return fail();
        s.tids.push_back(static_cast<std::uint32_t>(t));
    }
    std::sort(s.tids.begin(),s.tids.end());
    if(std::adjacent_find(s.tids.begin(),s.tids.end())!=s.tids.end())return fail();
    dtd_trace::OwnedTrace source;
    if(!source.open(argv[1],true))return fail();
    auto path=source.path;
    EVENT_TRACE_LOGFILEW f{};
    f.LogFileName=path.data();
    f.ProcessTraceMode=PROCESS_TRACE_MODE_EVENT_RECORD|PROCESS_TRACE_MODE_RAW_TIMESTAMP;
    f.EventRecordCallback=on_event; f.BufferCallback=on_buffer;
    TRACEHANDLE handle=OpenTraceW(&f);
    if(handle==INVALID_PROCESSTRACE_HANDLE)return fail();
    const auto& h=f.LogfileHeader;
    LARGE_INTEGER qpc{};
    if(h.StartTime.QuadPart<=0||h.EndTime.QuadPart<=h.StartTime.QuadPart||h.BuffersWritten==0||
       h.PointerSize!=8||h.EventsLost||h.BuffersLost||h.ReservedFlags!=1||
       h.PerfFreq.QuadPart<=0||static_cast<unsigned long long>(h.PerfFreq.QuadPart)!=freq||
       !QueryPerformanceFrequency(&qpc)||static_cast<unsigned long long>(qpc.QuadPart)!=freq){
        CloseTrace(handle);return fail();
    }
    // This sidecar is private and must never be attached to a public job artifact.
    const auto out=path.substr(0,path.find_last_of(L'\\')+1)+L"worker-events.jsonl";
    s.out=CreateFileW(out.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(s.out==INVALID_HANDLE_VALUE){CloseTrace(handle);return fail();}
    s.tick=GetTickCount64();
    const auto processed=ProcessTrace(&handle,1,nullptr,nullptr);
    const auto closed=CloseTrace(handle);
    const bool flushed=FlushFileBuffers(s.out)!=FALSE;
    CloseHandle(s.out);
    if(processed!=ERROR_SUCCESS||closed!=ERROR_SUCCESS||!flushed||s.failed||s.rows==0||s.warnings||s.buffers==0){
        DeleteFileW(out.c_str());return fail();
    }
    std::printf("{\"status\":\"private_worker_rows_exported\",\"rows\":%llu}\n",static_cast<unsigned long long>(s.rows));
    return 0;
}
