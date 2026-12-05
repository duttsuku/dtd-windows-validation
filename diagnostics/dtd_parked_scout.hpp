#pragma once
// Diagnostic only. Dedicated bounded pool; never nest a call on this instance.
// The observer callback is concurrently invoked for independent indices; its
// capture and all externally owned buffers must remain valid until Run returns.
#include <array>
#include <atomic>
#include <condition_variable>
#include <cstddef>
#include <exception>
#include <mutex>
#include <stdexcept>
#include <thread>
#include <type_traits>

class DtdParkedScout final {
    static constexpr unsigned Limit=4;
    template<class F> struct Work {
        explicit Work(F& op) noexcept : fn(op) {}
        F& fn;
        std::array<std::exception_ptr,Limit> errors{};
        static void Apply(void* ptr, unsigned lane, std::size_t first, std::size_t last) noexcept {
            auto& work=*static_cast<Work*>(ptr);
            for (auto i=first; i<last; ++i) {
                try { work.fn(i); }
                catch (...) { if (!work.errors[lane]) work.errors[lane]=std::current_exception(); }
            }
        }
    };
    struct Job {
        void* context=nullptr;
        void (*fn)(void*,unsigned,std::size_t,std::size_t) noexcept=nullptr;
        std::size_t n=0;
    };
    static void Lane(Job job, unsigned lane, unsigned team) noexcept {
        const auto q=job.n/team, r=job.n%team;
        const auto first=q*lane+(lane<r?lane:r);
        job.fn(job.context,lane,first,first+q+(lane<r?1:0));
    }
    const unsigned team_;
    std::array<std::thread,Limit-1> workers_{};
    std::atomic_flag busy_=ATOMIC_FLAG_INIT;
    std::mutex mutex_;
    std::condition_variable ready_,done_;
    Job job_{};
    unsigned remaining_=0;
    // Boolean is sufficient: Run always waits for every worker to acknowledge
    // the published generation before another publication can occur.
    bool epoch_=false, stopping_=false;
    void Worker(unsigned lane) noexcept {
        bool seen=false;
        std::unique_lock<std::mutex> lock(mutex_);
        for (;;) {
            ready_.wait(lock,[&]{return stopping_||seen!=epoch_;});
            if (stopping_) return;
            seen=epoch_;
            const auto job=job_;
            lock.unlock();
            Lane(job,lane,team_);
            lock.lock();
            if (--remaining_==0) done_.notify_one();
        }
    }
    void Stop() noexcept {
        { std::lock_guard<std::mutex> lock(mutex_); stopping_=true; }
        ready_.notify_all();
        for (auto& worker:workers_) if (worker.joinable()) worker.join();
    }
public:
    explicit DtdParkedScout(unsigned team):team_(team) {
        if (team_<1||team_>Limit) throw std::invalid_argument("diagnostic team must be 1..4");
        try {
            for (unsigned i=1;i<team_;++i)
                workers_[i-1]=std::thread([this,i]{Worker(i);});
        } catch (...) { Stop(); throw; }
    }
    DtdParkedScout(const DtdParkedScout&)=delete;
    DtdParkedScout& operator=(const DtdParkedScout&)=delete;
    // Owner must keep the pool alive throughout every call and destroy it only
    // once users have stopped. Like std::thread, no concurrent destruction.
    ~DtdParkedScout() { Stop(); }

    template<class F>
    void Run(std::size_t n, F&& fn) {
        if (busy_.test_and_set(std::memory_order_acquire))
            throw std::logic_error("concurrent/recursive scout call rejected");
        struct Release {
            std::atomic_flag& f;
            ~Release(){f.clear(std::memory_order_release);}
        } release{busy_};
        if (n==0) return;
        // Wrap the callable in an object's lambda so raw function references
        // and const functors also get a valid erased context.
        auto op=[&fn](std::size_t i){fn(i);};
        Work<decltype(op)> work(op);
        const Job job{&work,&Work<decltype(op)>::Apply,n};
        if (team_>1) {
            std::lock_guard<std::mutex> lock(mutex_);
            job_=job; remaining_=team_-1; epoch_=!epoch_;
        }
        if (team_>1) ready_.notify_all();
        Lane(job,0,team_);
        if (team_>1) {
            std::unique_lock<std::mutex> lock(mutex_);
            done_.wait(lock,[&]{return remaining_==0;});
            job_=Job{};
        }
        // Drain every lane even on callback failures; only then rethrow the
        // first lane's first exception. Each index was attempted once.
        for (const auto& error:work.errors) if (error) std::rethrow_exception(error);
    }
};

