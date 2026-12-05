#pragma once
#ifndef DTD_VALIDATION_VMD_MULTISECTION
#error Private multi-section caller tape only.
#endif
#include <Windows.h>
#include <cstdint>
#include <cstring>
namespace mikudancestudio::vmd_multi_caller {
#pragma pack(push,1)
struct Head {
    char magic[8],nonce[32];
    std::uint32_t pid,tid,frame,dirty,physics_pending,camera_mode;
    std::int64_t frequency,stamp;
};
#pragma pack(pop)
static_assert(sizeof(Head)==80);
inline void write_after_import(int frame,bool dirty,bool physics_pending,bool camera_mode) noexcept {
    if(frame!=37)return;
    wchar_t flag[2]{},nonce[33]{},path[1024]{};
    if(GetEnvironmentVariableW(L"DTD_VMD_MULTI_TAPE",flag,2)!=1||flag[0]!=L'1'||
       GetEnvironmentVariableW(L"DTD_VMD_MULTI_NONCE",nonce,33)!=32)
        return;
    const DWORD l=GetEnvironmentVariableW(L"DTD_VMD_MULTI_OUTPUT",path,1024);
    if(l<4||l+7>=1024||path[1]!=L':'||path[2]!=L'\\')return;
    // Waited on synchronously only by the joined runner; no other path resolution.
    const DWORD attr=GetFileAttributesW(path);
    if(attr==INVALID_FILE_ATTRIBUTES||(attr&(FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DIRECTORY)))return;
    LARGE_INTEGER hz{},now{};
    if(!QueryPerformanceFrequency(&hz)||hz.QuadPart<=0||!QueryPerformanceCounter(&now)||now.QuadPart<=0)return;
    Head h{{'D','T','D','V','M','C','0','1'},{},GetCurrentProcessId(),GetCurrentThreadId(),
            37,dirty?1u:0u,physics_pending?1u:0u,camera_mode?1u:0u,hz.QuadPart,now.QuadPart};
    bool any=false;
    for(unsigned i=0;i<32;++i){
        const auto c=nonce[i];
        if(!((c>=L'0'&&c<=L'9')||(c>=L'a'&&c<=L'f')))return;
        h.nonce[i]=static_cast<char>(c);any|=c!=L'0';
    }
    if(!any)return;
    constexpr wchar_t suffix[]=L".caller";
    std::memcpy(path+l,suffix,sizeof suffix);
    const HANDLE out=CreateFileW(path,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(out==INVALID_HANDLE_VALUE)return;
    constexpr char seal[8]={'D','T','D','V','C','E','N','D'};
    DWORD got{};
    if(WriteFile(out,&h,sizeof h,&got,nullptr)&&got==sizeof h&&FlushFileBuffers(out))
        (void)WriteFile(out,seal,sizeof seal,&got,nullptr);
    CloseHandle(out);
}
}
