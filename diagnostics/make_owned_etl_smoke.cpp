#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <evntrace.h>
#include <evntprov.h>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cwchar>

// A single user-mode provider on a new runner-owned session. No system provider.
static constexpr GUID provider={0xb94cb270,0x1f95,0x4732,{0xae,0x97,0xd9,0x38,0xf6,0x1c,0x05,0x83}};
struct OwnedProperties {
    EVENT_TRACE_PROPERTIES data{};
    wchar_t session[96]{};
    wchar_t path[MAX_PATH]{};
};
struct Run {
    OwnedProperties p{};
    TRACEHANDLE session{};
    REGHANDLE reg{};
    bool started{};
    bool close() {
        if (reg) { EventUnregister(reg); reg=0; }
        if (!started) return true;
        started=false;
        return ControlTraceW(session,p.session,&p.data,EVENT_TRACE_CONTROL_STOP)==ERROR_SUCCESS;
    }
    ~Run() { close(); }
};
int wmain(int argc,wchar_t** argv) {
    if (argc!=3 || std::wcslen(argv[1])>=96 || std::wcslen(argv[2])>=MAX_PATH) return 1;
    Run x;
    wcscpy_s(x.p.session,argv[1]); wcscpy_s(x.p.path,argv[2]);
    auto& p=x.p.data;
    p.Wnode.BufferSize=sizeof(x.p);
    p.Wnode.Flags=WNODE_FLAG_TRACED_GUID;
    p.Wnode.ClientContext=1;
    p.BufferSize=64; p.MinimumBuffers=4; p.MaximumBuffers=16;
    p.MaximumFileSize=8; p.LogFileMode=EVENT_TRACE_FILE_MODE_SEQUENTIAL;
    p.LoggerNameOffset=offsetof(OwnedProperties,session); p.LogFileNameOffset=offsetof(OwnedProperties,path);
    const auto opened=StartTraceW(&x.session,x.p.session,&p);
    if(opened!=ERROR_SUCCESS){std::printf("owned_smoke_start_win32=%lu\n",opened);return 2;}
    x.started=true;
    if(EventRegister(&provider,nullptr,nullptr,&x.reg)!=ERROR_SUCCESS) return 3;
    if(EnableTraceEx2(x.session,&provider,EVENT_CONTROL_CODE_ENABLE_PROVIDER,4,1,0,1000,nullptr)!=ERROR_SUCCESS) return 4;
    for(unsigned i=0;i<20&&!EventProviderEnabled(x.reg,4,1);++i) Sleep(20);
    if(!EventProviderEnabled(x.reg,4,1))return 5;
    const EVENT_DESCRIPTOR desc{1,0,0,4,0,0,1};
    for(std::uint32_t i=0;i<32;++i){
        EVENT_DATA_DESCRIPTOR data{};
        EventDataDescCreate(&data,&i,sizeof(i));
        if(EventWrite(x.reg,&desc,1,&data)!=ERROR_SUCCESS) return 6;
    }
    if (!x.close()) return 7;
    std::puts("sealed_owned_user_events=32");
    return 0;
}
