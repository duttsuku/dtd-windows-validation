// Owned synthetic workload: it opens no scene, asset, renderer, or user data.
#include <array>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <thread>
#ifdef _WIN32
#define NOMINMAX
#include <windows.h>
#else
#include <pthread.h>
#include <time.h>
#include <unistd.h>
#endif

using namespace std::chrono_literals;
using I = std::int64_t;
struct Times { I created, user, kernel; };
#ifdef _WIN32
static I ticks(FILETIME f) {
    return static_cast<I>((std::uint64_t(f.dwHighDateTime) << 32) | f.dwLowDateTime);
}
static I qpc(bool frequency = false) {
    LARGE_INTEGER v{};
    if (!(frequency ? QueryPerformanceFrequency(&v) : QueryPerformanceCounter(&v)))
        throw std::runtime_error("QPC unavailable");
    return v.QuadPart;
}
static Times cpu(HANDLE h, bool process = false) {
    FILETIME c{}, e{}, k{}, u{};
    if (!(process ? GetProcessTimes(h, &c, &e, &k, &u) : GetThreadTimes(h, &c, &e, &k, &u)))
        throw std::runtime_error("Windows CPU counters unavailable");
    return {ticks(c), ticks(u), ticks(k)};
}
static I process_id() { return GetCurrentProcessId(); }
static I thread_id(std::jthread& t, int) {
    auto id = GetThreadId(t.native_handle());
    if (!id) throw std::runtime_error("Windows thread ID unavailable");
    return id;
}
static I caller_id() { return GetCurrentThreadId(); }
static Times proc_time() { return cpu(GetCurrentProcess(), true); }
static Times caller_time() { return cpu(GetCurrentThread()); }
static Times worker_time(std::jthread& t, int) { return cpu(t.native_handle()); }
#else
// Local smoke test uses POSIX CPU clocks and synthetic stable identities.
static I clock_ns(clockid_t id) {
    timespec ts{};
    if (clock_gettime(id, &ts)) throw std::runtime_error("clock_gettime failed");
    return static_cast<I>(ts.tv_sec) * 1000000000 + ts.tv_nsec;
}
static I qpc(bool frequency = false) { return frequency ? 1000000000 : clock_ns(CLOCK_MONOTONIC); }
static I process_id() { return getpid(); }
static I thread_id(std::jthread&, int n) { return n + 2; }
static I caller_id() { return 1; }
static Times proc_time() { return {1, clock_ns(CLOCK_PROCESS_CPUTIME_ID) / 100, 0}; }
static Times caller_time() { return {2, clock_ns(CLOCK_THREAD_CPUTIME_ID) / 100, 0}; }
static Times worker_time(std::jthread& t, int n) {
    clockid_t clock{};
    if (pthread_getcpuclockid(t.native_handle(), &clock)) throw std::runtime_error("thread clock unavailable");
    return {3 + n, clock_ns(clock) / 100, 0};
}
#endif

int main(int argc, char** argv) try {
    const std::string_view mode = argc == 3 ? argv[1] : "";
    if (mode != "persistent" && mode != "phase-sensitive") return 2;
    const std::filesystem::path target(argv[2]);
    if (!std::filesystem::create_directory(target))
        throw std::runtime_error("output directory already exists or cannot be created");
    std::atomic<int> active{0};
    const auto worker = [&active](std::stop_token stop, int n) {
        while (!stop.stop_requested()) {
            if (n < active.load(std::memory_order_relaxed))
                std::atomic_signal_fence(std::memory_order_seq_cst);
            else
                std::this_thread::sleep_for(2ms);
        }
    };
    std::array<std::jthread,3> threads{std::jthread(worker,0),std::jthread(worker,1),std::jthread(worker,2)};
    constexpr std::array labels{"ray-off-play-a","ray-off-stopped","ray-off-play-b"};
    const I hz = qpc(true);
    for (int phase=0; phase<3; ++phase) {
        active.store(mode=="phase-sensitive" && phase==1 ? 1 : 3, std::memory_order_relaxed);
        std::this_thread::sleep_for(150ms);
        std::array<Times,4> first{}, last{};
        std::array<I,4> ids{caller_id(),0,0,0};
        const I outer_begin=qpc();
        const auto p0=proc_time();
        first[0]=caller_time();
        for (int i=0; i<3; ++i) {
            ids[i+1]=thread_id(threads[i],i);
            first[i+1]=worker_time(threads[i],i);
        }
        const I inner_begin=qpc();
        std::this_thread::sleep_for(6100ms);
        const I inner_end=qpc();
        last[0]=caller_time();
        for (int i=0; i<3; ++i) last[i+1]=worker_time(threads[i],i);
        const auto p1=proc_time();
        const I outer_end=qpc();
        const double scale=1e-7 * hz / (inner_end-inner_begin);
        std::ofstream out(target/(std::string(labels[phase])+".json"));
        out.exceptions(std::ios::failbit | std::ios::badbit);
        out << std::setprecision(12)
            << "{\"format\":1,\"label\":\"" << labels[phase] << "\",\"pid\":" << process_id()
            << ",\"window_tid\":" << ids[0] << ",\"process_created_100ns\":" << p0.created
            << ",\"frequency\":" << hz << ",\"outer_begin\":" << outer_begin
            << ",\"inner_begin\":" << inner_begin << ",\"inner_end\":" << inner_end
            << ",\"outer_end\":" << outer_end
            << ",\"process_cpu\":" << ((p1.user-p0.user)+(p1.kernel-p0.kernel))*scale
            << ",\"threads\":[";
        for (int i=0; i<4; ++i) {
            if (last[i].created != first[i].created) throw std::runtime_error("thread generation changed");
            const auto u=last[i].user-first[i].user, k=last[i].kernel-first[i].kernel;
            out << (i ? ",{" : "{") << "\"Tid\":" << ids[i] << ",\"Created100ns\":" << first[i].created
                << ",\"User\":" << u*scale << ",\"Kernel\":" << k*scale << ",\"Total\":" << (u+k)*scale << "}";
        }
        out << "]}\n";
        out.close();
    }
    return 0;
} catch (const std::exception& e) {
    std::cerr << "fixture failed: " << e.what() << '\n';
    return 1;
}
