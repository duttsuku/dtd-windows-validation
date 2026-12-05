#pragma once
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0602
#endif
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <cwchar>
#include <string>

namespace dtd_trace {
inline constexpr long long max_file_bytes=256LL*1024*1024;
struct File final {
    HANDLE h=INVALID_HANDLE_VALUE;
    File()=default; File(const File&)=delete; File& operator=(const File&)=delete;
    ~File(){if(h!=INVALID_HANDLE_VALUE) CloseHandle(h);}
    explicit operator bool() const noexcept{return h!=INVALID_HANDLE_VALUE;}
};
inline bool exact_i(const std::wstring& a,const std::wstring& b) {
    return CompareStringOrdinal(a.c_str(),-1,b.c_str(),-1,TRUE)==CSTR_EQUAL;
}
inline std::wstring final_name(HANDLE h) {
    wchar_t name[1024]{};
    const DWORD n=GetFinalPathNameByHandleW(h,name,1024,FILE_NAME_NORMALIZED|VOLUME_NAME_DOS);
    return n>0&&n<1024?std::wstring(name,n):std::wstring();
}
inline bool regular(HANDLE h,bool directory) {
    BY_HANDLE_FILE_INFORMATION i{};
    if(!GetFileInformationByHandle(h,&i)) return false;
    return !(i.dwFileAttributes & (FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DEVICE)) &&
           (((i.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)!=0)==directory);
}
inline bool runner_env(const wchar_t* k,const wchar_t* wanted) {
    wchar_t b[48]{};
    const DWORD n=GetEnvironmentVariableW(k,b,48);
    return n>0&&n<48&&std::wcscmp(b,wanted)==0;
}
inline bool token_ok(const wchar_t* s) {
    if(std::wcslen(s)!=40 || std::wcsncmp(s,L"dtd-cpu-",8)!=0) return false;
    for(unsigned i=8;i<40;++i)
        if(!((s[i]>=L'0'&&s[i]<=L'9')||(s[i]>=L'a'&&s[i]<=L'f'))) return false;
    return true;
}
struct OwnedTrace final {
    File runner,dir,file;
    std::wstring path;
    unsigned long long bytes{};
    bool open(const wchar_t* token,bool merged) {
        if(!token_ok(token)||!runner_env(L"GITHUB_ACTIONS",L"true")||
           !runner_env(L"RUNNER_OS",L"Windows")||!runner_env(L"RUNNER_ENVIRONMENT",L"github-hosted"))
            return false;
        wchar_t root_buf[512]{};
        const DWORD n=GetEnvironmentVariableW(L"RUNNER_TEMP",root_buf,512);
        if(n<4||n>=512||root_buf[1]!=L':'||root_buf[2]!=L'\\') return false;
        std::wstring root(root_buf,n);
        while(root.size()>3&&root.back()==L'\\') root.pop_back();
        const auto sub=root+L"\\"+token;
        const auto* leaf=merged?L"cpu.etl":L"kernel.etl";
        path=sub+L"\\"+leaf;
        const DWORD direct_dir=FILE_FLAG_BACKUP_SEMANTICS|FILE_FLAG_OPEN_REPARSE_POINT;
        const DWORD dirs=FILE_SHARE_READ|FILE_SHARE_WRITE;
        runner.h=CreateFileW(root.c_str(),FILE_READ_ATTRIBUTES,dirs,nullptr,OPEN_EXISTING,direct_dir,nullptr);
        dir.h=CreateFileW(sub.c_str(),FILE_READ_ATTRIBUTES,dirs,nullptr,OPEN_EXISTING,direct_dir,nullptr);
        if(!runner||!dir||!regular(runner.h,true)||!regular(dir.h,true)) return false;
        const auto resolved=final_name(runner.h);
        if(resolved.size()<7||resolved.compare(0,4,L"\\\\?\\")!=0||resolved[5]!=L':'||
           !exact_i(final_name(dir.h),resolved+L"\\"+token)) return false;
        file.h=CreateFileW(path.c_str(),GENERIC_READ|FILE_READ_ATTRIBUTES,FILE_SHARE_READ,nullptr,
                           OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT|FILE_FLAG_SEQUENTIAL_SCAN,nullptr);
        LARGE_INTEGER size{};
        if(!file||!regular(file.h,false)||!exact_i(final_name(file.h),resolved+L"\\"+token+L"\\"+leaf)||
           !GetFileSizeEx(file.h,&size)||size.QuadPart<64||size.QuadPart>max_file_bytes) return false;
        bytes=static_cast<unsigned long long>(size.QuadPart);
        return true;
    }
};
}
