#include "owned_etl_path.hpp"
#include <bcrypt.h>
#include <array>
#include <cstdio>
#include <vector>

namespace {
struct Algorithm {
    BCRYPT_ALG_HANDLE h{};
    ~Algorithm(){if(h) BCryptCloseAlgorithmProvider(h,0);}
};
struct Hash {
    BCRYPT_HASH_HANDLE h{};
    ~Hash(){if(h) BCryptDestroyHash(h);}
};
bool success(NTSTATUS s){return s>=0;}
std::string hex(const unsigned char* b,std::size_t n) {
    constexpr char alphabet[]="0123456789abcdef";
    std::string out;out.reserve(n*2);
    for(std::size_t i=0;i<n;++i){out+=alphabet[b[i]>>4];out+=alphabet[b[i]&15];}
    return out;
}
int unknown(){std::puts("{\"status\":\"unverified_file_snapshot\"}");return 2;}
}
int wmain(int argc,wchar_t** argv) {
    if(argc!=3) return unknown();
    const bool merged=std::wcscmp(argv[2],L"merged")==0;
    if(!merged&&std::wcscmp(argv[2],L"kernel")!=0) return unknown();
    dtd_trace::OwnedTrace trace;
    if(!trace.open(argv[1],merged)) return unknown();
    FILE_ID_INFO identity{}, after{};
    if(!GetFileInformationByHandleEx(trace.file.h,FileIdInfo,&identity,sizeof identity)) return unknown();
    Algorithm alg;
    if(!success(BCryptOpenAlgorithmProvider(&alg.h,BCRYPT_SHA256_ALGORITHM,nullptr,0))) return unknown();
    DWORD object_size{},length{};
    if(!success(BCryptGetProperty(alg.h,BCRYPT_OBJECT_LENGTH,reinterpret_cast<PUCHAR>(&object_size),
                                 sizeof object_size,&length,0))||length!=sizeof object_size||
        object_size<1||object_size>1024*1024) return unknown();
    std::vector<unsigned char> work(object_size);
    auto buffer=std::vector<unsigned char>(65536);
    Hash hashed;
    if(!success(BCryptCreateHash(alg.h,&hashed.h,work.data(),object_size,nullptr,0,0))) return unknown();
    unsigned long long total{};
    while(true) {
        DWORD got{};
        if(!ReadFile(trace.file.h,buffer.data(),static_cast<DWORD>(buffer.size()),&got,nullptr)) return unknown();
        if(!got) break;
        total+=got;
        if(total>trace.bytes||!success(BCryptHashData(hashed.h,buffer.data(),got,0))) return unknown();
    }
    std::array<unsigned char,32> digest{};
    LARGE_INTEGER size{};
    if(total!=trace.bytes||!GetFileSizeEx(trace.file.h,&size)||size.QuadPart!=static_cast<long long>(total)||
        !GetFileInformationByHandleEx(trace.file.h,FileIdInfo,&after,sizeof after)||
        after.VolumeSerialNumber!=identity.VolumeSerialNumber||
        hex(after.FileId.Identifier,16)!=hex(identity.FileId.Identifier,16)||
        !success(BCryptFinishHash(hashed.h,digest.data(),static_cast<ULONG>(digest.size()),0))) return unknown();
    const auto id=hex(identity.FileId.Identifier,16);
    if(id==std::string(32,'0')) return unknown();
    std::printf("{\"leaf\":\"%s\",\"file_id\":\"%s\",\"volume\":\"%016llx\",\"sha256\":\"%s\",\"bytes\":%llu}\n",
        merged?"cpu.etl":"kernel.etl",id.c_str(),static_cast<unsigned long long>(identity.VolumeSerialNumber),
        hex(digest.data(),digest.size()).c_str(),total);
    return 0;
}
