#pragma once
#include "kernel_stack_payload.hpp"

namespace dtd_export {
struct Profile {
    std::uint64_t ip{};
    std::uint32_t tid{};
    bool non_process{};
};
// Microsoft PerfView kernel parser, SampledProfile v2, AMD64 native pointers.
// A v3+, cross-arch or truncated payload is a capability miss, never v2 fallback.
inline bool profile_v2(const unsigned char* bytes,std::size_t size,unsigned version,
                       bool width64,Profile& out) {
    if(!bytes||size!=16||version!=2||!width64)return false;
    out=Profile{little(bytes,8),static_cast<std::uint32_t>(little(bytes+8,4)),
                (bytes[14]&3)!=0};
    return out.ip!=0;
}
struct ThreadIds {std::uint32_t pid{},tid{};};
inline bool amd64_thread_ids(const unsigned char* p,std::size_t n,unsigned ver,bool width64,ThreadIds& out) {
    if(!p||!width64||ver<2||ver>5||n<8)return false;
    out=ThreadIds{static_cast<std::uint32_t>(little(p,4)),static_cast<std::uint32_t>(little(p+4,4))};
    return true;
}
inline bool amd64_full_stack(const unsigned char* p,std::size_t n,unsigned ver,bool width64,Stack& out) {
    if(!p||!width64||ver>2||n<24)return false;
    return stack_walk(p,n,8,little(p,8),static_cast<std::uint32_t>(little(p+8,4)),
                      static_cast<std::uint32_t>(little(p+12,4)),little(p+16,8),out);
}
}
