// Standalone Windows SDK, x64 console. Reads finalized ETL only; no sessions created.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <evntrace.h>
#include <evntcons.h>
#include <cstdint>
#include <cstdio>
#include <cwchar>
#include <string>
#include "etl_loss_contract.hpp"

namespace {
struct File {
    HANDLE h=INVALID_HANDLE_VALUE;
    ~File(){if(h!=INVALID_HANDLE_VALUE) CloseHandle(h);}
    explicit operator bool() const noexcept {return h!=INVALID_HANDLE_VALUE;}
};
bool equal_ordinal(const std::wstring& a,const std::wstring& b) {
    return CompareStringOrdinal(a.c_str(),-1,b.c_str(),-1,TRUE)==CSTR_EQUAL;
}
std::wstring final_name(HANDLE h) {
    wchar_t name[1024]{};
    const DWORD n=GetFinalPathNameByHandleW(h,name,1024,FILE_NAME_NORMALIZED|VOLUME_NAME_DOS);
    return n>0&&n<1024?std::wstring(name,n):std::wstring();
}
bool regular(HANDLE h,bool directory) {
    BY_HANDLE_FILE_INFORMATION i{};
    if(!GetFileInformationByHandle(h,&i)) return false;
    return !(i.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DEVICE)) &&
           (((i.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)!=0)==directory);
}
bool guid_leaf(const wchar_t* s) {
    constexpr wchar_t prefix[]=L"dtd-cpu-";
    if(std::wcslen(s)!=40 || std::wcsncmp(s,prefix,8)!=0) return false;
    for(unsigned i=8;i<40;++i)
        if (!((s[i]>=L'0'&&s[i]<=L'9')||(s[i]>=L'a'&&s[i]<=L'f'))) return false;
    return true;
}
bool env_eq(const wchar_t* k,const wchar_t* wanted) {
    wchar_t b[48]{};
    const DWORD n=GetEnvironmentVariableW(k,b,48);
    return n>0&&n<48&&std::wcscmp(b,wanted)==0;
}
dtd_etl::Header header(const TRACE_LOGFILE_HEADER& h) {
    return {h.StartTime.QuadPart,h.EndTime.QuadPart,h.BuffersWritten,h.EventsLost,h.BuffersLost,h.PointerSize};
}
struct ReaderState {
    dtd_etl::Header first{},last{};
    ULONGLONG start_tick{};
    std::uint32_t seen{};
    bool bounded=true,consistent=true;
};
ReaderState state; // One file, one ProcessTrace call on the main consumer thread.
ULONG WINAPI on_buffer(PEVENT_TRACE_LOGFILEW b) {
    ++state.seen;
    if(!b||state.seen>524288||GetTickCount64()-state.start_tick>30000) {
        state.bounded=false;
        return FALSE;
    }
    const auto h=header(b->LogfileHeader);
    if(!dtd_etl::finalized(h)||h.start!=state.first.start||h.end!=state.first.end||
       h.written!=state.first.written||h.pointer_size!=state.first.pointer_size) state.consistent=false;
    const auto seen_events=state.last.events;
    const auto seen_buffers=state.last.buffers;
    state.last=h;
    if(seen_events>h.events) state.last.events=seen_events;
    if(seen_buffers>h.buffers) state.last.buffers=seen_buffers;
    return TRUE;
}
void WINAPI ignore_event(PEVENT_RECORD) { }
const char* reason(dtd_etl::Reason r) {
    switch(r){
        case dtd_etl::Reason::ok:return "both_zero";
        case dtd_etl::Reason::positive_counter:return "positive_counter";
        case dtd_etl::Reason::unowned_file:return "unowned_file";
        case dtd_etl::Reason::open_failed:return "open_failed";
        case dtd_etl::Reason::incomplete_header:return "incomplete_header";
        case dtd_etl::Reason::consumption_failed:return "consumption_failed";
        case dtd_etl::Reason::consumption_limit:return "consumption_limit";
        case dtd_etl::Reason::inconsistent_header:return "inconsistent_header";
        case dtd_etl::Reason::close_failed:return "close_failed";
    }
    return "unknown";
}
int emit(const char* source,dtd_etl::Observation o) {
    const auto result=dtd_etl::assess(o);
    using dtd_etl::Status;
    const auto events=o.first.events>o.last.events?o.first.events:o.last.events;
    const auto buffers=o.first.buffers>o.last.buffers?o.first.buffers:o.last.buffers;
    std::printf("{\"schema\":1,\"method\":\"open_trace\",\"source\":\"%s\",\"status\":\"%s\",\"reason\":\"%s\",\"events_lost\":",
                source,result.status==Status::verified?"verified":result.status==Status::lost?"lost":"unknown",reason(result.reason));
    if(result.status==Status::unknown) std::printf("null,\"buffers_lost\":null}\n");
    else std::printf("%u,\"buffers_lost\":%u}\n",static_cast<unsigned>(events),static_cast<unsigned>(buffers));
    return result.status==Status::verified?0:result.status==Status::lost?3:2;
}
}
int wmain(int argc,wchar_t** argv) {
    dtd_etl::Observation o{};
    if(argc!=3) return emit("unknown",o);
    const bool kernel=std::wcscmp(argv[2],L"kernel")==0;
    if(!kernel&&std::wcscmp(argv[2],L"merged")!=0) return emit("unknown",o);
    const char* source=kernel?"kernel":"merged";
    if(!guid_leaf(argv[1]) || !env_eq(L"GITHUB_ACTIONS",L"true") ||
       !env_eq(L"RUNNER_OS",L"Windows") || !env_eq(L"RUNNER_ENVIRONMENT",L"github-hosted")) return emit(source,o);
    // File path is reconstructed from the runner's local temp root, owned
    // GUID syntax and a fixed filename. Never accept a caller-supplied ETL path.
    wchar_t runner_temp[512]{};
    const DWORD n=GetEnvironmentVariableW(L"RUNNER_TEMP",runner_temp,512);
    if(n<3||n>=512||!((runner_temp[0]>=L'A'&&runner_temp[0]<=L'Z')||(runner_temp[0]>=L'a'&&runner_temp[0]<=L'z'))||
       runner_temp[1]!=L':'||runner_temp[2]!=L'\\') return emit(source,o);
    std::wstring root(runner_temp,n);
    while(root.size()>3&&root.back()==L'\\') root.pop_back();
    if(root.size()<=3) return emit(source,o);
    const auto dir=root+L"\\"+argv[1];
    const auto leaf=kernel?L"kernel.etl":L"cpu.etl";
    const auto path=dir+L"\\"+leaf;
    constexpr DWORD read_share=FILE_SHARE_READ|FILE_SHARE_WRITE;
    constexpr DWORD direct_directory=FILE_FLAG_BACKUP_SEMANTICS|FILE_FLAG_OPEN_REPARSE_POINT;
    File parent{CreateFileW(root.c_str(),FILE_READ_ATTRIBUTES,read_share,nullptr,OPEN_EXISTING,direct_directory,nullptr)};
    File child{CreateFileW(dir.c_str(),FILE_READ_ATTRIBUTES,read_share,nullptr,OPEN_EXISTING,direct_directory,nullptr)};
    if(!parent||!child||!regular(parent.h,true)||!regular(child.h,true)) return emit(source,o);
    const auto base=final_name(parent.h);
    if(base.empty()||!equal_ordinal(final_name(child.h),base+L"\\"+argv[1])) return emit(source,o);
    // Keep a read share only: concurrent writes/replacement must fail.
    File file{CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT,nullptr)};
    LARGE_INTEGER size{};
    if(!file||!regular(file.h,false)||!equal_ordinal(final_name(file.h),base+L"\\"+argv[1]+L"\\"+leaf)||
       !GetFileSizeEx(file.h,&size)||size.QuadPart<64||size.QuadPart>256LL*1024*1024) return emit(source,o);
    o.owned=true;
    EVENT_TRACE_LOGFILEW trace{};
    auto trace_path=path;
    trace.LogFileName=trace_path.data();
    trace.ProcessTraceMode=PROCESS_TRACE_MODE_EVENT_RECORD;
    trace.EventRecordCallback=ignore_event;
    trace.BufferCallback=on_buffer;
    TRACEHANDLE handle=OpenTraceW(&trace);
    if(handle==INVALID_PROCESSTRACE_HANDLE) return emit(source,o);
    o.opened=true;
    o.first=header(trace.LogfileHeader);
    state.first=o.first;
    state.start_tick=GetTickCount64();
    if(dtd_etl::finalized(o.first)) {
        o.consumed=ProcessTrace(&handle,1,nullptr,nullptr)==ERROR_SUCCESS;
        o.bounded=state.bounded;
        o.buffers_seen=state.seen;
        o.last=state.last;
        if(!state.consistent) o.last.start=0;
    }
    o.closed=CloseTrace(handle)==ERROR_SUCCESS;
    return emit(source,o);
}
