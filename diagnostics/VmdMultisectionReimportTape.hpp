#pragma once
#ifndef DTD_VALIDATION_VMD_REIMPORT
#error Private exact reimport tape only.
#endif
#include <Windows.h>
#include <bcrypt.h>
#include <cstdint>
#include <cstring>
#include <io.h>
#include "mikudancestudio/model.hpp"
#include "mikudancestudio/undo_layout.hpp"
#pragma comment(lib,"bcrypt.lib")
namespace mikudancestudio::vmd_reimport {
class Tape {
    HANDLE pin_{INVALID_HANDLE_VALUE};
    BY_HANDLE_FILE_INFORMATION identity_{};
    wchar_t output_[1024]{};
    char nonce_[32]{};
    int fd_{-1};
    DWORD tid_{};
    bool armed_{},fast_{};
    unsigned phase_{};
    std::int64_t rate_{},cursor_[5]{};
    const mdl::ModelRecord* model_{};
    struct Digests { unsigned char bytes[3][32]; };
    Digests pre_{},pre_clear_bone_{};

#pragma pack(push,1)
    struct Head {
        char magic[8],nonce[32];
        std::uint32_t pid,tid,mode,packed,frame,undo_count,selectors,ring;
        std::int64_t hz,qpc,cursor[5];
    };
    struct Action {
        char magic[8],nonce[32];
        std::uint32_t pid,tid,tag,frame,ring,flag0,flag1;
        std::int64_t hz,qpc;
    };
    struct DisplayBytes {
        std::uint32_t frame,previous,next;
        std::uint8_t visible,reserved0[3],allocated,reserved1[3],ik;
    };
#pragma pack(pop)
    static_assert(sizeof(Head)==128 && sizeof(Action)==84 && sizeof(DisplayBytes)==21);
    static_assert(sizeof(mdl::BoneKey)==60 && sizeof(mdl::MorphKey)==20 &&
                  sizeof(mdl::BoneKeyUndoEntry)==64 && sizeof(mdl::BonePoseSnapshot)==36);
    struct History {
        const void* app{};
        const mdl::ModelRecord* model{};
        wchar_t output[1024]{};
        char nonce[32]{};
        DWORD tid{};
        std::int64_t hz{};
        unsigned phase{},ring{};
        Digests before{},after{};
    };
    static History& history() noexcept {static thread_local History h;return h;}
    class Sha {
        BCRYPT_ALG_HANDLE algo_{};
        BCRYPT_HASH_HANDLE hash_{};
        unsigned char object_[2048]{};
    public:
        bool init() noexcept {
            ULONG need=0,wrote=0;
            return BCryptOpenAlgorithmProvider(&algo_,BCRYPT_SHA256_ALGORITHM,nullptr,0)>=0 &&
                BCryptGetProperty(algo_,BCRYPT_OBJECT_LENGTH,reinterpret_cast<PUCHAR>(&need),
                                  sizeof need,&wrote,0)>=0 && wrote==sizeof need &&
                need>0 && need<=sizeof object_ &&
                BCryptCreateHash(algo_,&hash_,object_,need,nullptr,0,0)>=0;
        }
        bool add(const void* p,ULONG cb) noexcept {
            return BCryptHashData(hash_,const_cast<PUCHAR>(static_cast<const unsigned char*>(p)),cb,0)>=0;
        }
        bool finish(unsigned char (&out)[32]) noexcept {
            return BCryptFinishHash(hash_,out,sizeof out,0)>=0;
        }
        ~Sha() {
            if(hash_) BCryptDestroyHash(hash_);
            if(algo_) BCryptCloseAlgorithmProvider(algo_,0);
        }
    };

    static bool env(const wchar_t* name,wchar_t* dest,DWORD cap) noexcept {
        const DWORD n=GetEnvironmentVariableW(name,dest,cap);
        return n && n<cap;
    }
    static bool file_info(HANDLE h,BY_HANDLE_FILE_INFORMATION& f) noexcept {
        return h && h!=INVALID_HANDLE_VALUE && GetFileType(h)==FILE_TYPE_DISK &&
            GetFileInformationByHandle(h,&f) &&
            !(f.dwFileAttributes&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT)) &&
            (f.nFileIndexHigh||f.nFileIndexLow);
    }
    static bool same_file(const BY_HANDLE_FILE_INFORMATION& a,const BY_HANDLE_FILE_INFORMATION& b) noexcept {
        return a.dwVolumeSerialNumber==b.dwVolumeSerialNumber && a.nFileIndexHigh==b.nFileIndexHigh &&
            a.nFileIndexLow==b.nFileIndexLow && a.nFileSizeHigh==b.nFileSizeHigh &&
            a.nFileSizeLow==b.nFileSizeLow &&
            a.ftLastWriteTime.dwLowDateTime==b.ftLastWriteTime.dwLowDateTime &&
            a.ftLastWriteTime.dwHighDateTime==b.ftLastWriteTime.dwHighDateTime;
    }
    bool pair() const noexcept {
        const auto raw=_get_osfhandle(fd_);
        BY_HANDLE_FILE_INFORMATION a{},b{};
        return raw!=-1 && raw!=-2 && file_info(reinterpret_cast<HANDLE>(raw),a) &&
               file_info(pin_,b) && same_file(a,identity_) && same_file(b,identity_);
    }

    static std::uint32_t bits(float f) noexcept {std::uint32_t x;std::memcpy(&x,&f,4);return x;}
    static bool write(HANDLE h,const void* p,DWORD n) noexcept {
        DWORD wrote=0;return WriteFile(h,p,n,&wrote,nullptr)&&wrote==n;
    }
    static bool stamp(std::int64_t& q) noexcept {
        LARGE_INTEGER t{};if(!QueryPerformanceCounter(&t)||t.QuadPart<=0)return false;
        q=t.QuadPart;return true;
    }
    static bool dos(const wchar_t* p) noexcept {
        return ((p[0]>=L'A'&&p[0]<=L'Z')||(p[0]>=L'a'&&p[0]<=L'z')) && p[1]==L':' && p[2]==L'\\';
    }
    static bool fresh(const wchar_t* p) noexcept {
        return GetFileAttributesW(p)==INVALID_FILE_ATTRIBUTES&&GetLastError()==ERROR_FILE_NOT_FOUND;
    }
    static bool seal(const wchar_t* path,const void* a,DWORD cb,const void* b,DWORD n) noexcept {
        if(!fresh(path))return false;
        HANDLE f=CreateFileW(path,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(f==INVALID_HANDLE_VALUE)return false;
        constexpr char end[8]={'D','T','D','V','R','E','N','D'};
        const bool ok=write(f,a,cb)&&write(f,b,n)&&FlushFileBuffers(f)&&write(f,end,sizeof end);
        CloseHandle(f);return ok;
    }
    static bool identity(const mdl::ModelRecord* m) noexcept {
        if(!m||m->physicsMode!=2||m->boneCount!=5||m->morphCount!=1||m->ikChainCount!=1||
           !m->boneTable||!m->morphs||!m->ikChains||!m->boneKeys||!m->morphKeys||!m->displayKeys ||
           m->ikChains[0].boneIndex!=4||m->ikChains[0].targetBone!=3||m->ikChains[0].linkCount!=1||
           !m->ikChains[0].links||m->ikChains[0].links[0]!=2||std::strcmp(m->morphs[0].name,"Lift"))
            return false;
        constexpr const char* n[]={"Root","Arm","Link","Tip","Goal"};
        for(unsigned i=0;i<5;++i)if(std::strcmp(m->boneTable[i].name,n[i]))return false;
        return m->boneOrderCount>0&&m->boneOrderCount<=6;
    }
    struct Row { std::uint32_t f;float value;std::uint8_t flag; };
    struct List { const Row* row;unsigned n; };
    struct Disp { std::uint32_t f;std::uint8_t visible,ik; };
    static bool bone_digest(const mdl::ModelRecord* m,bool after,bool normalize_alloc,unsigned char (&out)[32]) noexcept {
        constexpr Row root0[]={{38,.125f,0},{42,.5f,0},{46,-.75f,1}};
        constexpr Row arm0[]={{39,-.25f,0},{43,.25f,0},{48,1.125f,1}};
        constexpr Row goal0[]={{40,-.125f,0},{45,.375f,0}};
        constexpr Row root1[]={{38,.125f,0},{42,.125f,0},{46,.5f,0},{50,-.75f,1}};
        constexpr Row arm1[]={{39,-.25f,0},{43,-.25f,0},{47,.25f,0},{48,1.125f,1},{52,1.125f,1}};
        constexpr Row goal1[]={{40,-.125f,0},{44,-.125f,0},{45,.375f,0},{49,.375f,0}};
        const List pre[]={{root0,3},{arm0,3},{nullptr,0},{nullptr,0},{goal0,2}};
        const List post[]={{root1,4},{arm1,5},{nullptr,0},{nullptr,0},{goal1,4}};
        const List* shape=after?post:pre;
        Sha d;if(!d.init())return false;
        unsigned records=0;
        for(unsigned head=0;head<5;++head){
            auto idx=head;
            unsigned previous=0;
            for(unsigned k=0;k<=shape[head].n;++k){
                if(idx>=mdl::kBoneKeyCapacity || (k&&idx<5))return false;
                auto key=m->boneKeys[idx];
                if(key.previous!=previous)return false;
                if(k){
                    const auto& x=shape[head].row[k-1];
                    if(key.frame!=x.f||bits(key.position[0])!=bits(x.value)||key.physicsDisabled!=x.flag)return false;
                    ++records;
                }else if(key.frame!=0)return false;
                if(key.reserved[0]||key.reserved[1]||key.allocated>1)return false;
                if(normalize_alloc)key.allocated=0;
                if(!d.add(&idx,sizeof idx)||!d.add(&key,sizeof key))return false;
                if((k==shape[head].n)!=(key.next==0))return false;
                previous=idx;idx=key.next;
            }
        }
        unsigned active=0;
        for(unsigned i=5;i<mdl::kBoneKeyCapacity;++i)if(m->boneKeys[i].frame)++active;
        return active==records&&d.finish(out);
    }
    static bool morph_digest(const mdl::ModelRecord* m,bool after,unsigned char (&out)[32]) noexcept {
        constexpr Row a[]={{38,.25f,0},{41,.5f,0},{45,.875f,0}};
        constexpr Row b[]={{38,.25f,0},{41,.5f,0},{42,.25f,0},{45,.5f,0},{49,.875f,0}};
        const auto* rows=after?b:a;const unsigned n=after?5u:3u;
        Sha d;if(!d.init())return false;
        unsigned idx=0,prev=0;
        for(unsigned j=0;j<=n;++j){
            if(idx>=mdl::kMorphKeyCapacity||(j&&idx==0))return false;
            const auto& k=m->morphKeys[idx];
            if(k.previous!=prev||k.frame!=(j?rows[j-1].f:0u)||
               (j&&bits(k.value)!=bits(rows[j-1].value))||(j==n)!=(k.next==0))return false;
            if(!d.add(&idx,sizeof idx)||!d.add(&k,sizeof k))return false;
            prev=idx;idx=k.next;
        }
        unsigned active=0;for(unsigned i=1;i<mdl::kMorphKeyCapacity;++i)if(m->morphKeys[i].frame)++active;
        return n==active&&d.finish(out);
    }
    static bool display_digest(const mdl::ModelRecord* m,bool after,unsigned char (&out)[32]) noexcept {
        constexpr Disp a[]={{38,1,1},{42,1,0},{46,0,1},{49,1,1}};
        constexpr Disp b[]={{38,1,1},{42,1,1},{46,1,0},{49,1,1},{50,0,1},{53,1,1}};
        const auto* rows=after?b:a;const unsigned n=after?6u:4u;
        Sha d;if(!d.init())return false;
        unsigned idx=0,prev=0;const unsigned sel=m->boneOrderCount;
        if(!d.add(&sel,sizeof sel))return false;
        for(unsigned j=0;j<=n;++j){
            if(idx>=mdl::kDisplayKeyCapacity||(j&&idx==0))return false;
            const auto& k=m->displayKeys[idx];
            const auto* ik=mdl::IkStates(k);const auto* selector=mdl::SelectorStates(k);
            if(!ik||!selector||k.previous!=prev||k.frame!=(j?rows[j-1].f:0u)||
               (j&&(k.visible!=rows[j-1].visible||*ik!=rows[j-1].ik))||(j==n)!=(k.next==0))return false;
            const DisplayBytes canonical{k.frame,k.previous,k.next,k.visible,
                   {k.reserved0[0],k.reserved0[1],k.reserved0[2]},k.allocated,
                   {k.reserved1[0],k.reserved1[1],k.reserved1[2]},*ik};
            if(!d.add(&idx,sizeof idx)||!d.add(&canonical,sizeof canonical)||!d.add(selector,sel*sizeof(*selector)))
                return false;
            prev=idx;idx=k.next;
        }
        unsigned active=0;for(unsigned i=1;i<mdl::kDisplayKeyCapacity;++i)if(m->displayKeys[i].frame)++active;
        return n==active&&d.finish(out);
    }
    static bool raw_digest(const void* p,ULONG n,unsigned char (&out)[32]) noexcept {
        Sha d;return d.init()&&d.add(p,n)&&d.finish(out);
    }
    static bool digest(const mdl::ModelRecord* m,bool after,Digests& out) noexcept {
        return identity(m)&&bone_digest(m,after,false,out.bytes[0])&&morph_digest(m,after,out.bytes[1])&&
               display_digest(m,after,out.bytes[2]);
    }
    static bool suffix(wchar_t (&path)[1024],const wchar_t* src,const wchar_t* end) noexcept {
        unsigned i=0;while(i<1010&&src[i]){path[i]=src[i];++i;}
        if(i>=1010)return false;
        for(unsigned j=0;j<=8;++j){path[i+j]=end[j];if(!end[j])return true;}
        return false;
    }
public:
    Tape(const void* app,int fd,bool v2,unsigned count,const mdl::ModelRecord* m,int frame) noexcept:fd_(fd) {
        wchar_t flag[2]{},path[1024]{},nonce[33]{},mode[2]{},tail[2]{};
        if(!v2||count!=9||frame!=41||!identity(m)||history().phase||
           !env(L"DTD_VMD_REIMPORT_TAPE",flag,2)||flag[0]!=L'1'||
           !env(L"DTD_VMD_MULTI_VMD",path,1024)||!dos(path)||
           !env(L"DTD_VMD_REIMPORT_OUTPUT",output_,1024)||!dos(output_)||
           !env(L"DTD_VMD_MULTI_NONCE",nonce,33)||
           (env(L"DTD_VMD_TAIL_HINT",tail,2)&&tail[0]==L'1'))return;
        bool any=false;
        for(unsigned i=0;i<32;++i){
            const auto c=nonce[i];if(!((c>=L'0'&&c<=L'9')||(c>=L'a'&&c<=L'f')))return;
            nonce_[i]=static_cast<char>(c);any|=c!=L'0';
        }
        if(!any||!fresh(output_))return;
        pin_=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,
                         FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
        if(!file_info(pin_,identity_)||!pair()||identity_.nFileSizeHigh||identity_.nFileSizeLow!=1285||
           _telli64(fd_)!=54)return;
        LARGE_INTEGER hz{};if(!QueryPerformanceFrequency(&hz)||hz.QuadPart<=0)return;
        model_=m;tid_=GetCurrentThreadId();rate_=hz.QuadPart;
        fast_=env(L"DTD_VMD_PACKED_BONES",mode,2)&&mode[0]==L'1';
        if(!digest(m,false,pre_)||!bone_digest(m,false,true,pre_clear_bone_.bytes[0]))return;
        history().app=app;
        armed_=true;mark(0,true);
    }
    ~Tape(){if(pin_!=INVALID_HANDLE_VALUE)CloseHandle(pin_);}
    Tape(const Tape&)=delete;
    Tape& operator=(const Tape&)=delete;
    void mark(unsigned n,bool valid) noexcept {
        constexpr std::int64_t marks[]={54,1053,1149,1165,1285};
        if(!armed_)return;
        if(!valid||n>=5||n!=phase_||tid_!=GetCurrentThreadId()||
           (cursor_[n]=_telli64(fd_))!=marks[n]){armed_=false;return;}
        ++phase_;
    }
    void finish(const mdl::ModelRecord* m,int frame,unsigned packed,bool reader_finished) noexcept {
        if(!armed_||phase_!=5||frame!=41||m!=model_||tid_!=GetCurrentThreadId()||
           !pair()||m->UndoCursor()>=mdl::kUndoHistoryDepth||packed!=(fast_?9u:0u)||reader_finished!=fast_)return;
        const auto& u=m->undoRings[0].slots[m->UndoCursor()];
        if(u.frame!=41||u.operation!=mdl::UndoOperation::BoneKeys||!u.bonePose||!u.keySnapshots||
           u.recordCount<1||u.recordCount>27||m->maxFrame!=53)return;
        struct Payload {Digests before,after;unsigned char undo_keys[32],undo_pose[32],normalized_bone[32];} payload{};
        payload.before=pre_;
        std::memcpy(payload.normalized_bone,pre_clear_bone_.bytes[0],32);
        if(!digest(m,true,payload.after)||
           !raw_digest(u.keySnapshots,static_cast<ULONG>(u.recordCount)*sizeof(*u.keySnapshots),payload.undo_keys)||
           !raw_digest(u.bonePose,5*sizeof(*u.bonePose),payload.undo_pose))return;
        std::int64_t now=0;if(!stamp(now))return;
        Head h{{'D','T','D','V','M','R','0','1'},{},GetCurrentProcessId(),tid_,fast_?1u:0u,
             packed,41,static_cast<unsigned>(u.recordCount),m->boneOrderCount,m->UndoCursor(),rate_,now,{}};
        std::memcpy(h.nonce,nonce_,32);std::memcpy(h.cursor,cursor_,sizeof cursor_);
        armed_=false;
        if(!seal(output_,&h,sizeof h,&payload,sizeof payload))return;
        auto& hist=history();hist.model=m;hist.phase=1;hist.ring=m->UndoCursor();
        hist.before=pre_clear_bone_;hist.after=payload.after;hist.tid=tid_;hist.hz=rate_;
        std::memcpy(hist.output,output_,sizeof output_);std::memcpy(hist.nonce,nonce_,sizeof nonce_);
    }
    // Tag 1 after the ordinary accepted caller, 2 after actual Undo, 3 after actual Redo.
    static void action(const void* app,const mdl::ModelRecord* m,unsigned tag,int frame,
                       bool first_flag=false,bool second_flag=false) noexcept {
        auto& h=history();
        if(h.phase!=tag || m!=h.model || h.app!=app || frame!=41 ||
           GetCurrentThreadId()!=h.tid || tag<1 || tag>3)return;
        const unsigned ring=tag==2?(h.ring+mdl::kUndoHistoryDepth-1u)%mdl::kUndoHistoryDepth:h.ring;
        if(m->UndoCursor()!=ring)return;
        Digests sampled{};
        if(!identity(m)||!bone_digest(m,tag!=2,false,sampled.bytes[0])||
           !morph_digest(m,true,sampled.bytes[1])||!display_digest(m,true,sampled.bytes[2]))return;
        const auto* expect=tag==2?h.before.bytes[0]:h.after.bytes[0];
        if(std::memcmp(expect,sampled.bytes[0],32)||
           std::memcmp(h.after.bytes+1,sampled.bytes+1,64))return;
        wchar_t leaf[1024]{};
        const auto* extension=tag==1?L".caller":tag==2?L".undo":L".redo";
        std::int64_t now=0;if(!suffix(leaf,h.output,extension)||!stamp(now))return;
        Action x{{'D','T','D','V','M','R','0','2'},{},GetCurrentProcessId(),h.tid,tag,41,ring,
                 first_flag?1u:0u,second_flag?1u:0u,h.hz,now};
        std::memcpy(x.nonce,h.nonce,32);
        if(seal(leaf,&x,sizeof x,&sampled,sizeof sampled))++h.phase;
    }
};
}
