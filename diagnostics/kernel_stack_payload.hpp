#pragma once
#include <array>
#include <cstddef>
#include <cstdint>

namespace dtd_export {
inline constexpr std::size_t max_frames=192;
struct Stack {
    std::uint64_t timestamp{};
    std::uint32_t pid{},tid{};
    std::array<std::uint64_t,max_frames> frames{};
    std::size_t count{};
};
inline std::uint64_t little(const unsigned char* b,std::size_t n) noexcept {
    std::uint64_t v=0;
    for(std::size_t i=0;i<n;++i)v|=static_cast<std::uint64_t>(b[i])<<(8*i);
    return v;
}
// Verify the documented StackWalk_Event header/slice against independently
// fetched TDH scalar fields incl Stack1. Do not infer width from host pointer.
inline bool stack_walk(const unsigned char* b,std::size_t bytes,std::size_t width,
                       std::uint64_t time,std::uint32_t pid,std::uint32_t tid,
                       std::uint64_t first,Stack& out) noexcept {
    out={};
    if(!b||width!=8||bytes<16+width||(bytes-16)%width||!time||!pid||!tid||!first||
       little(b,8)!=time||little(b+8,4)!=pid||little(b+12,4)!=tid||little(b+16,width)!=first)
        return false;
    auto n=(bytes-16)/width;
    if(n>max_frames) return false;
    for(std::size_t i=0;i<n;++i) {
        auto pc=little(b+16+i*width,width);
        if(!pc){out={};return false;}
        out.frames[i]=pc;
    }
    out.timestamp=time;out.pid=pid;out.tid=tid;out.count=n;
    return true;
}
}
