#pragma once
#include <Windows.h>
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <io.h>
#include "mikudancestudio/clipboard_layout.hpp"

namespace mikudancestudio::vmd_packed_trial {
class Reader {
    HANDLE pin_{INVALID_HANDLE_VALUE};
    BY_HANDLE_FILE_INFORMATION file_{};
    int fd_{-1};
    unsigned next_{};
    bool ready_{};
public:
    enum class Decline : unsigned { none=0, short_read=1, name_boundary=2, failed_rewind=3 };
    struct Boundary { Decline reason{}; unsigned ordinal{}; std::int64_t before{}, after{}, restored{}; };
private:
    Boundary boundary_{};

    static bool env(const wchar_t* key, wchar_t* value, DWORD cap) noexcept {
        const auto n = GetEnvironmentVariableW(key, value, cap);
        return n != 0 && n < cap;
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

public:
    enum class Result { packed, use_legacy, abort_import };
    Reader(int fd,bool v2,unsigned records) noexcept : fd_(fd) {
        wchar_t enable[2]{}, path[1024]{};
        if (!v2 || records!=12000u ||
            !env(L"DTD_VMD_PACKED_BONES",enable,2) || enable[0]!=L'1' ||
            !env(L"DTD_VMD_PACKED_FIXTURE",path,1024) ||
            path[0]==L'\\' || path[1]!=L':' || path[2]!=L'\\') return;
        const auto raw=_get_osfhandle(fd);
        BY_HANDLE_FILE_INFORMATION actual{};
        if (raw==-1 || raw==-2 || !file_info(reinterpret_cast<HANDLE>(raw),actual)) return;
        pin_=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,
                         FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
        if (file_info(pin_,file_) && same_file(actual,file_) && !file_.nFileSizeHigh &&
            file_.nFileSizeLow==1332074u && _telli64(fd_)==54)
            ready_=true;
    }
    ~Reader() { if (pin_!=INVALID_HANDLE_VALUE) CloseHandle(pin_); }
    Reader(const Reader&)=delete;
    Reader& operator=(const Reader&)=delete;
    bool engaged() const noexcept { return ready_; }
    unsigned packed_records() const noexcept { return next_; }
    Boundary boundary() const noexcept { return boundary_; }
    Result read(unsigned k,char (&text)[256],mdl::BoneClipboardRecord& out,
                unsigned int& scratch,unsigned short& word) noexcept {
        if (!ready_) return Result::use_legacy;
        if (k!=next_ || k>=12000u) return Result::abort_import;
        unsigned char data[111];
        const auto got=_read(fd_,data,sizeof data);
        const bool short_read=got!=static_cast<int>(sizeof data);
        if (short_read || (!std::memchr(data,0,15) && !std::memchr(data,10,15))) {
            ready_=false;
            const std::int64_t restore=54+static_cast<std::int64_t>(k)*111;
            boundary_={short_read?Decline::short_read:Decline::name_boundary,k,restore,_telli64(fd_),0};
            boundary_.restored=_lseeki64(fd_,restore,SEEK_SET);
            if (boundary_.restored!=restore) {
                boundary_.reason=Decline::failed_rewind;
                return Result::abort_import;
            }
            return Result::use_legacy;
        }
        static_assert(sizeof(out.frame)==4 && sizeof(out.position)==12 &&
                      sizeof(out.rotation)==16 && sizeof(out.interpolation)==16 &&
                      sizeof(word)==2 && sizeof(scratch)==4);
        std::memcpy(text,data,15);
        if (char* nl=std::strchr(text,10)) *nl=0;
        // Same name operation and suffix as stock. No new CP932 normalization.
        strcpy_s(out.name,text);
        std::memcpy(&out.frame,data+15,4);
        std::memcpy(out.position,data+19,12);
        std::memcpy(out.rotation,data+31,16);
        for (unsigned ch=0;ch<4;++ch)
            for (unsigned row=0;row<4;++row)
                out.interpolation[ch+4*row]=data[47+16*ch+4*row];
        std::memcpy(&word,data+49,2);
        out.physicsDisabled=static_cast<unsigned char>(word==3939);
        std::memcpy(&scratch,data+107,4);
        ++next_;
        return Result::packed;
    }
    bool complete() const noexcept {
        if (!ready_ || next_!=12000u || _telli64(fd_)!=1332054) return false;
        BY_HANDLE_FILE_INFORMATION a{},b{};
        const auto raw=_get_osfhandle(fd_);
        return raw!=-1 && raw!=-2 && file_info(reinterpret_cast<HANDLE>(raw),a) &&
            file_info(pin_,b) && same_file(a,file_) && same_file(b,file_);
    }
};
} // namespace mikudancestudio::vmd_packed_trial
