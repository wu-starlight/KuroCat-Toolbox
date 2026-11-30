// Skin-swap transition shared by Windows and Linux; Sources/CatPhysics.swift + CatRenderer.swift mirror it for macOS.
// The new cat slides in from the left, the two cats bump heads, then the old cat slides off to the right (~2 s).
// Header-only, C++17.
#pragma once
#include "SkinSpec.hpp"
#include <algorithm>
#include <cmath>
#include <memory>
#include <utility>

namespace skinswap {

constexpr float IncomingDuration = 0.90f;
constexpr float BumpDuration = 0.50f;
constexpr float OutgoingDuration = 0.60f;
constexpr float TotalDuration = IncomingDuration + BumpDuration + OutgoingDuration;

// Douni and Beagle own their full scene, so they keep the instant switch.
inline bool supports(SkinRenderStyle s) { return s != SkinRenderStyle::Douni && s != SkinRenderStyle::Beagle; }

struct Pose {
    float newX = 0.0f, oldX = 0.0f;
    float newLiftY = 0.0f, oldLiftY = 0.0f;
    float newScale = 1.0f, oldScale = 1.0f;
    float oldAlpha = 1.0f;
};

inline Pose poseAt(float t) {
    constexpr float Pi = 3.14159265358979f;
    auto clamp01 = [](float v) { return std::clamp(v, 0.0f, 1.0f); };
    auto easeOut = [&](float v) { float u = clamp01(v); return 1.0f - (1.0f - u) * (1.0f - u) * (1.0f - u); };
    auto easeIn = [&](float v) { float u = clamp01(v); return u * u * u; };
    auto smooth = [&](float v) { float u = clamp01(v); return u * u * (3.0f - 2.0f * u); };

    // The new cat enters from off-canvas left and stops beside the old one; heads touch during the bump.
    constexpr float startX = -250.0f, meetNew = -66.0f, meetOld = 4.0f;
    Pose p;
    if (t < IncomingDuration) {
        float u = t / IncomingDuration;
        p.newX = startX + (meetNew - startX) * smooth(u);
        p.oldX = meetOld * smooth(u);
        p.newLiftY = -6.0f * std::sin(Pi * u); // trotting bob
    } else if (t < IncomingDuration + BumpDuration) {
        float u = (t - IncomingDuration) / BumpDuration;
        // 0..0.3 hit, then recoil
        float hit = u < 0.30f ? easeOut(u / 0.30f) : 1.0f - smooth((u - 0.30f) / 0.70f);
        p.newX = meetNew + 10.0f * hit;
        p.oldX = meetOld + 8.0f * hit;
        p.newLiftY = 2.0f * hit;
        p.oldLiftY = 2.0f * hit;
        p.newScale = 1.0f - 0.03f * hit;
        p.oldScale = 1.0f - 0.03f * hit;
    } else {
        float u = (t - IncomingDuration - BumpDuration) / OutgoingDuration;
        p.newX = meetNew + (0.0f - meetNew) * easeOut(u);
        p.oldX = meetOld + 330.0f * easeIn(u);
        p.oldAlpha = 1.0f - smooth((u - 0.50f) / 0.50f);
        p.newLiftY = -3.0f * std::sin(Pi * u);
    }
    return p;
}

// Watches the active skin and starts a transition whenever its id changes.
// Keeps a copy of the last skin (taken only on change) so the outgoing cat can still be drawn.
class Tracker {
public:
    bool active() const { return fromSkin_ != nullptr; }
    float elapsed() const { return elapsed_; }
    const SkinSpec* fromSkin() const { return fromSkin_.get(); }

    void update(const SkinSpec& skin, float dt, bool enabled) {
        if (fromSkin_) {
            elapsed_ += dt;
            if (elapsed_ >= TotalDuration) fromSkin_.reset();
        }
        if (lastSkin_ && lastSkin_->id == skin.id) return;
        std::shared_ptr<const SkinSpec> previous = std::move(lastSkin_);
        lastSkin_ = std::make_shared<const SkinSpec>(skin);
        if (enabled && previous && supports(previous->renderStyle) && supports(skin.renderStyle)) {
            fromSkin_ = std::move(previous);
            elapsed_ = 0.0f;
        }
    }

private:
    std::shared_ptr<const SkinSpec> lastSkin_;
    std::shared_ptr<const SkinSpec> fromSkin_;
    float elapsed_ = 0.0f;
};

} // namespace skinswap
