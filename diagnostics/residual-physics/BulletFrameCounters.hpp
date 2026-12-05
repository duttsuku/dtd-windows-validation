#pragma once

#include <cstdint>
#include <limits>

namespace dtd_diag {

// Bind only on the owned UI thread, across FrameDriver (including catch-up).
// Use qualified base calls in the world overrides; do not touch Bullet's flags.
struct BulletFrameCounters {
    std::uint16_t api_calls{};
    std::uint16_t actual_substeps{};
    bool invalid{};

    static inline thread_local BulletFrameCounters* active = nullptr;
    const void* world{};
    bool inside_api{};

    static void bump(std::uint16_t& value, BulletFrameCounters& frame) noexcept {
        if (value == std::numeric_limits<std::uint16_t>::max())
            frame.invalid = true;
        else
            ++value;
    }

    struct FrameScope {
        BulletFrameCounters& frame;
        BulletFrameCounters* prior;

        FrameScope(BulletFrameCounters& f, const void* owned_world) noexcept
            : frame(f), prior(active) {
            if (prior || !owned_world || frame.world) {
                frame.invalid = true;
                if (prior) prior->invalid = true;
            }
            frame.world = owned_world;
            active = &frame;
        }

        ~FrameScope() {
            if (frame.inside_api || active != &frame) frame.invalid = true;
            active = prior;
        }

        FrameScope(const FrameScope&) = delete;
        FrameScope& operator=(const FrameScope&) = delete;
    };

    struct ApiScope {
        BulletFrameCounters* frame{active};
        bool was_inside{};

        explicit ApiScope(const void* observed_world) noexcept {
            if (!frame) return;
            was_inside = frame->inside_api;
            if (was_inside || frame->world != observed_world) frame->invalid = true;
            frame->inside_api = true;
            bump(frame->api_calls, *frame);
        }

        ~ApiScope() {
            if (frame) frame->inside_api = was_inside;
        }

        ApiScope(const ApiScope&) = delete;
        ApiScope& operator=(const ApiScope&) = delete;
    };

    static void completed_substep(const void* observed_world) noexcept {
        if (!active) return;
        if (!active->inside_api || active->world != observed_world)
            active->invalid = true;
        bump(active->actual_substeps, *active);
    }
};

}  // namespace dtd_diag
