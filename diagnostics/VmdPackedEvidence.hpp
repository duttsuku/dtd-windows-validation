#pragma once
#include <Windows.h>
#include <cstdint>
#include <cstring>
#include <io.h>
namespace mikudancestudio::vmd_packed_evidence {
class Tape {
    HANDLE pin_{INVALID_HANDLE_VALUE};
    BY_HANDLE_FILE_INFORMATION file_{};
    int fd_{-1};
    wchar_t out_[1024]{};
    char nonce_[32]{};
    std::int64_t hz_{},begin_{},end_{},p0_{},p1_{},g0_{},rsum_{},gsum_{},rmax_{},gmax_{};
    unsigned pcount_{},gcount_{},active_{};
    bool armed_{},requested_{},sealed_{};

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
        char magic[8], nonce[32];
        std::uint32_t pid,tid,requested,packed,parser_samples,registrar_samples,tail_hits,tail_admitted;
        std::int64_t hz,begin,end,parser_ticks,registrar_ticks,parser_max,registrar_max,
            file_size,begin_offset,end_offset;
    };
#pragma pack(pop)
    static_assert(sizeof(Header)==152);
    static bool sampled(unsigned k) noexcept { return k%64u==0; }
    static bool accum(std::int64_t a,std::int64_t b,std::int64_t& total,std::int64_t& maximum) noexcept {
        if (a<=0 || b<a || b-a>1000000000000LL) return false;
        const auto dt=b-a;
        total+=dt;
        if(dt>maximum) maximum=dt;
        return true;
    }
    bool file_match() const noexcept {
        const auto raw=_get_osfhandle(fd_);
        BY_HANDLE_FILE_INFORMATION a{},b{};
        return raw!=-1 && raw!=-2 &&
            file_info(reinterpret_cast<HANDLE>(raw),a) && file_info(pin_,b) &&
            same_file(a,file_) && same_file(b,file_);
    }
public:
    Tape(int fd,bool is_v2,unsigned n) noexcept : fd_(fd) {
        wchar_t enable[2]{},nonce[33]{},path[1024]{},request[2]{};
        if (!is_v2 || n!=12000u ||
            !env(L"DTD_VMD_PACKED_TAPE",enable,2) || enable[0]!=L'1' ||
            !env(L"DTD_VMD_PACKED_TAPE_NONCE",nonce,33) ||
            !env(L"DTD_VMD_PACKED_FIXTURE",path,1024) ||
            !env(L"DTD_VMD_PACKED_TAPE_OUTPUT",out_,1024)) return;
        if (path[0]==L'\\' || path[1]!=L':' || path[2]!=L'\\' ||
            out_[0]==L'\\' || out_[1]!=L':' || out_[2]!=L'\\') return;
        bool any=false;
        for(unsigned i=0;i<32;++i) {
            if (!((nonce[i]>=L'0' && nonce[i]<=L'9') || (nonce[i]>=L'a' && nonce[i]<=L'f'))) return;
            nonce_[i]=static_cast<char>(nonce[i]); any|=nonce[i]!=L'0';
        }
        if (!any || GetFileAttributesW(out_)!=INVALID_FILE_ATTRIBUTES ||
            GetLastError()!=ERROR_FILE_NOT_FOUND) return;
        LARGE_INTEGER f{};
        if (!QueryPerformanceFrequency(&f) || f.QuadPart<=0) return;
        pin_=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,
                         FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
        if (!file_info(pin_,file_) || !file_match() || file_.nFileSizeHigh ||
            file_.nFileSizeLow!=1332074u || _telli64(fd_)!=54) return;
        requested_=env(L"DTD_VMD_PACKED_BONES",request,2) && request[0]==L'1';
        hz_=f.QuadPart; armed_=true;
    }
    ~Tape(){if(pin_!=INVALID_HANDLE_VALUE)CloseHandle(pin_);}
    Tape(const Tape&)=delete;
    Tape& operator=(const Tape&)=delete;
    void begin() noexcept {
        if (armed_ && !read_time(begin_)) armed_=false;
    }
    void parse_begin(unsigned k) noexcept {
        if (!armed_ || !sampled(k)) return;
        if (active_ || !begin_ || k/64u!=pcount_ || gcount_!=pcount_ || !read_time(p0_))
            armed_=false;
        else active_=1;
    }
    void parse_end(unsigned k) noexcept {
        if (!armed_ || !sampled(k)) return;
        if(active_!=1 || !read_time(p1_) || !accum(p0_,p1_,rsum_,rmax_))
            armed_=false;
        else {++pcount_;active_=2;}
    }
    void register_begin(unsigned k) noexcept {
        if (!armed_ || !sampled(k)) return;
        if(active_!=2 || !read_time(g0_) || g0_<p1_) armed_=false;
        else active_=3;
    }
    void register_end(unsigned k) noexcept {
        if (!armed_ || !sampled(k)) return;
        std::int64_t q{};
        if(active_!=3 || !read_time(q) || !accum(g0_,q,gsum_,gmax_))
            armed_=false;
        else {++gcount_;active_=0;}
    }
    void stop() noexcept {
        if (!armed_ || active_ || !begin_ || pcount_!=188u || gcount_!=188u ||
            !read_time(end_) || end_<=begin_ ||
            rsum_+gsum_>end_-begin_) { armed_=false; return; }
        sealed_=true;
    }
    void finish(bool success,unsigned packed,bool packed_complete,unsigned tail_hits,bool tail_admitted) noexcept {
        if(!armed_ || !sealed_ || !success || !file_match() || _telli64(fd_)!=1332054 ||
           !tail_admitted || tail_hits!=11999u ||
           (requested_?(!packed_complete || packed!=12000u):(packed_complete || packed!=0u))) return;
        sealed_=false;
        Header h{{'D','T','D','V','P','K','0','1'},{},
                 GetCurrentProcessId(),GetCurrentThreadId(),requested_?1u:0u,packed,pcount_,gcount_,
                 tail_hits,tail_admitted?1u:0u,hz_,begin_,end_,rsum_,gsum_,rmax_,gmax_,1332074,54,1332054};
        std::memcpy(h.nonce,nonce_,sizeof nonce_);
        const HANDLE out=CreateFileW(out_,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(out==INVALID_HANDLE_VALUE) return;
        constexpr char seal[8]={'D','T','D','V','P','E','N','D'};
        if (emit(out,&h,sizeof h) && FlushFileBuffers(out)) (void)emit(out,seal,sizeof seal);
        CloseHandle(out);
    }
};
} // namespace mikudancestudio::vmd_packed_evidence
