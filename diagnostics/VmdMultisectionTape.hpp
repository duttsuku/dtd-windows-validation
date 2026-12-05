#pragma once
#ifndef DTD_VALIDATION_VMD_MULTISECTION
#error Private multisection tape cannot be included without its diagnostic build flag.
#endif
#include <Windows.h>
#include <bcrypt.h>
#include <cstdint>
#include <cstring>
#include <io.h>
#include "mikudancestudio/model.hpp"
#include "mikudancestudio/undo_layout.hpp"
#pragma comment(lib, "bcrypt.lib")

namespace mikudancestudio::vmd_multisection {
class Tape {
    HANDLE pin_{INVALID_HANDLE_VALUE};
    BY_HANDLE_FILE_INFORMATION identity_{};
    wchar_t output_[1024]{};
    char nonce_[32]{};
    int fd_{-1};
    DWORD tid_{};
    bool armed_{}, fast_{};
    unsigned phase_{};
    std::int64_t rate_{},cursor_[5]{};
    const mdl::ModelRecord* model_{};
    const mdl::BoneKey* bone_{};
    const mdl::MorphKey* morph_{};
    const mdl::DisplayKey* display_{};

#pragma pack(push,1)
    struct Sample { std::uint32_t frame,slot,bits,flag; };
    struct DisplayBytes {
        std::uint32_t frame,previous,next;
        std::uint8_t visible,reserved0[3],allocated,reserved1[3],ik;
    };
    struct Header {
        char magic[8],nonce[32];
        std::uint32_t pid,tid,requested,packed,frame,undo_count,selectors;
        std::int64_t rate,stamp,cursor[5];
    };
#pragma pack(pop)
    static_assert(sizeof(Sample)==16 && sizeof(DisplayBytes)==21 && sizeof(Header)==124);
    static_assert(sizeof(mdl::BoneKey)==60 && sizeof(mdl::MorphKey)==20 &&
                  sizeof(mdl::BonePoseSnapshot)==36 && sizeof(mdl::BoneKeyUndoEntry)==64 &&
                  sizeof(mdl::BoneReference)==8);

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
    static std::uint32_t bits(float x) noexcept { std::uint32_t n;std::memcpy(&n,&x,4);return n; }
    static bool bytes(HANDLE h,const void* p,DWORD n) noexcept {
        DWORD wrote=0;return WriteFile(h,p,n,&wrote,nullptr)&&wrote==n;
    }
    static bool path_shape(const wchar_t* s) noexcept {
        return ((s[0]>=L'A'&&s[0]<=L'Z')||(s[0]>=L'a'&&s[0]<=L'z')) && s[1]==L':' && s[2]==L'\\';
    }
    template<class K>
    static bool has_no_extra(const K* keys,unsigned from,unsigned limit) noexcept {
        for(unsigned i=from;i<limit;++i)
            if(keys[i].frame || keys[i].previous || keys[i].next || keys[i].allocated) return false;
        return true;
    }
    static bool digest(const void* p,ULONG n,unsigned char (&out)[32]) noexcept {
        Sha s;return s.init()&&s.add(p,n)&&s.finish(out);
    }
    bool validate(Sample (&s)[6]) const noexcept {
        const std::uint32_t bframe[13]={0,0,0,0,0,38,43,40,46,39,42,48,45};
        const std::uint32_t bprev[13]={0,0,0,0,0,0,9,4,10,1,5,6,7};
        const std::uint32_t bnext[13]={5,9,0,0,7,10,11,12,0,6,8,0,0};
        const float bx[13]={0,0,0,0,0,.125f,.25f,-.125f,-.75f,-.25f,.5f,1.125f,.375f};
        for(unsigned i=0;i<13;++i) {
            const auto& k=bone_[i];
            if(k.frame!=bframe[i] || k.previous!=bprev[i] || k.next!=bnext[i] ||
               k.reserved[0] || k.reserved[1] || k.allocated!=(i>=5)) return false;
            if(i>=5 && (bits(k.position[0])!=bits(bx[i]) || k.physicsDisabled!=(i==8||i==11))) return false;
        }
        const std::uint32_t mf[4]={0,38,45,41}, mp[4]={0,0,3,1}, mn[4]={1,3,0,2};
        const float mv[4]={0,.25f,.875f,.5f};
        for(unsigned i=0;i<4;++i) {
            const auto& k=morph_[i];
            if(k.frame!=mf[i] || k.previous!=mp[i] || k.next!=mn[i] || k.allocated!=(i>0) ||
               (i && bits(k.value)!=bits(mv[i]))) return false;
        }
        const std::uint32_t df[5]={0,38,42,46,49};
        const std::uint8_t vis[5]={1,1,1,0,1},ik[5]={1,1,0,1,1};
        for(unsigned i=0;i<5;++i) {
            const auto& k=display_[i];
            if(k.frame!=df[i] || k.previous!=(i?i-1:0) || k.next!=(i<4?i+1:0) ||
               !mdl::IkStates(k) || k.visible!=vis[i] || *mdl::IkStates(k)!=ik[i] ||
               k.allocated!=(i>0)) return false;
        }
        if (!has_no_extra(bone_,13,static_cast<unsigned>(mdl::kBoneKeyCapacity)) ||
            !has_no_extra(morph_,4,static_cast<unsigned>(mdl::kMorphKeyCapacity)) ||
            !has_no_extra(display_,5,static_cast<unsigned>(mdl::kDisplayKeyCapacity))) return false;
        const unsigned bone_slots[3]={10,8,12};
        for (unsigned i=0;i<3;++i) {
            const unsigned n=bone_slots[i];const auto& k=bone_[n];
            s[i]={k.frame,n,bits(k.position[0]),k.physicsDisabled};
        }
        s[3]={morph_[2].frame,2,bits(morph_[2].value),morph_[2].allocated};
        for(unsigned i=2;i<=3;++i)
            s[i+2]={display_[i].frame,i,display_[i].visible,*mdl::IkStates(display_[i])};
        return true;
    }
    bool display_digest(unsigned n,unsigned char (&out)[32]) const noexcept {
        Sha d;
        if(!n || n>6 || !d.init() || !d.add(&n,sizeof n)) return false;
        for(unsigned i=0;i<5;++i){
            const auto& k=display_[i];
            const auto* selector=mdl::SelectorStates(k);
            if(!selector) return false;
            const DisplayBytes a{k.frame,k.previous,k.next,k.visible,
                {k.reserved0[0],k.reserved0[1],k.reserved0[2]},k.allocated,
                {k.reserved1[0],k.reserved1[1],k.reserved1[2]},*mdl::IkStates(k)};
            if(!d.add(&a,sizeof a)||!d.add(selector,n*sizeof(*selector)))return false;
        }
        return d.finish(out);
    }
public:
    Tape(int fd,bool v2,unsigned count,const mdl::ModelRecord* m,int frame) noexcept : fd_(fd) {
        wchar_t on[2]{},path[1024]{},nonce[33]{},mode[2]{},tail[2]{};
        if((env(L"DTD_VMD_TAIL_HINT",tail,2)&&tail[0]==L'1') ||
           !v2 || count!=9 || frame!=37 || !m || m->physicsMode!=2 || m->boneCount!=5 ||
           m->morphCount!=1 || m->ikChainCount!=1 || !m->boneTable || !m->morphs || !m->ikChains ||
           !m->boneKeys || !m->morphKeys || !m->displayKeys ||
           m->ikChains[0].boneIndex!=4 || m->ikChains[0].targetBone!=3 || m->ikChains[0].linkCount!=1 ||
           !m->ikChains[0].links || m->ikChains[0].links[0]!=2 ||
           std::strcmp(m->morphs[0].name,"Lift") ||
           !env(L"DTD_VMD_MULTI_TAPE",on,2) || on[0]!=L'1' ||
           !env(L"DTD_VMD_MULTI_VMD",path,1024)||!path_shape(path) ||
           !env(L"DTD_VMD_MULTI_OUTPUT",output_,1024)||!path_shape(output_) ||
           !env(L"DTD_VMD_MULTI_NONCE",nonce,33)) return;
        constexpr const char* names[]={"Root","Arm","Link","Tip","Goal"};
        for(unsigned i=0;i<5;++i) if(std::strcmp(m->boneTable[i].name,names[i]))return;
        // Read-only phase; fixture names/shas and fresh model are also required in the outer runner.
        if(!has_no_extra(m->boneKeys,0,13)||!has_no_extra(m->morphKeys,0,4)||
           !has_no_extra(m->displayKeys,0,5)) return;
        bool any=false;
        for(unsigned i=0;i<32;++i){
            const auto c=nonce[i];
            if(!((c>=L'0'&&c<=L'9')||(c>=L'a'&&c<=L'f')))return;
            nonce_[i]=static_cast<char>(c);any|=c!=L'0';
        }
        if(!any||GetFileAttributesW(output_)!=INVALID_FILE_ATTRIBUTES||
           GetLastError()!=ERROR_FILE_NOT_FOUND)return;
        pin_=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,
                         FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
        if(!file_info(pin_,identity_)||!pair()||identity_.nFileSizeHigh||identity_.nFileSizeLow!=1285||
           _telli64(fd_)!=54)return;
        LARGE_INTEGER r{};
        if(!QueryPerformanceFrequency(&r)||r.QuadPart<=0)return;
        rate_=r.QuadPart;tid_=GetCurrentThreadId();
        fast_=env(L"DTD_VMD_PACKED_BONES",mode,2)&&mode[0]==L'1';
        model_=m;bone_=m->boneKeys;morph_=m->morphKeys;display_=m->displayKeys;
        armed_=true;
        mark(0,true);
    }
    ~Tape(){if(pin_!=INVALID_HANDLE_VALUE)CloseHandle(pin_);}
    Tape(const Tape&)=delete;
    Tape& operator=(const Tape&)=delete;
    void mark(unsigned n,bool valid) noexcept {
        constexpr std::int64_t anchors[5]={54,1053,1149,1165,1285};
        if(!armed_)return;
        if(!valid||n>=5||n!=phase_||tid_!=GetCurrentThreadId()||
           (cursor_[n]=_telli64(fd_))!=anchors[n]) {armed_=false;return;}
        ++phase_;
    }
    void finish(const mdl::ModelRecord* m,int frame,unsigned packed,bool complete) noexcept {
        if(!armed_||phase_!=5||frame!=37||!pair()||m!=model_||m->boneKeys!=bone_||
           m->morphKeys!=morph_||m->displayKeys!=display_||tid_!=GetCurrentThreadId()||
           packed!=(fast_?9u:0u)||complete!=fast_||m->UndoCursor()>=mdl::kUndoHistoryDepth)return;
        const auto& u=m->undoRings[0].slots[m->UndoCursor()];
        if(u.frame!=37||u.operation!=mdl::UndoOperation::BoneKeys|| !u.bonePose||!u.keySnapshots||
           u.recordCount!=11)return;
        constexpr int undo_order[11]={0,5,1,6,4,7,8,9,10,11,12};
        for(int i=0;i<u.recordCount;++i)
            if(u.keySnapshots[i].index!=undo_order[i])return;
        Sample sample[6]{};
        unsigned char sha[5][32]{};
        const unsigned selectors=m->boneOrderCount;
        if(!validate(sample)||
           !digest(bone_,13*sizeof(*bone_),sha[0])||
           !digest(u.keySnapshots,static_cast<ULONG>(u.recordCount)*sizeof(*u.keySnapshots),sha[1])||
           !digest(u.bonePose,5*sizeof(*u.bonePose),sha[2])||
           !digest(morph_,4*sizeof(*morph_),sha[3])||!display_digest(selectors,sha[4]))return;
        LARGE_INTEGER now{};
        if(!QueryPerformanceCounter(&now)||now.QuadPart<=0)return;
        Header h{{'D','T','D','V','M','S','0','1'},{},GetCurrentProcessId(),tid_,fast_?1u:0u,
                 packed,37,static_cast<unsigned>(u.recordCount),selectors,rate_,now.QuadPart,{}};
        std::memcpy(h.nonce,nonce_,sizeof nonce_);
        std::memcpy(h.cursor,cursor_,sizeof cursor_);
        armed_=false;
        HANDLE out=CreateFileW(output_,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(out==INVALID_HANDLE_VALUE)return;
        constexpr char seal[8]={'D','T','D','V','M','E','N','D'};
        if(bytes(out,&h,sizeof h)&&bytes(out,sample,sizeof sample)&&bytes(out,sha,sizeof sha)&&FlushFileBuffers(out))
            (void)bytes(out,seal,sizeof seal);
        CloseHandle(out);
    }
};
} // namespace mikudancestudio::vmd_multisection
