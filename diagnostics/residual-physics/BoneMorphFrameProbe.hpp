#pragma once

#include <cstdint>
#include <cstring>
#include <limits>
#include <type_traits>

namespace dtd_diag {

// Immutable binding from trusted fixture activation (outside timing), not from
// the PMX's name. The owner validates PMX/VMD hashes and one direct type-2
// morph with one authored offset, no other active/group morphs.
// Epoch is allocated on load/rebind, not derived from a reusable pointer.
struct BoneMorphFixture {
    const void* model{};
    std::uint64_t epoch{};
    std::uint32_t index{};
};

struct BoneMorphObservation {
    const void* model{};
    std::uint64_t epoch{};
    std::uint32_t index{};
    bool exact_shape{};
    float value{};
};

struct BoneMorphFrameProbe {
    struct Sample {
        std::uint64_t epoch{};
        std::uint32_t bits{};
    };

    struct Result {
        bool valid{};
        bool input_changed{};
        Sample before{}, after{};
        std::uint16_t calls{}, completed_recalculations{};
        std::uint16_t reset_records{}, direct_accumulations{};
    };

    BoneMorphFixture fixture;
    Result data{};
    bool invalid{};
    bool open{};
    bool ended{};
    bool in_call{};

    explicit BoneMorphFrameProbe(BoneMorphFixture f) noexcept : fixture(f) {
        if (!f.model || !f.epoch) invalid = true;
    }

    [[nodiscard]] Sample observe(BoneMorphObservation s) noexcept {
        static_assert(sizeof(float) == sizeof(std::uint32_t) &&
                      std::numeric_limits<float>::is_iec559);
        std::uint32_t bits{};
        std::memcpy(&bits, &s.value, sizeof bits);
        if (!s.exact_shape || s.model != fixture.model || s.epoch != fixture.epoch ||
            s.index != fixture.index || (bits & 0x7f800000u) == 0x7f800000u) {
            invalid = true;
        }
        return {s.epoch, bits};
    }

    void begin(BoneMorphObservation s) noexcept {
        if (open || ended) invalid = true;
        data.before = observe(s);
        open = true;
    }

    void bump(std::uint16_t& n) noexcept {
        if (n == std::numeric_limits<std::uint16_t>::max()) invalid = true;
        else ++n;
    }

    // Invoke before the real physicsMode guard for the selected singleton.
    void enter(BoneMorphObservation s) noexcept {
        if (!open || ended || in_call) invalid = true;
        in_call = true;
        bump(data.calls);
        const auto at_entry = observe(s);
        if (at_entry.bits != data.before.bits || at_entry.epoch != data.before.epoch)
            data.input_changed = true;
    }

    // After the existing guarded offset stage, supply iterations actually
    // completed there. No work stage reached => finish(false,0,0).
    void finish(bool completed, std::uint16_t resets, std::uint16_t direct) noexcept {
        if (!open || ended || !in_call || (!completed && (resets || direct)) || direct > 1)
            invalid = true;
        in_call = false;
        if (!completed) return;
        bump(data.completed_recalculations);
        add(data.reset_records, resets);
        add(data.direct_accumulations, direct);
    }

    void add(std::uint16_t& n, std::uint16_t delta) noexcept {
        if (delta > std::numeric_limits<std::uint16_t>::max() - n)
            invalid = true;
        else
            n = static_cast<std::uint16_t>(n + delta);
    }

    [[nodiscard]] Result end(BoneMorphObservation s) noexcept {
        if (!open || ended || in_call) invalid = true;
        data.after = observe(s);
        if (data.after.bits != data.before.bits || data.after.epoch != data.before.epoch)
            data.input_changed = true;
        ended = true;
        open = false;
        data.valid = !invalid;
        return data;
    }
};

static_assert(std::is_trivially_copyable_v<BoneMorphFrameProbe::Result>);

}  // namespace dtd_diag
