#pragma once
#include <Windows.h>
#include <cstdint>
#include <cstddef>
#include <cstring>
#include <io.h>
#include "mikudancestudio/model.hpp"
#include "mikudancestudio/bone_key_layout.hpp"
#include "mikudancestudio/undo_layout.hpp"

namespace mikudancestudio::vmd_tape {
class Load {
    HANDLE pin_{INVALID_HANDLE_VALUE};
    wchar_t out_[1024]{};
    char nonce_[32]{};
    std::int64_t qpc_[5]{};
    std::int64_t rate_{};
    std::int64_t sample_start_{}, sample_sum_{};
    unsigned samples_{};
    bool armed_{}, done_{};
    std::int64_t file_size_{};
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
        char magic[8]; // DTDVMD01
        char nonce[32];
        std::uint32_t pid,tid, records, bones, undo_count, hint_hits, hint_admitted, read_samples;
        std::int32_t cursor;
        std::uint32_t max_frame, undo_frame, undo_operation;
        std::int64_t frequency, qpc[5], sampled_read_ticks, file_size;
    };
#pragma pack(pop)
    static_assert(sizeof(Header)==152);
    BY_HANDLE_FILE_INFORMATION owned_{};
public:
    explicit Load(int fd) noexcept {
        wchar_t n[33]{}, owned[1024]{}, enable[2]{};
        if (!env(L"DTD_VMD_TAPE", enable, 2) || enable[0] != L'1' ||
            !env(L"DTD_VMD_TAPE_NONCE", n, 33) ||
            !env(L"DTD_VMD_TAPE_FIXTURE", owned, 1024) ||
            !env(L"DTD_VMD_TAPE_OUTPUT", out_, 1024)) return;
        if (out_[0] == L'\\' || owned[0] == L'\\' ||
            out_[1] != L':' || owned[1] != L':' ||
            out_[2] != L'\\' || owned[2] != L'\\') return;
        // The caller must select a fresh filename in a precreated owned directory.
        if (GetFileAttributesW(out_) != INVALID_FILE_ATTRIBUTES ||
            GetLastError() != ERROR_FILE_NOT_FOUND) return;
        bool any = false;
        for (unsigned i=0; i<32; ++i) {
            const wchar_t c=n[i];
            if (!((c>=L'0' && c<=L'9') || (c>=L'a' && c<=L'f'))) return;
            nonce_[i]=static_cast<char>(c);
            any |= c != L'0';
        }
        if (!any) return;
        const auto raw=_get_osfhandle(fd);
        if (raw == -1 || raw == -2) return;
        BY_HANDLE_FILE_INFORMATION actual{};
        if (!file_info(reinterpret_cast<HANDLE>(raw), actual)) return;
        pin_=CreateFileW(owned, GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                        FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
        if (!file_info(pin_, owned_) || !same_file(owned_, actual) || owned_.nFileSizeHigh ||
            (owned_.nFileSizeLow != 1332074u)) return;
        LARGE_INTEGER f{};
        if (!QueryPerformanceFrequency(&f) || f.QuadPart <= 0 || !read_time(qpc_[0])) return;
        rate_=f.QuadPart;
        file_size_=owned_.nFileSizeLow;
        armed_=true;
    }
    ~Load() { if (pin_ != INVALID_HANDLE_VALUE) CloseHandle(pin_); }
    Load(const Load&)=delete;
    Load& operator=(const Load&)=delete;
    void count_parsed(unsigned count) noexcept {
        if (armed_ && (count!=12000 || !read_time(qpc_[1]) || qpc_[1]<qpc_[0])) armed_=false;
    }
    void loop_begin() noexcept {
        if (armed_ && (!qpc_[1] || !read_time(qpc_[2]) || qpc_[2]<qpc_[1])) armed_=false;
    }
    void read_begin(unsigned i) noexcept {
        if (armed_ && i%256u==0u && !read_time(sample_start_)) armed_=false;
    }
    void read_end(unsigned i) noexcept {
        if (!armed_ || i%256u!=0u) return;
        std::int64_t end{};
        if (!sample_start_ || !read_time(end) || end<sample_start_ ||
            end-sample_start_>1000000000000LL || samples_>=128) {
            armed_=false; return;
        }
        sample_sum_+=end-sample_start_; ++samples_; sample_start_=0;
    }
    bool stop_bones() noexcept {
        if (!armed_ || !qpc_[2] || !read_time(qpc_[3]) || qpc_[3]<=qpc_[2]) return false;
        // The fifth slot records the instant the certificate became filterable,
        // before descriptor, graph or I/O validation. No hash in signed windows.
        return read_time(qpc_[4]) && qpc_[4]>=qpc_[3];
    }
    void finish(int fd,mdl::ModelRecord& model,bool success,unsigned hits,bool admitted) noexcept {
        if (!armed_ || done_ || !qpc_[4]) return;
        done_=true;
        if (!success || hits>11999 || (!admitted && hits) || samples_!=47 ||
            model.physicsMode!=2 || model.boneCount!=1 || !model.boneTable || !model.boneKeys ||
            std::strcmp(model.boneTable[0].name, "Root")!=0 || _telli64(fd)!=1332054LL)
            return;
        const auto cursor=model.searchCursor;
        if (cursor!=12000 || model.maxFrame!=12000 || model.UndoCursor()>=mdl::kUndoHistoryDepth)
            return;
        const auto& u=model.undoRings[0].slots[model.UndoCursor()];
        if (u.operation!=mdl::UndoOperation::BoneKeys || u.frame!=0 || !u.bonePose ||
            !u.keySnapshots || u.recordCount!=12001) return;
        BY_HANDLE_FILE_INFORMATION pinAfter{}, descriptorAfter{};
        const auto descriptor=_get_osfhandle(fd);
        if (descriptor==-1 || descriptor==-2 || !file_info(pin_,pinAfter) ||
            !file_info(reinterpret_cast<HANDLE>(descriptor),descriptorAfter) ||
            !same_file(owned_,pinAfter) || !same_file(owned_,descriptorAfter)) return;

        const auto* keys=model.boneKeys;
        for (unsigned i=0; i<=12000u; ++i) {
            const auto& k=keys[i];
            const auto& ur=u.keySnapshots[i];
            if (k.frame!=i || k.next!=(i==12000u?0u:i+1u) || k.previous!=(i?i-1u:0u) ||
                k.reserved[0] || k.reserved[1] || ur.index!=static_cast<int>(i) ||
                ur.key.frame || ur.key.next || ur.key.previous ||
                ur.key.reserved[0] || ur.key.reserved[1]) return;
        }
        if (u.bonePose[0].boneIndex!=0 || u.bonePose[0].reserved[0] ||
            u.bonePose[0].reserved[1] || u.bonePose[0].reserved[2]) return;
        Header h{{'D','T','D','V','M','D','0','1'},{},GetCurrentProcessId(),GetCurrentThreadId(),
                 12000u,1u,12001u,hits,admitted?1u:0u,samples_,cursor,model.maxFrame,u.frame,
                 static_cast<std::uint32_t>(u.operation),rate_,{},sample_sum_,file_size_};
        std::memcpy(h.nonce,nonce_,sizeof h.nonce);
        std::memcpy(h.qpc,qpc_,sizeof h.qpc);
        static_assert(sizeof(mdl::BoneKey)==60 && sizeof(mdl::BoneKeyUndoEntry)==64 &&
                      sizeof(mdl::BonePoseSnapshot)==36);
        const HANDLE output=CreateFileW(out_,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if (output==INVALID_HANDLE_VALUE) return;
        constexpr char seal[8]={'D','T','D','V','M','E','N','D'};
        if (emit(output,&h,sizeof h) && emit(output,keys,12001u*60u) &&
            emit(output,u.bonePose,36u) && emit(output,u.keySnapshots,12001u*64u) &&
            FlushFileBuffers(output)) (void)emit(output,seal,sizeof seal);
        CloseHandle(output);
    }
};
} // namespace mikudancestudio::vmd_tape
