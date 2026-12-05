#pragma once
#include <Windows.h>
#include <cstdint>
#include <cstddef>
#include <cstring>
#include <cwchar>
#include <io.h>

namespace mikudancestudio::uv_tape {
class Load {
    HANDLE pin_{INVALID_HANDLE_VALUE};
    wchar_t out_[1024]{};
    char nonce_[32]{};
    std::int64_t qpc_[6]{};
    std::int64_t rate_{};
    std::uint32_t mask_{};
    unsigned marks_{};
    bool armed_{}, done_{}, visual_{};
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
        char magic[8]; // DTDPUV01
        char nonce[32];
        std::uint32_t pid, tid, mask;
        std::uint32_t counts[2];
        std::int64_t frequency, qpc[6]; // whole, P0, P1, F0, F1, whole-end
    };
#pragma pack(pop)
    static_assert(sizeof(Header) == 116);
    BY_HANDLE_FILE_INFORMATION owned_{};
public:
    explicit Load(int fd) noexcept {
        wchar_t n[33]{}, owned[1024]{}, enable[2]{};
        if (!env(L"DTD_PMX_UV_TAPE", enable, 2) || enable[0] != L'1' ||
            !env(L"DTD_PMX_UV_TAPE_NONCE", n, 33) ||
            !env(L"DTD_PMX_UV_TAPE_FIXTURE", owned, 1024) ||
            !env(L"DTD_PMX_UV_TAPE_OUTPUT", out_, 1024)) return;
        if (out_[0] == L'\\' || owned[0] == L'\\' ||
            out_[1] != L':' || owned[1] != L':' ||
            out_[2] != L'\\' || owned[2] != L'\\') return;
        // The caller must select a fresh filename in a precreated owned directory.
        if (GetFileAttributesW(out_) != INVALID_FILE_ATTRIBUTES ||
            GetLastError() != ERROR_FILE_NOT_FOUND) return;
        wchar_t visual[2]{};
        SetLastError(ERROR_SUCCESS);
        const auto visualLen=GetEnvironmentVariableW(L"DTD_PMX_UV_TAPE_VISUAL",visual,2);
        if(visualLen!=0) {
            if(visualLen!=1 || visual[0]!=L'1') return;
            visual_=true;
            const wchar_t* leaf=std::wcsrchr(owned,L'\\');
            if(!leaf || std::wcscmp(leaf+1,L"UvContrastProbe.pmx")!=0)return;
            const std::ptrdiff_t parentEnd=leaf-owned;
            if(parentEnd<6 || std::wcsncmp(leaf-6,L"\\model",6)!=0)return;
        } else if(GetLastError()!=ERROR_ENVVAR_NOT_FOUND) {
            return; // An explicit empty/invalid variant does not fall back.
        }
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
        if (!file_info(pin_, owned_) || !same_file(owned_, actual) || owned_.nFileSizeHigh) return;
        const auto bytes=owned_.nFileSizeLow;
        if(visual_ ? bytes!=1377u :
           (bytes!=4194399u && bytes!=1571511u && bytes!=1576621u)) return;
        LARGE_INTEGER f{};
        if (!QueryPerformanceFrequency(&f) || f.QuadPart <= 0 || !read_time(qpc_[0])) return;
        rate_=f.QuadPart;
        armed_=true;
    }
    ~Load() { if (pin_ != INVALID_HANDLE_VALUE) CloseHandle(pin_); }
    Load(const Load&)=delete;
    Load& operator=(const Load&)=delete;
    void mark(unsigned m) noexcept {
        if (!armed_) return;
        if (m >= 4 || m != marks_ || !read_time(qpc_[m+1]) || qpc_[m+1]<qpc_[m]) {
            armed_=false; return;
        }
        ++marks_;
    }
    void fast_mask(unsigned m) noexcept {
        if (m>3 || marks_!=4) { armed_=false; return; }
        mask_=static_cast<std::uint32_t>(m);
    }
    template<class Model> void finish(const Model& model) noexcept {
        if (!armed_ || done_) return;
        done_=true;
        if (marks_!=4 || !read_time(qpc_[5]) || qpc_[5]<qpc_[4] ||
            qpc_[5]<=qpc_[0]) return;

        // QPC has stopped: evidence checks and disk output are outside timing.
        BY_HANDLE_FILE_INFORMATION after{};
        if (!file_info(pin_, after) || !same_file(owned_, after) ||
            model.pmxAdditionalUvCount != 2u || model.uvMorphCounts.byFamily[0] != 0 ||
            model.uvMorphCounts.byFamily[3] != 0 || model.uvMorphCounts.byFamily[4] != 0) return;
        Header h{{'D','T','D','P','U','V','0','1'},{},GetCurrentProcessId(),
                 GetCurrentThreadId(),mask_,{},rate_,{}};
        if(visual_) {
            if(model.vertexCount!=8 || model.morphCount!=3 || !model.morphs || !model.pmxVertices ||
               model.morphs[0].type!=4 || model.morphs[1].type!=5 || model.morphs[2].type!=4 ||
               std::strcmp(model.morphs[0].name,"Unchanged")!=0 ||
               std::strcmp(model.morphs[1].name,"UVCase1")!=0 ||
               std::strcmp(model.morphs[2].name,"UVCase2")!=0 ||
               model.uvMorphCounts.byFamily[1]!=4 || model.uvMorphCounts.byFamily[2]!=4 ||
               (mask_!=0 && mask_!=3)) return;
            h.magic[7]='2'; // distinct held 8-vertex visual witness, same sealed wire layout
        }
        std::memcpy(h.nonce,nonce_,sizeof h.nonce);
        std::memcpy(h.qpc,qpc_,sizeof h.qpc);
        using Entry = mdl::PmxUvMorphEntry;
        static_assert(sizeof(Entry)==20 && offsetof(Entry,offset)==4);
        for (unsigned f=0;f<2;++f) {
            const auto c=model.uvMorphCounts.byFamily[f+1];
            if (c<=0 || c>8192 || !model.uvMorphTables.byFamily[f+1]) return;
            h.counts[f]=static_cast<std::uint32_t>(c);
        }
        const HANDLE out=CreateFileW(out_,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if (out==INVALID_HANDLE_VALUE) return;
        constexpr char seal[8]={'D','T','D','U','V','E','N','D'};
        if (emit(out,&h,sizeof h) &&
            emit(out,model.uvMorphTables.byFamily[1],h.counts[0]*sizeof(Entry)) &&
            emit(out,model.uvMorphTables.byFamily[2],h.counts[1]*sizeof(Entry)) &&
            FlushFileBuffers(out))
            (void)emit(out,seal,sizeof seal);
        CloseHandle(out);
    }
};
} // namespace mikudancestudio::uv_tape
