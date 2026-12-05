#pragma once
#include <Windows.h>
#include <cstdint>
#include <cstring>
#include <io.h>
#include "mikudancestudio/model.hpp"
#include "mikudancestudio/VmdPackedBoneTrial.hpp"

namespace mikudancestudio::vmd_boundary {
class Tape {
    HANDLE pinned_{INVALID_HANDLE_VALUE};
    BY_HANDLE_FILE_INFORMATION info_{};
    wchar_t out_[1024]{};
    char nonce_[32]{};
    DWORD tid_{};
    bool requested_{},enabled_{};
    int fd_{-1};
    const mdl::ModelRecord* model_{};
    const mdl::BoneKey* keys_{};

    static bool env(const wchar_t* key, wchar_t* value, DWORD cap) noexcept {
        const auto n = GetEnvironmentVariableW(key, value, cap);
        return n != 0 && n < cap;
    }
    static bool read_time(std::int64_t& t) noexcept {
        LARGE_INTEGER q{};
        if (!QueryPerformanceCounter(&q) || q.QuadPart <= 0) return false;
        t = q.QuadPart;
        return true;
    }
    static bool file_info(HANDLE h, BY_HANDLE_FILE_INFORMATION& f) noexcept {
        return h != INVALID_HANDLE_VALUE && h && GetFileType(h) == FILE_TYPE_DISK &&
            GetFileInformationByHandle(h, &f) != FALSE &&
            !(f.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) &&
            (f.nFileIndexHigh != 0 || f.nFileIndexLow != 0);
    }
    static bool same_file(const BY_HANDLE_FILE_INFORMATION& a,
                          const BY_HANDLE_FILE_INFORMATION& b) noexcept {
        return a.dwVolumeSerialNumber == b.dwVolumeSerialNumber &&
            a.nFileIndexHigh == b.nFileIndexHigh && a.nFileIndexLow == b.nFileIndexLow &&
            a.nFileSizeHigh == b.nFileSizeHigh && a.nFileSizeLow == b.nFileSizeLow &&
            a.ftLastWriteTime.dwLowDateTime == b.ftLastWriteTime.dwLowDateTime &&
            a.ftLastWriteTime.dwHighDateTime == b.ftLastWriteTime.dwHighDateTime;
    }
    static bool emit(HANDLE h, const void* bytes, DWORD size) noexcept {
        DWORD wrote{};
        return size == 0 || (WriteFile(h, bytes, size, &wrote, nullptr) && wrote == size);
    }


#pragma pack(push,1)
    struct Header {
        char magic[8],nonce[32];
        std::uint32_t pid,tid,requested,packed,reason,ordinal,child_slot,child_frame,
            x_bits,y_bits,z_bits,physics_mark,root_records;
        std::int64_t rate,qpc,before,after,restored,end_offset;
    };
#pragma pack(pop)
    static_assert(sizeof(Header)==140);
    static std::uint32_t bits(float x) noexcept {
        std::uint32_t v{};
        std::memcpy(&v,&x,sizeof v);return v;
    }
    bool paired() const noexcept {
        BY_HANDLE_FILE_INFORMATION a{},b{};
        const auto raw=_get_osfhandle(fd_);
        return raw!=-1 && raw!=-2 && file_info(reinterpret_cast<HANDLE>(raw),a) &&
            file_info(pinned_,b) && same_file(info_,a) && same_file(info_,b);
    }
public:
    Tape(int fd,bool v2,unsigned n,const mdl::ModelRecord* model) noexcept : fd_(fd) {
        static const char childName[]=
            "\x8d\x9c\x8d\x9c\x8d\x9c\x8d\x9c\x8d\x9c\x8d\x9c\x8d\x9c" "R";
        wchar_t flag[2]{},nstr[33]{},path[1024]{},mode[2]{};
        if (!v2 || n!=12000u || !model || model->physicsMode!=2 || model->boneCount!=2 ||
            !model->boneTable || !model->boneKeys ||
            std::strcmp(model->boneTable[0].name,"Root")!=0 ||
            std::strcmp(model->boneTable[1].name,childName)!=0 ||
            !env(L"DTD_VMD_PACKED_BOUNDARY_TAPE",flag,2) || flag[0]!=L'1' ||
            !env(L"DTD_VMD_PACKED_BOUNDARY_NONCE",nstr,33) ||
            !env(L"DTD_VMD_PACKED_FIXTURE",path,1024) ||
            !env(L"DTD_VMD_PACKED_BOUNDARY_OUTPUT",out_,1024)) return;
        if(path[0]==L'\\' || path[1]!=L':' || path[2]!=L'\\' ||
           out_[0]==L'\\' || out_[1]!=L':' || out_[2]!=L'\\') return;
        bool any=false;
        for(unsigned i=0;i<32;++i) {
            const auto c=nstr[i];
            if(!((c>=L'0' && c<=L'9') || (c>=L'a' && c<=L'f')))return;
            nonce_[i]=static_cast<char>(c);any|=c!=L'0';
        }
        if (!any || GetFileAttributesW(out_)!=INVALID_FILE_ATTRIBUTES ||
            GetLastError()!=ERROR_FILE_NOT_FOUND) return;
        pinned_=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,
                            FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
        if(!file_info(pinned_,info_) || !paired() || info_.nFileSizeHigh ||
            info_.nFileSizeLow!=1332074u || _telli64(fd_)!=54) return;
        model_=model;keys_=model->boneKeys;tid_=GetCurrentThreadId();
        requested_=env(L"DTD_VMD_PACKED_BONES",mode,2) && mode[0]==L'1';
        enabled_=true;
    }
    ~Tape(){if(pinned_!=INVALID_HANDLE_VALUE)CloseHandle(pinned_);}
    Tape(const Tape&)=delete;
    Tape& operator=(const Tape&)=delete;
    void finish(const mdl::ModelRecord* model,
        const vmd_packed_trial::Reader& packed,bool okay) noexcept {
        if(!enabled_ || !okay || model!=model_ || keys_!=model->boneKeys ||
           tid_!=GetCurrentThreadId() || !paired() || _telli64(fd_)!=1332054) return;
        const auto b=packed.boundary();
        using Decline=vmd_packed_trial::Reader::Decline;
        if(requested_ ?
           (packed.packed_records()!=4 || b.reason!=Decline::name_boundary || b.ordinal!=4 ||
            b.before!=498 || b.after!=609 || b.restored!=498) :
           (packed.packed_records()!=0 || b.reason!=Decline::none)) return;
        if(keys_[1].frame!=0 || keys_[1].next!=6u || keys_[0].frame!=0 ||
           keys_[6].allocated!=1 || keys_[6].frame!=5 || keys_[6].previous!=1 ||
           keys_[6].next!=0 || bits(keys_[6].position[0])!=0x3f200000u ||
           bits(keys_[6].position[1])!=0x80000000u || bits(keys_[6].position[2])!=0 ||
           keys_[6].physicsDisabled!=1) return;
        unsigned previous=0;
        for(unsigned k=1;k<=12000u;++k){
            if(k==5) continue;
            const unsigned expected=k+1;
            if(keys_[previous].next!=expected || keys_[expected].previous!=previous ||
               keys_[expected].frame!=k || bits(keys_[expected].position[0])!=bits(k/4096.0f) ||
               bits(keys_[expected].position[1])!=0 ||
               bits(keys_[expected].position[2])!=0x80000000u) return;
            previous=expected;
        }
        if(keys_[previous].next!=0) return;
        LARGE_INTEGER rate{};
        std::int64_t qpc{};
        if(!QueryPerformanceFrequency(&rate) || rate.QuadPart<=0 || !read_time(qpc)) return;
        Header h{{'D','T','D','V','P','B','0','1'},{},GetCurrentProcessId(),tid_,
                 requested_?1u:0u,packed.packed_records(),static_cast<unsigned>(b.reason),
                 b.ordinal,6u,5u,0x3f200000u,0x80000000u,0u,1u,11999u,
                 rate.QuadPart,qpc,b.before,b.after,b.restored,1332054};
        std::memcpy(h.nonce,nonce_,sizeof nonce_);
        HANDLE out=CreateFileW(out_,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(out==INVALID_HANDLE_VALUE)return;
        constexpr char seal[8]={'D','T','D','V','B','E','N','D'};
        if(emit(out,&h,sizeof h) && FlushFileBuffers(out)) (void)emit(out,seal,sizeof seal);
        CloseHandle(out);
        enabled_=false;
    }
};
} // namespace mikudancestudio::vmd_boundary
