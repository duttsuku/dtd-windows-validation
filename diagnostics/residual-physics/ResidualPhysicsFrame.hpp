#pragma once
#include "BoneMorphIntegration.hpp"
#include "BulletFrameCounters.hpp"
#include <cstdint>
#include <optional>

namespace dtd_diag {
struct ResidualIdentity {
    std::uint64_t nonce_hi{}, nonce_lo{}, frame_sequence{};
    std::uint32_t pid{}, owner_tid{};
    bool valid() const noexcept { return (nonce_hi || nonce_lo) && frame_sequence && pid && owner_tid; }
};

struct ResidualCapture {
    ResidualIdentity id{};
    // Already typed as the owned PhysicsWorld complete object, regardless of
    // the base pointer type used by existing app calls.
    const void* world{};
    std::optional<BoneMorphFixture> owned_morph;
    ReadOwnedMorph read_morph{};
};

struct ResidualPhysicsResult {
    ResidualIdentity id{};
    bool completed{}, bullet_available{}, morph_available{};
    std::uint16_t api_calls{}, substeps{};
    BoneMorphFrameProbe::Result morph{};
};

// Adapt the existing FrameDriver entry collector: return its exact identity,
// don't make a competing clock/sequence. Check live app/UI PID/TID and verify
// that the counter callbacks run on that bound thread. This must not allocate.
struct ResidualPhysicsSource {
    bool (*start)(const void* app, ResidualCapture& capture) noexcept;
    bool (*still_current)(const void* app, const ResidualCapture& capture) noexcept;
    void (*emit)(const ResidualPhysicsResult& result) noexcept;
    static inline thread_local const ResidualPhysicsSource* installed = nullptr;
};

class ResidualPhysicsFrame {
public:
    explicit ResidualPhysicsFrame(const void* app) noexcept
        : app_(app), source_(ResidualPhysicsSource::installed) {
        if (!source_ || !source_->start || !source_->still_current || !source_->emit ||
            !source_->start(app_, capture_) || !capture_.id.valid()) {
            source_ = nullptr;
            return;
        }
        if (capture_.world) bullet_scope_.emplace(bullet_, capture_.world);
        if (capture_.owned_morph && capture_.read_morph) {
            morph_.emplace(*capture_.owned_morph);
            morph_->begin(capture_.read_morph(capture_.owned_morph->model));
            morph_scope_.emplace(*morph_, capture_.read_morph);
        }
    }

    ~ResidualPhysicsFrame() {
        if (source_) finish(false); // early exit is a sequenced non-result, not zeros
    }

    void complete() noexcept { finish(true); }
    ResidualPhysicsFrame(const ResidualPhysicsFrame&) = delete;
    ResidualPhysicsFrame& operator=(const ResidualPhysicsFrame&) = delete;

private:
    void finish(bool complete) noexcept {
        if (!source_) return;
        morph_scope_.reset();
        bullet_scope_.reset();
        ResidualPhysicsResult r;
        r.id = capture_.id;
        r.completed = complete && source_->still_current(app_, capture_);
        if (r.completed) {
            r.bullet_available = capture_.world && !bullet_.invalid;
            if (r.bullet_available) {
                r.api_calls=bullet_.api_calls;
                r.substeps=bullet_.actual_substeps;
            }
            if (morph_) {
                r.morph = morph_->end(capture_.read_morph(capture_.owned_morph->model));
                r.morph_available = r.morph.valid;
                if (!r.morph_available) r.morph = {};
            }
        }
        source_->emit(r);
        source_ = nullptr;
    }

    const void* app_;
    const ResidualPhysicsSource* source_;
    ResidualCapture capture_{};
    BulletFrameCounters bullet_{};
    std::optional<BulletFrameCounters::FrameScope> bullet_scope_;
    std::optional<BoneMorphFrameProbe> morph_;
    std::optional<BoneMorphActiveBinding> morph_scope_;
};
}  // namespace dtd_diag
