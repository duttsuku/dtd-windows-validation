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
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
    enum class Why : std::uint32_t {
        version_count=1, model_anchors=2, child_name=3, runtime_mode=4,
        runtime_path=5, runtime_nonce=6, output_not_fresh=7, descriptor_or_share=8,
        size=9, start_cursor=10, finish_missing=11, finish_not_admitted=12,
        bone_registration=13, finish_owner=14, finish_identity=15, finish_cursor=16,
        packed_witness=17, child_link=18, child_frame_flags=19, child_xyz_bits=20,
        root_link=21, root_frame=22, root_xyz_bits=23, root_terminal=24, clock=25,
        output_create=26, output_write=27
    };
    bool reject_ready_{}, rejected_{}, finish_called_{};
    wchar_t reject_path_[1024]{};
    char reject_nonce_[32]{};
#endif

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
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
#pragma pack(push,1)
    struct Rejection {
        char magic[8],nonce[32];
        std::uint32_t pid,tid,phase,reason,index;
        std::int64_t hz,qpc;
    };
#pragma pack(pop)
    static_assert(sizeof(Rejection)==76);
    void arm_rejection() noexcept {
        wchar_t yes[2]{},parent[2]{},nonce[33]{};
        if (!env(L"DTD_VMD_PACKED_BOUNDARY_REJECT",yes,2) || yes[0]!=L'1' ||
            !env(L"DTD_VMD_PACKED_BOUNDARY_TAPE",parent,2) || parent[0]!=L'1' ||
            !env(L"DTD_VMD_PACKED_BOUNDARY_NONCE",nonce,33) ||
            !env(L"DTD_VMD_PACKED_BOUNDARY_OUTPUT",reject_path_,1024)) return;
        if(reject_path_[0]==L'\\' || reject_path_[1]!=L':' || reject_path_[2]!=L'\\') return;
        bool any=false;
        for(unsigned i=0;i<32;++i) {
            auto c=nonce[i];
            if(!((c>=L'0' && c<=L'9') || (c>=L'a' && c<=L'f'))) return;
            reject_nonce_[i]=static_cast<char>(c); any|=c!=L'0';
        }
        if(!any) return;
        std::size_t len=0;
        while(reject_path_[len]) ++len;
        constexpr wchar_t suffix[]=L".reject";
        if(len+sizeof suffix/sizeof *suffix>1024) return;
        std::memcpy(reject_path_+len,suffix,sizeof suffix);
        if(GetFileAttributesW(reject_path_)!=INVALID_FILE_ATTRIBUTES ||
           GetLastError()!=ERROR_FILE_NOT_FOUND) return;
        reject_ready_=true;
    }
    void fail(unsigned phase,Why why,std::uint32_t i=0xffffffffu) noexcept {
        if(!reject_ready_ || rejected_) return;
        rejected_=true;
        LARGE_INTEGER hz{};
        std::int64_t qpc{};
        if(!QueryPerformanceFrequency(&hz) || hz.QuadPart<=0 || !read_time(qpc)) {
            hz.QuadPart=0;qpc=0;
        }
        Rejection r{{'D','T','D','V','B','R','0','1'},{},GetCurrentProcessId(),
                    GetCurrentThreadId(),phase,static_cast<std::uint32_t>(why),i,hz.QuadPart,qpc};
        std::memcpy(r.nonce,reject_nonce_,sizeof r.nonce);
        HANDLE out=CreateFileW(reject_path_,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(out==INVALID_HANDLE_VALUE) return;
        constexpr char seal[8]={'D','T','D','V','R','E','N','D'};
        if(emit(out,&r,sizeof r) && FlushFileBuffers(out)) (void)emit(out,seal,sizeof seal);
        CloseHandle(out);
    }
#endif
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
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
        arm_rejection();
#endif
        if(!v2 || n!=12000u) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::version_count);
#endif
            return;
        }
        if(!model || model->physicsMode!=2 || model->boneCount!=2 ||
            !model->boneTable || !model->boneKeys ||
            std::strcmp(model->boneTable[0].name,"Root")!=0) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::model_anchors);
#endif
            return;
        }
        if(std::strcmp(model->boneTable[1].name,childName)!=0) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::child_name);
#endif
            return;
        }
        if(!env(L"DTD_VMD_PACKED_BOUNDARY_TAPE",flag,2) || flag[0]!=L'1') {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::runtime_mode);
#endif
            return;
        }
        if(!env(L"DTD_VMD_PACKED_BOUNDARY_NONCE",nstr,33)) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::runtime_nonce);
#endif
            return;
        }
        if(!env(L"DTD_VMD_PACKED_FIXTURE",path,1024) ||
            !env(L"DTD_VMD_PACKED_BOUNDARY_OUTPUT",out_,1024) ||
            path[0]==L'\\' || path[1]!=L':' || path[2]!=L'\\' ||
            out_[0]==L'\\' || out_[1]!=L':' || out_[2]!=L'\\' ) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::runtime_path);
#endif
            return;
        }
        bool any=false;
        for(unsigned i=0;i<32;++i) {
            const auto c=nstr[i];
            if(!((c>=L'0' && c<=L'9') || (c>=L'a' && c<=L'f'))) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
                fail(1,Why::runtime_nonce);
#endif
                return;
            }
            nonce_[i]=static_cast<char>(c);any|=c!=L'0';
        }
        if(!any) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::runtime_nonce);
#endif
            return;
        }
        if(GetFileAttributesW(out_)!=INVALID_FILE_ATTRIBUTES ||
           GetLastError()!=ERROR_FILE_NOT_FOUND) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::output_not_fresh);
#endif
            return;
        }
        pinned_=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,
                            FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
        if(!file_info(pinned_,info_) || !paired()) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::descriptor_or_share);
#endif
            return;
        }
        if(info_.nFileSizeHigh || info_.nFileSizeLow!=1332074u) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::size);
#endif
            return;
        }
        if(_telli64(fd_)!=54) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(1,Why::start_cursor);
#endif
            return;
        }
        model_=model;keys_=model->boneKeys;tid_=GetCurrentThreadId();
        requested_=env(L"DTD_VMD_PACKED_BONES",mode,2) && mode[0]==L'1';
        enabled_=true;
    }
    ~Tape(){
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
        if(enabled_ && !finish_called_) fail(3,Why::finish_missing);
#endif
        if(pinned_!=INVALID_HANDLE_VALUE)CloseHandle(pinned_);
    }
    Tape(const Tape&)=delete;
    Tape& operator=(const Tape&)=delete;
    void finish(const mdl::ModelRecord* model,
        const vmd_packed_trial::Reader& packed,bool okay) noexcept {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
        finish_called_=true;
#endif
        if(!enabled_) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::finish_not_admitted);
#endif
            return;
        }
        if(!okay) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::bone_registration);
#endif
            return;
        }
        if(model!=model_ || keys_!=model->boneKeys || tid_!=GetCurrentThreadId()) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::finish_owner);
#endif
            return;
        }
        if(!paired()) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::finish_identity);
#endif
            return;
        }
        if(_telli64(fd_)!=1332054) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::finish_cursor);
#endif
            return;
        }
        const auto b=packed.boundary();
        using Decline=vmd_packed_trial::Reader::Decline;
        if(requested_ ?
           (packed.packed_records()!=4 || b.reason!=Decline::name_boundary || b.ordinal!=4 ||
            b.before!=498 || b.after!=609 || b.restored!=498) :
           (packed.packed_records()!=0 || b.reason!=Decline::none)) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::packed_witness);
#endif
            return;
        }
        if(keys_[1].frame!=0 || keys_[1].next!=6u || keys_[0].frame!=0 ||
           keys_[6].previous!=1 || keys_[6].next!=0) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::child_link);
#endif
            return;
        }
        if(keys_[6].allocated!=1 || keys_[6].frame!=5 || keys_[6].physicsDisabled!=1) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::child_frame_flags);
#endif
            return;
        }
        if(bits(keys_[6].position[0])!=0x3f200000u ||
           bits(keys_[6].position[1])!=0x80000000u || bits(keys_[6].position[2])!=0) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::child_xyz_bits);
#endif
            return;
        }
        unsigned previous=0;
        for(unsigned k=1;k<=12000u;++k){
            if(k==5) continue;
            const unsigned expected=k+1;
        if(keys_[previous].next!=expected || keys_[expected].previous!=previous) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::root_link,k);
#endif
            return;
        }
        if(keys_[expected].frame!=k) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::root_frame,k);
#endif
            return;
        }
        if(bits(keys_[expected].position[0])!=bits((k-1u)/4096.0f) ||
                bits(keys_[expected].position[1])!=0 ||
                bits(keys_[expected].position[2])!=0x80000000u) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::root_xyz_bits,k);
#endif
            return;
        }
            previous=expected;
        }
        if(keys_[previous].next!=0) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::root_terminal);
#endif
            return;
        }
        LARGE_INTEGER rate{};
        std::int64_t qpc{};
        if(!QueryPerformanceFrequency(&rate) || rate.QuadPart<=0 || !read_time(qpc)) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::clock);
#endif
            return;
        }
        Header h{{'D','T','D','V','P','B','0','1'},{},GetCurrentProcessId(),tid_,
                 requested_?1u:0u,packed.packed_records(),static_cast<unsigned>(b.reason),
                 b.ordinal,6u,5u,0x3f200000u,0x80000000u,0u,1u,11999u,
                 rate.QuadPart,qpc,b.before,b.after,b.restored,1332054};
        std::memcpy(h.nonce,nonce_,sizeof nonce_);
        HANDLE out=CreateFileW(out_,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(out==INVALID_HANDLE_VALUE) {
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
            fail(2,Why::output_create);
#endif
            return;
        }
        constexpr char seal[8]={'D','T','D','V','B','E','N','D'};
        const bool okay_to_publish=emit(out,&h,sizeof h) &&
            FlushFileBuffers(out) && emit(out,seal,sizeof seal);
        CloseHandle(out);
#ifdef DTD_VALIDATION_VMD_BOUNDARY_REJECT
        if(!okay_to_publish) fail(2,Why::output_write);
#else
        (void)okay_to_publish;
#endif
        enabled_=false;
    }
};
} // namespace mikudancestudio::vmd_boundary
