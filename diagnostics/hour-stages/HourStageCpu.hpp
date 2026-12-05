#pragma once
#include <array>
#include <cstdint>
#include <limits>

namespace dtd_diag::hour_stage {

enum class Stage : unsigned { actual_bullet, bone_morph_guarded, pmx_deformation };
using ReadTicks = bool(*)(std::uint64_t&) noexcept;

struct Measure {
    std::uint64_t calls{}, sampled{}, completed_samples{}, nonzero{}, read_errors{}, tick_sum{};
    std::uint64_t largest{}, minimum_nonzero{};
    bool overflow{}, clock_reversal{}, reentered{};
    [[nodiscard]] bool clean() const noexcept {
        return !overflow && !clock_reversal && !reentered && !read_errors &&
            sampled == completed_samples && completed_samples <= calls;
    }
};

// Supply a separately verified conservative per-endpoint uncertainty (not the
// minimum observed CPU tick) and observer overhead bound for this runner.
// Do not claim savings from this result: it qualifies direct UI CPU only.
struct Calibration {
    std::uint64_t endpoint_bound_ticks{}, scope_overhead_bound_ticks{};
    bool verified{};
};
struct Assessment {
    bool resolved{};
    std::uint64_t conservative_lower_ticks{}, uncertainty_ticks{};
};
inline Assessment assess(const Measure& m, Calibration c) noexcept {
    if (!m.clean() || !c.verified || !c.endpoint_bound_ticks || m.nonzero<8 ||
        c.endpoint_bound_ticks >
            (std::numeric_limits<std::uint64_t>::max()-c.scope_overhead_bound_ticks)/2)
        return {};
    const auto cost=2*c.endpoint_bound_ticks+c.scope_overhead_bound_ticks;
    if (!cost || m.completed_samples>std::numeric_limits<std::uint64_t>::max()/cost)
        return {};
    const auto max_error=m.completed_samples*cost;
    return {m.tick_sum>max_error,m.tick_sum>max_error ? m.tick_sum-max_error : 0,max_error};
}

class Collector {
public:
    Collector(ReadTicks read, std::uint32_t seed, unsigned divisor) noexcept
        : read_(read), rng_(seed ? seed : 1u), divisor_(divisor ? divisor : 1u) {}
    void reset_frame() noexcept {
        if (inside) { for (auto& m:by_stage) m.reentered=true; return; }
        by_stage={};
    }
    Collector(const Collector&)=delete;
    Collector& operator=(const Collector&)=delete;
    static inline thread_local Collector* current = nullptr;
    std::array<Measure,3> by_stage{};
    bool inside{};

    class Bind {
    public:
        explicit Bind(Collector& c) noexcept : before_(current), c_(c) {
            if (before_) {
                for (auto& m:before_->by_stage) m.reentered=true;
                for (auto& m:c_.by_stage) m.reentered=true;
            }
            current=&c_;
        }
        ~Bind() { current=before_; }
        Bind(const Bind&)=delete;
        Bind& operator=(const Bind&)=delete;
    private:
        Collector* before_;
        Collector& c_;
    };

    class Scope {
    public:
        explicit Scope(Stage stage) noexcept : c_(current) {
            if (!c_) return;
            m_=&c_->by_stage[static_cast<unsigned>(stage)];
            c_->inc(m_->calls,*m_);
            if (c_->inside) {for (auto& m:c_->by_stage) m.reentered=true;return;}
            c_->inside=true;
            own_=true;
            // In counting-only OFF mode, the same scopes run without clock observations.
            if (!c_->read_ || c_->next()%c_->divisor_!=0) return;
            c_->inc(m_->sampled,*m_);
            if (!c_->read_ || !c_->read_(start_)) {c_->inc(m_->read_errors,*m_);return;}
            sampled_=true;
        }

        ~Scope() { finish(); }
        void finish() noexcept {
            if (!own_) return;
            own_=false;
            c_->inside=false;
            if (!sampled_) return;
            std::uint64_t end{};
            if (!c_->read_(end)) {c_->inc(m_->read_errors,*m_);return;}
            if (end<start_) {m_->clock_reversal=true;return;}
            const auto d=end-start_;
            c_->inc(m_->completed_samples,*m_);
            if (!d) return;
            c_->inc(m_->nonzero,*m_);
            if (m_->tick_sum>std::numeric_limits<std::uint64_t>::max()-d) m_->overflow=true;
            else m_->tick_sum+=d;
            if (d>m_->largest) m_->largest=d;
            if (!m_->minimum_nonzero || d<m_->minimum_nonzero) m_->minimum_nonzero=d;
        }
        Scope(const Scope&)=delete;
        Scope& operator=(const Scope&)=delete;
    private:
        Collector* c_{};
        Measure* m_{};
        std::uint64_t start_{};
        bool own_{},sampled_{};
    };

private:
    void inc(std::uint64_t& n, Measure& m) noexcept {
        if (n==std::numeric_limits<std::uint64_t>::max()) m.overflow=true;
        else ++n;
    }
    std::uint32_t next() noexcept {
        rng_^=rng_<<13; rng_^=rng_>>17; rng_^=rng_<<5;
        return rng_;
    }
    const ReadTicks read_;
    std::uint32_t rng_;
    const unsigned divisor_;
};

} // namespace dtd_diag::hour_stage
