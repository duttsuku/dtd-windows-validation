#pragma once
#include "BoneMorphFrameProbe.hpp"

namespace dtd_diag {

// Runner-owned callback, using the current trusted generation and live type-2
// fixture shape. Must be non-allocating, dereference only the owned model on
// its verified UI thread and not use unverified fixture names as authority.
using ReadOwnedMorph = BoneMorphObservation (*)(const void*) noexcept;

struct BoneMorphActiveBinding {
    BoneMorphFrameProbe& frame;
    ReadOwnedMorph read;
    static inline thread_local BoneMorphActiveBinding* active = nullptr;
    BoneMorphActiveBinding* previous;

    BoneMorphActiveBinding(BoneMorphFrameProbe& f, ReadOwnedMorph obs) noexcept
        : frame(f), read(obs), previous(active) {
        if (previous || !read) {
            frame.invalid = true;
            if (previous) previous->frame.invalid = true;
        }
        active = this;
    }

    ~BoneMorphActiveBinding() { active = previous; }
    BoneMorphActiveBinding(const BoneMorphActiveBinding&) = delete;
    BoneMorphActiveBinding& operator=(const BoneMorphActiveBinding&) = delete;
};

struct BoneMorphCallProbe {
    BoneMorphFrameProbe* frame{};
    std::uint32_t resets{}, direct{};
    bool done{};

    explicit BoneMorphCallProbe(const void* model) noexcept {
        const auto* binding = BoneMorphActiveBinding::active;
        if (!binding || !binding->read || binding->frame.fixture.model != model)
            return;
        frame = &binding->frame;
        frame->enter(binding->read(model));
    }

    ~BoneMorphCallProbe() {
        if (frame && !done) frame->finish(false, 0, 0);
    }

    void reset_completed() noexcept { if (frame) ++resets; }
    void direct_completed(std::uint32_t index) noexcept {
        if (frame && index == frame->fixture.index) ++direct;
    }

    void bone_stage_completed() noexcept {
        if (!frame || done) return;
        const auto limit = std::numeric_limits<std::uint16_t>::max();
        if (resets > limit || direct > limit) {
            frame->invalid = true;
            frame->finish(false, 0, 0);
        } else {
            frame->finish(true, static_cast<std::uint16_t>(resets), static_cast<std::uint16_t>(direct));
        }
        done = true;
    }

    BoneMorphCallProbe(const BoneMorphCallProbe&) = delete;
    BoneMorphCallProbe& operator=(const BoneMorphCallProbe&) = delete;
};

} // namespace dtd_diag
