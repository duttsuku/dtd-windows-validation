#pragma once
#include <Windows.h>
#include <cstdint>
#include <limits>

namespace dtd_diag::hour_stage {
inline bool thread_cpu_100ns(std::uint64_t& out) noexcept {
    FILETIME created{},exited{},kernel{},user{};
    if (!GetThreadTimes(GetCurrentThread(),&created,&exited,&kernel,&user)) return false;
    const auto full=[](FILETIME x) {
        return (static_cast<std::uint64_t>(x.dwHighDateTime)<<32)|x.dwLowDateTime;
    };
    const auto k=full(kernel),u=full(user);
    if (k>std::numeric_limits<std::uint64_t>::max()-u) return false;
    out=k+u;
    return true;
}

// Raw same-thread execution cycles. These are NOT time; never convert them
// to seconds or compare across hosts/clock modes without separate qualification.
inline bool thread_cycles(std::uint64_t& out) noexcept {
    ULONG64 value{};
    if (!QueryThreadCycleTime(GetCurrentThread(),&value)) return false;
    out=value;
    return true;
}
} // namespace dtd_diag::hour_stage
