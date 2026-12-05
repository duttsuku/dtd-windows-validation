#pragma once
#include <cstdint>
namespace dtd_etl {
enum class Status { unknown, lost, verified };
enum class Reason {
    ok, positive_counter, unowned_file, open_failed, incomplete_header,
    consumption_failed, consumption_limit, inconsistent_header, close_failed
};
struct Header {
    std::int64_t start{}, end{};
    std::uint32_t written{}, events{}, buffers{}, pointer_size{};
};
struct Observation {
    bool owned{}, opened{}, consumed{}, bounded{}, closed{};
    std::uint32_t buffers_seen{};
    Header first{}, last{};
};
struct Result {
    Status status{};
    Reason reason{};
};
constexpr bool finalized(Header h) noexcept {
    return h.start>0 && h.end>h.start && h.written>0 &&
           (h.pointer_size==4 || h.pointer_size==8);
}
constexpr Result assess(Observation o) noexcept {
    using S=Status; using R=Reason;
    if (!o.owned) return {S::unknown,R::unowned_file};
    if (!o.opened) return {S::unknown,R::open_failed};
    if (!finalized(o.first)) return {S::unknown,R::incomplete_header};
    if (!o.bounded) return {S::unknown,R::consumption_limit};
    if (!o.consumed || !o.buffers_seen) return {S::unknown,R::consumption_failed};
    if (!o.closed) return {S::unknown,R::close_failed};
    // Use stable observations of the SDK's trace-header counters, not the
    // EVENT_TRACE_LOGFILE.EventsLost member (documented as unused).
    const auto a=o.first,b=o.last;
    if (!finalized(b) || a.start!=b.start || a.end!=b.end ||
        a.written!=b.written || a.pointer_size!=b.pointer_size)
        return {S::unknown,R::inconsistent_header};
    if (a.events||a.buffers||b.events||b.buffers) return {S::lost,R::positive_counter};
    return {S::verified,R::ok};
}
}
