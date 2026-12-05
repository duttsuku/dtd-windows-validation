// Offline x64 producer for a private owned ETL spool. No new ETW session.
#include "owned_etl_path.hpp"
#include "kernel_stack_payload.hpp"
#include "native_profile_payload.hpp"
#include <evntrace.h>
#include <evntcons.h>
#include <tdh.h>
#include <array>
#include <cstdio>
#include <cstdlib>
#include <cerrno>
#include <climits>
#include <cstring>
#include <cwchar>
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
    unsigned long long low{},high{},phase_low{},phase_high{},bytes{};
    std::vector<std::uint32_t> tids;
    std::size_t rows{},warnings{},buffers{};
    ULONGLONG tick{};
    bool failed{},profile_only{},raw_profile_stack{};
    const char* reason="none";
    const char* first_field="none";
    std::size_t samples{};
} s;
bool same(REFGUID a,REFGUID b) noexcept {return std::memcmp(&a,&b,sizeof(GUID))==0;}
bool u64(const wchar_t* x,unsigned long long& out) {
    if(!x||!*x)return false;
    for(auto p=x;*p;++p)if(*p<L'0'||*p>L'9')return false;
    wchar_t* tail=nullptr; errno=0; out=std::wcstoull(x,&tail,10);
    return errno==0&&tail&&!*tail&&out>0&&out<=0x7fffffffffffffffULL;
}
void failure(const char* reason) {
    if(!s.failed){s.reason=reason;s.failed=true;}
}
void missing(const char* field) {
    if(!s.warnings)s.first_field=field;
    ++s.warnings;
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
    if(!n||s.rows>=max_rows||s.bytes+n>max_spool){failure("row_or_spool_limit");return false;}
    DWORD done{};
    if(!WriteFile(s.out,line,static_cast<DWORD>(n),&done,nullptr)||done!=n){failure("spool_write");return false;}
    s.bytes+=n; ++s.rows; return true;
}
template<class... A> void row(const char* fmt,A... args) {
    char b[300]{};
    const int n=std::snprintf(b,sizeof b,fmt,args...);
    if(n<=0||static_cast<std::size_t>(n)>=sizeof b) {failure("row_format");return;}
    write(b,static_cast<std::size_t>(n));
}
bool raw_phase(unsigned long long q){return s.phase_low<=q&&q<s.phase_high;}
bool retained(unsigned long long q,unsigned long long tid) {
    // Same deterministic filter for sample and stack independently of event
    // order. One eighth expected; public counts refer to this subset only.
    auto x=q^(tid*0x9e3779b97f4a7c15ULL);
    x=(x^(x>>30))*0xbf58476d1ce4e5b9ULL;
    x=(x^(x>>27))*0x94d049bb133111ebULL;
    return ((x^(x>>31))&7ULL)==0;
}
void raw_profile_stack(PEVENT_RECORD r) {
    const auto& e=r->EventHeader;
    const auto op=e.EventDescriptor.Opcode;
    const auto ver=e.EventDescriptor.Version;
    const auto q=static_cast<unsigned long long>(e.TimeStamp.QuadPart);
    const auto* p=static_cast<const unsigned char*>(r->UserData);
    const auto n=r->UserDataLength;
    const bool width64=(e.Flags&EVENT_HEADER_FLAG_64_BIT_HEADER)&&!(e.Flags&EVENT_HEADER_FLAG_32_BIT_HEADER);
    if(same(e.ProviderId,perf)&&op==46&&raw_phase(q)) {
        dtd_export::Profile a{};
        if(!dtd_export::profile_v2(p,n,ver,width64,a)){missing("profile_raw_layout");return;}
        if(!tracked(a.tid)||a.non_process||!retained(q,a.tid))return;
        ++s.samples;
        row("{\"type\":\"sample\",\"qpc\":%llu,\"tid\":%u,\"ip\":%llu}\n",q,a.tid,
            static_cast<unsigned long long>(a.ip));
    } else if(same(e.ProviderId,stack)&&op==32) {
        if(!p||n<16){if(raw_phase(q))missing("stack_raw_prefix");return;}
        const auto origin=dtd_export::little(p,8);
        const auto tid=dtd_export::little(p+12,4);
        if(!raw_phase(origin)||dtd_export::little(p+8,4)!=s.pid||!tracked(tid)||!retained(origin,tid))return;
        dtd_export::Stack a{};
        if(!dtd_export::amd64_full_stack(p,n,ver,width64,a)){missing("stack_raw_layout");return;}
        std::string line="{\"type\":\"stack\",\"qpc\":"+std::to_string(a.timestamp)+",\"pid\":"+std::to_string(a.pid)+
                         ",\"tid\":"+std::to_string(a.tid)+",\"frames\":[";
        for(std::size_t i=0;i<a.count;++i) {if(i)line+=",";line+=std::to_string(a.frames[i]);}
        line+="]}\n";
        write(line.data(),line.size());
    } else if(same(e.ProviderId,image)&&(op==10||op==2)&&in_range(q)) {
        // Classic AMD64 ImageLoad: 2 native pointers followed by PID.
        if(!p||!width64||n<20||ver<2){missing("image_raw_layout");return;}
        const auto pid=dtd_export::little(p+16,4);
        if(pid!=s.pid)return;
        const auto base=dtd_export::little(p,8),size=dtd_export::little(p+8,8);
        if(!base||(op==10&&!size)){missing("image_raw_fields");return;}
        row("{\"type\":\"%s\",\"qpc\":%llu,\"pid\":%llu,\"base\":%llu,\"size\":%llu}\n",
            op==10?"image_load":"image_unload",q,static_cast<unsigned long long>(pid),
            static_cast<unsigned long long>(base),static_cast<unsigned long long>(size?size:1));
    } else if(same(e.ProviderId,thread)&&(op==1||op==2)&&in_range(q)) {
        dtd_export::ThreadIds a{};
        if(!dtd_export::amd64_thread_ids(p,n,ver,width64,a)){missing("thread_raw_layout");return;}
        if(!tracked(a.tid))return;
        row("{\"type\":\"%s\",\"qpc\":%llu,\"pid\":%u,\"tid\":%u}\n",
            op==1?"thread_start":"thread_end",q,a.pid,a.tid);
    }
}
void event_impl(PEVENT_RECORD r) {
    if(s.failed||!r) return;
    if(s.raw_profile_stack){raw_profile_stack(r);return;}
    const auto& e=r->EventHeader;
    const auto op=e.EventDescriptor.Opcode;
    const auto raw=static_cast<unsigned long long>(e.TimeStamp.QuadPart);
    unsigned long long tid{},a{},b{},c{},d{};
    if(same(e.ProviderId,perf)&&op==46&&in_range(raw)) {
        if(!get(r,L"ThreadId",tid,4)){missing("profile_tid");return;}
        if(!tracked(tid))return;
        if(!get(r,L"InstructionPointer",a,8)||!a){missing("profile_ip");return;}
        ++s.samples;
        row("{\"type\":\"sample\",\"qpc\":%llu,\"tid\":%llu,\"ip\":%llu}\n",raw,tid,a);
        return;
    }
    if(s.profile_only) return; // private profile smoke, not attribution
    if(same(e.ProviderId,stack)&&op==32) {
        if(!get(r,L"EventTimeStamp",a,8)){if(in_range(raw))missing("stack_timestamp");return;}
        if(!in_range(a))return;
        if(!get(r,L"StackProcess",b,4)){missing("stack_pid");return;}
        if(!get(r,L"StackThread",tid,4)){missing("stack_tid");return;}
        if(b!=s.pid||!tracked(tid))return;
        ULONG width{};
        if(!get(r,L"Stack1",c,0,&width)){missing("stack_first_frame");return;}
        dtd_export::Stack decoded;
        if(!dtd_export::stack_walk(static_cast<const unsigned char*>(r->UserData),r->UserDataLength,width,
                                   a,static_cast<std::uint32_t>(b),static_cast<std::uint32_t>(tid),c,decoded)){
            missing("stack_payload");return;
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
        if(!get(r,L"ProcessId",a,4)){missing("image_pid");return;}
        if(a!=s.pid)return;
        if(!get(r,L"ImageBase",b,8)||!b){missing("image_base");return;}
        if(!get(r,L"ImageSize",c,8)||!c){missing("image_size");return;}
        const char* type=op==10?"image_load":op==2?"image_unload":"image_rundown";
        row("{\"type\":\"%s\",\"qpc\":%llu,\"pid\":%llu,\"base\":%llu,\"size\":%llu}\n",
            type,raw,a,b,c);
        return;
    }
    if(!same(e.ProviderId,thread))return;
    if(op==36) {
        if(!get(r,L"NewThreadId",a,4)){missing("cswitch_new_tid");return;}
        if(!get(r,L"OldThreadId",b,4)){missing("cswitch_old_tid");return;}
        if(!tracked(a)&&!tracked(b))return;
        if(!get(r,L"OldThreadState",c,1)){missing("cswitch_old_state");return;}
        // Redact other TIDs from the private spool, including idle as zero.
        row("{\"type\":\"cswitch\",\"qpc\":%llu,\"new\":%llu,\"old\":%llu,\"state\":%llu}\n",
            raw,tracked(a)?a:0ULL,tracked(b)?b:0ULL,c);
    } else if(op==50) {
        if(!get(r,L"TThreadId",tid,4)){missing("ready_tid");return;}
        if(!tracked(tid))return;
        if(!get(r,L"Flag",a,1)){missing("ready_flags");return;}
        row("{\"type\":\"ready\",\"qpc\":%llu,\"tid\":%llu,\"flags\":%llu}\n",raw,tid,a);
    } else if(op==1||op==2||op==3||op==4) {
        if(!get(r,L"ProcessId",a,4)){missing("thread_pid");return;}
        if(!get(r,L"TThreadId",tid,4)){missing("thread_tid");return;}
        // Retain a foreign birth/death matching a tracked TID; the consumer
        // must reject reuse rather than silently marking the app worker.
        if(!tracked(tid))return;
        if(op==1&&!get(r,L"Win32StartAddr",d,8)){missing("thread_win32_start");return;}
        const char* type=op==1?"thread_start":op==2?"thread_end":"thread_rundown";
        row("{\"type\":\"%s\",\"qpc\":%llu,\"pid\":%llu,\"tid\":%llu,\"start_ip\":%llu}\n",
            type,raw,a,tid,d);
    }
}
void WINAPI on_event(PEVENT_RECORD r) {
    // Never allow C++ exceptions (e.g. allocation) to cross an SDK callback.
    try {event_impl(r);} catch(...) {failure("callback_exception");}
}
ULONG WINAPI on_buffer(PEVENT_TRACE_LOGFILEW b) {
    if(!b)failure("null_buffer");
    else if(b->LogfileHeader.EventsLost||b->LogfileHeader.BuffersLost)failure("buffer_loss");
    else if(++s.buffers>524288)failure("buffer_limit");
    else if(GetTickCount64()-s.tick>40000)failure("buffer_timeout");
    return s.failed?FALSE:TRUE;
}
int fail(const char* reason){
    std::printf("{\"status\":\"worker_event_export_unverified\",\"reason\":\"%s\","
                "\"first_field\":\"%s\",\"field_failures\":%llu,\"rows\":%llu,"
                "\"profile_samples\":%llu,\"buffers\":%llu}\n",
                reason,s.first_field,static_cast<unsigned long long>(s.warnings),
                static_cast<unsigned long long>(s.rows),static_cast<unsigned long long>(s.samples),
                static_cast<unsigned long long>(s.buffers));
    return 2;
}
}
int wmain(int argc,wchar_t** argv) {
    if(argc>1&&std::wcscmp(argv[1],L"--profile-only")==0){s.profile_only=true;--argc;++argv;}
    if(argc>1&&std::wcscmp(argv[1],L"--raw-profile-stack")==0){s.raw_profile_stack=true;--argc;++argv;}
    if(argc<7||argc>22||(s.profile_only&&s.raw_profile_stack))return fail("arguments");
    // token, pid, QPC freq, enclosing trace-low/wide-high, then tracked TIDs.
    unsigned long long pid{},freq{};
    if(!u64(argv[2],pid)||pid>UINT32_MAX||!u64(argv[3],freq)||!u64(argv[4],s.low)||!u64(argv[5],s.high)||
       s.low>=s.high||(s.high-s.low)/freq>180)return fail("arguments");
    s.pid=static_cast<std::uint32_t>(pid);
    int first_tid=6;
    if(s.raw_profile_stack) {
        if(argc<9||!u64(argv[6],s.phase_low)||!u64(argv[7],s.phase_high)||
           s.phase_low<=s.low||s.phase_high>=s.high||s.phase_high<=s.phase_low)return fail("arguments");
        first_tid=8;
    }
    for(int i=first_tid;i<argc;++i) {
        unsigned long long t{};
        if(!u64(argv[i],t)||t>UINT32_MAX)return fail("arguments");
        s.tids.push_back(static_cast<std::uint32_t>(t));
    }
    std::sort(s.tids.begin(),s.tids.end());
    if(std::adjacent_find(s.tids.begin(),s.tids.end())!=s.tids.end())return fail("arguments");
    dtd_trace::OwnedTrace source;
    if(!source.open(argv[1],true))return fail("owned_path");
    auto path=source.path;
    EVENT_TRACE_LOGFILEW f{};
    f.LogFileName=path.data();
    f.ProcessTraceMode=PROCESS_TRACE_MODE_EVENT_RECORD|PROCESS_TRACE_MODE_RAW_TIMESTAMP;
    f.EventRecordCallback=on_event; f.BufferCallback=on_buffer;
    TRACEHANDLE handle=OpenTraceW(&f);
    if(handle==INVALID_PROCESSTRACE_HANDLE)return fail("open_trace");
    const auto& h=f.LogfileHeader;
    LARGE_INTEGER qpc{};
    const char* header_error=nullptr;
    if(h.StartTime.QuadPart<=0||h.EndTime.QuadPart<=h.StartTime.QuadPart||h.BuffersWritten==0)
        header_error="header_unsealed";
    else if(h.EventsLost||h.BuffersLost)header_error="header_loss";
    else if(h.PointerSize!=8)header_error="header_pointer_width";
    else if(h.ReservedFlags!=1)header_error="header_clock_kind";
    else if(h.PerfFreq.QuadPart<=0||static_cast<unsigned long long>(h.PerfFreq.QuadPart)!=freq||
            !QueryPerformanceFrequency(&qpc)||static_cast<unsigned long long>(qpc.QuadPart)!=freq)
        header_error="header_clock_frequency";
    if(header_error){CloseTrace(handle);return fail(header_error);}
    // This sidecar is private and must never be attached to a public job artifact.
    const auto out=path.substr(0,path.find_last_of(L'\\')+1)+(s.raw_profile_stack?L"worker-raw-profile-stack.jsonl":s.profile_only?L"worker-profile-only.jsonl":L"worker-events.jsonl");
    s.out=CreateFileW(out.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(s.out==INVALID_HANDLE_VALUE){CloseTrace(handle);return fail("spool_create");}
    s.tick=GetTickCount64();
    const auto processed=ProcessTrace(&handle,1,nullptr,nullptr);
    const auto closed=CloseTrace(handle);
    const bool flushed=FlushFileBuffers(s.out)!=FALSE;
    CloseHandle(s.out);
    const char* reason=s.failed?s.reason:
        processed!=ERROR_SUCCESS?"consume_trace":
        closed!=ERROR_SUCCESS?"close_trace":
        !flushed?"spool_flush":
        s.warnings?"missing_event_field":
        !s.buffers?"no_buffers":
        !s.samples?"no_profile_samples":
        !s.rows?"no_rows":nullptr;
    if(reason){DeleteFileW(out.c_str());return fail(reason);}
    std::printf("{\"status\":\"%s\",\"rows\":%llu,\"profile_samples\":%llu,\"buffers\":%llu}\n",
                s.raw_profile_stack?"private_raw_profile_stack_exported":s.profile_only?"private_profile_only_rows_exported":"private_worker_rows_exported",
                static_cast<unsigned long long>(s.rows),static_cast<unsigned long long>(s.samples),
                static_cast<unsigned long long>(s.buffers));
    return 0;
}
