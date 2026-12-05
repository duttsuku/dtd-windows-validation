#pragma once
// Disposable-only, request-driven semantics. Never reads write-only VB.
#include <Windows.h>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <cwchar>
#include <initializer_list>

namespace dtd_uv_edit {
struct Capture;
inline thread_local Capture* current{};
inline std::uint32_t bits(float x) noexcept {
    std::uint32_t u; std::memcpy(&u,&x,sizeof u); return u;
}
struct Context {
    wchar_t dir[MAX_PATH]{};
    wchar_t model[256]{};
    char nonce[33]{};
    LARGE_INTEGER hz{};
    unsigned completed{};
    bool active{};
    Context() noexcept {
        const DWORD d=GetEnvironmentVariableW(L"DTD_OWNED_UV_EDIT_DIR",dir,MAX_PATH);
        const DWORD m=GetEnvironmentVariableW(L"DTD_PMX_UV_TAPE_FIXTURE",model,256);
        wchar_t n[33]{};
        if(!d||d>=MAX_PATH||!m||m>=256||GetEnvironmentVariableW(L"DTD_PMX_UV_TAPE_NONCE",n,33)!=32||
           !QueryPerformanceFrequency(&hz)||hz.QuadPart<=0)return;
        for(unsigned i=0;i<32;++i) {
            if(!((n[i]>=L'0'&&n[i]<=L'9')||(n[i]>=L'a'&&n[i]<=L'f')))return;
            nonce[i]=static_cast<char>(n[i]);
        }
        active=true;
    }
};
inline Context& ctx() noexcept {static Context c;return c;}
inline bool path(wchar_t (&out)[MAX_PATH],const wchar_t* dir,const wchar_t* leaf) noexcept {
    const int n=std::swprintf(out,MAX_PATH,L"%ls\\%ls",dir,leaf);
    return n>0&&n<MAX_PATH;
}
inline bool qpc(LONGLONG& v) noexcept {
    LARGE_INTEGER q{}; if(!QueryPerformanceCounter(&q)||q.QuadPart<=0)return false;
    v=q.QuadPart;return true;
}
inline bool atomic_row(const wchar_t* temp,const wchar_t* final,const char* data,DWORD n) noexcept {
    HANDLE h=CreateFileW(temp,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(h==INVALID_HANDLE_VALUE)return false;
    DWORD wrote{};const bool ok=WriteFile(h,data,n,&wrote,nullptr)!=FALSE&&wrote==n;
    CloseHandle(h);
    if(ok&&MoveFileExW(temp,final,0))return true;
    DeleteFileW(temp);return false;
}
struct Capture {
    LONGLONG start{};
    unsigned step{},frame{},mask{},workers{};
    HWND window{};
    std::array<std::uint32_t,4> weights{};
    std::array<std::uint32_t,32> cpu{},packed{};
    bool duplicate{},active{};

    template<class Model>
    void begin(const Model& model,HWND h,int fr,bool eligible) noexcept {
        auto& c=ctx();
        if(!eligible||!c.active||c.completed>=6||current||!h||GetForegroundWindow()!=h||
           fr<0||fr>12000||model.vertexCount!=16256||model.pmxAdditionalUvCount!=2||model.morphCount!=4||
           !model.pmxVertices||!model.morphs||std::wcscmp(model.path,c.model)!=0||
           std::strcmp(model.morphs[1].name,"UVCase1")!=0||model.morphs[1].type!=5||
           std::strcmp(model.morphs[2].name,"UVCase2")!=0||model.morphs[2].type!=4)return;
        DWORD p{};const DWORD tid=GetWindowThreadProcessId(h,&p);
        if(tid!=GetCurrentThreadId()||p!=GetCurrentProcessId())return;
        wchar_t req[MAX_PATH]{};
        if(!path(req,c.dir,L"uv-edit.req"))return;
        HANDLE f=CreateFileW(req,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(f==INVALID_HANDLE_VALUE)return;
        DWORD got{};char s[2]{};
        const bool read=ReadFile(f,s,2,&got,nullptr)!=FALSE;CloseHandle(f);
        if(!read||got!=1||s[0]!=static_cast<char>('0'+c.completed))return;
        step=c.completed;frame=static_cast<unsigned>(fr);window=h;
        for(unsigned k=0;k<weights.size();++k)weights[k]=bits(model.morphs[k].value);
        for(unsigned k=0;k<weights.size();++k) {
            const auto want=(step==1&&k==2)||(step==4&&k==1)?0x3f000000u:0u;
            if(weights[k]!=want)return;
        }
        if(!qpc(start))return;
        for(unsigned vertex=0;vertex<4;++vertex)
            for(unsigned family=0;family<2;++family)
                for(unsigned comp=0;comp<4;++comp)
                   cpu[8*vertex+4*family+comp]=bits(model.pmxVertices[vertex].additionalUvByComponent[comp][family]);
        current=this;active=true;
    }
    ~Capture(){if(current==this)current=nullptr;}
    void finish(long mainResult,long edgeResult,int fr,bool stopped) noexcept {
        if(!active||current!=this)return;
        current=nullptr;active=false;
        auto& c=ctx();
        LONGLONG end{};
        if(!stopped||fr!=static_cast<int>(frame)||GetForegroundWindow()!=window||!qpc(end)||end<=start)return;
        wchar_t leaf[24]{},out[MAX_PATH]{},temp[MAX_PATH]{};
        if(std::swprintf(leaf,_countof(leaf),L"uv-edit-%u.csv",step)<=0||
           !path(out,c.dir,leaf)||!path(temp,c.dir,L"uv-edit.tmp"))return;
        char b[1024]{};
        int n=std::snprintf(b,sizeof b,"uv_edit_v1,%s,%lu,%lu,%lld,%u,%u,%lld,%lld,%08x,%08x,%08x,%u,%u",
            c.nonce,static_cast<unsigned long>(GetCurrentProcessId()),static_cast<unsigned long>(GetCurrentThreadId()),
            static_cast<long long>(c.hz.QuadPart),step,frame,static_cast<long long>(start),static_cast<long long>(end),
            static_cast<unsigned>(mainResult),static_cast<unsigned>(edgeResult),mask,duplicate?1u:0u,workers);
        for(const auto* row:{&weights[0],&cpu[0],&packed[0]}) {
            const unsigned size=row==&weights[0]?4u:32u;
            for(unsigned i=0;i<size;++i) {
                if(n<=0||static_cast<unsigned>(n)>=sizeof b-10)return;
                const int k=std::snprintf(b+n,sizeof b-static_cast<unsigned>(n),",%08x",row[i]);
                if(k!=9)return;
                n+=k;
            }
        }
        if(n<=0||static_cast<unsigned>(n)>=sizeof b-1)return;
        b[n++]='\n';
        if(atomic_row(temp,out,b,static_cast<DWORD>(n)))++c.completed;
    }
};
inline void store(unsigned vertex,std::size_t family,std::size_t comp,float value) noexcept {
    auto* c=current; // UI-thread TLS; never shared with OpenMP workers or app instances.
    if(!c||vertex>=4||family>=2||comp>=4)return;
    const unsigned off=8*vertex+4*static_cast<unsigned>(family)+static_cast<unsigned>(comp);
    const unsigned b=1u<<off;
    if(c->mask&b)c->duplicate=true;
    c->mask|=b;c->packed[off]=bits(value);
}
}
