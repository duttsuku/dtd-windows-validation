// Query-only helper: prove NT Kernel Logger still points to this run's raw ETL.
#include "owned_etl_path.hpp"
#include <evntrace.h>
#include <array>
#include <cstddef>
#include <cstdio>

int wmain(int argc,wchar_t** argv) {
    if(argc!=2||!dtd_trace::token_ok(argv[1])||
       !dtd_trace::runner_env(L"GITHUB_ACTIONS",L"true")||
       !dtd_trace::runner_env(L"RUNNER_OS",L"Windows")||
       !dtd_trace::runner_env(L"RUNNER_ENVIRONMENT",L"github-hosted")) return 2;
    wchar_t tmp[512]{};
    const DWORD n=GetEnvironmentVariableW(L"RUNNER_TEMP",tmp,512);
    if(n<4||n>=512||tmp[1]!=L':'||tmp[2]!=L'\\') return 2;
    auto root=std::wstring(tmp,n);
    while(root.size()>3&&root.back()==L'\\') root.pop_back();
    const auto expected=root+L"\\"+argv[1]+L"\\kernel.etl";

    struct Scratch { EVENT_TRACE_PROPERTIES props; wchar_t logger[512]; wchar_t logfile[1024]; };
    Scratch q{};
    q.props.Wnode.BufferSize=sizeof q;
    q.props.LoggerNameOffset=offsetof(Scratch,logger);
    q.props.LogFileNameOffset=offsetof(Scratch,logfile);
    if(ControlTraceW(0,L"NT Kernel Logger",&q.props,EVENT_TRACE_CONTROL_QUERY)!=ERROR_SUCCESS) return 2;
    const auto* bytes=reinterpret_cast<const unsigned char*>(&q);
    const auto byte_offset=q.props.LogFileNameOffset;
    if(byte_offset<sizeof(EVENT_TRACE_PROPERTIES)||byte_offset>=sizeof q||byte_offset%alignof(wchar_t)!=0)
        return 2;
    const auto* recorded=reinterpret_cast<const wchar_t*>(bytes+byte_offset);
    const auto capacity=(sizeof q-byte_offset)/sizeof(wchar_t);
    std::size_t len=0;
    while(len<capacity&&recorded[len]) ++len;
    if(len==0||len==capacity||!dtd_trace::exact_i(expected,std::wstring(recorded,len))) return 2;
    std::puts("{\"status\":\"owned_session_path_matches\"}");
    return 0;
}
