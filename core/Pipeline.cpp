// SPDX-License-Identifier: MIT
#include "core/Pipeline.h"

#include "composite/Compositor.h"
#include "matte/Resize.h"
#include "util/Hash.h"
#include "util/Log.h"
#include "util/ScopeTimer.h"

#include <algorithm>
#include <cstring>

namespace aibgr {

namespace {

/// Models with a patchified or windowed backbone need their input aligned to a grid. BiRefNet's
/// Swin backbone is the case we care about; 32 is a safe multiple for it and for the smaller
/// matting nets. A future MatteSource may declare its own value.
constexpr int kMatteAlignment = 32;

void copyImage(const FloatImage& src, FloatImage& dst) {
    dst.resize(src.width(), src.height());
    const std::size_t n = src.floatCount();
    if (n > 0) {
        std::memcpy(dst.data(), src.data(), n * sizeof(float));
    }
}

void invertMatte(Matte& m) noexcept {
    const std::size_t n = m.floatCount();
    float* p = m.data();
    for (std::size_t i = 0; i < n; ++i) {
        p[i] = 1.0f - p[i];
    }
}

void shiftMatte(Matte& m, float delta) noexcept {
    const std::size_t n = m.floatCount();
    float* p = m.data();
    for (std::size_t i = 0; i < n; ++i) {
        p[i] = std::min(1.0f, std::max(0.0f, p[i] + delta));
    }
}

} // namespace

Result FallbackKeyMatteSource::acquire(const FloatImage& image, Matte& out) {
    if (image.empty()) {
        return Result::fail(Status::InvalidArgument, "fallback key: empty image");
    }
    out.resize(image.width(), image.height());
    computeFallbackKeyMatte(image, out, settings_);
    return Result::success();
}

Pipeline::Pipeline() : fallback_(std::make_unique<FallbackKeyMatteSource>()) {}

Pipeline::~Pipeline() = default;

bool Pipeline::aborted() const noexcept {
    return abortChecker_ != nullptr && abortChecker_->aborted();
}

int Pipeline::resolveMatteLongEdge(const PipelineSettings& settings, int frameWidth,
                                   int frameHeight) noexcept {
    int cap = settings.matteResolution();
    switch (settings.processingResolution) {
    case ProcessingResolutionMode::FollowHost:
        break; // cap is the quality preset
    case ProcessingResolutionMode::ForceHalf:
        cap = std::max(64, cap / 2);
        break;
    case ProcessingResolutionMode::ForceQuarter:
        cap = std::max(64, cap / 4);
        break;
    case ProcessingResolutionMode::ForceFull:
        cap = std::max(frameWidth, frameHeight);
        break;
    }
    return effectiveMatteResolution(std::max(frameWidth, frameHeight), cap);
}

void Pipeline::computeMatteSize(const PipelineSettings& settings, int srcW, int srcH, int& outW,
                                int& outH) noexcept {
    const int longEdge = resolveMatteLongEdge(settings, srcW, srcH);
    fitAndAlign(srcW, srcH, longEdge, kMatteAlignment, outW, outH);
}

Result Pipeline::process(const FrameContext& ctx, const PipelineSettings& settings,
                         const FloatImage& srcStraight, FloatImage& dst, PipelineStats& stats) {
    ScopeTimer total;
    stats = PipelineStats{};

    if (srcStraight.empty()) {
        return Result::fail(Status::InvalidArgument, "pipeline: empty source image");
    }

    const int w = srcStraight.width();
    const int h = srcStraight.height();
    dst.resize(w, h);

    // Sanitize before identity checks too: a malformed negative-infinity transparency value must
    // fall back to the documented default, not be mistaken for the zero-transparency fast path.
    PipelineSettings effective = settings;
    effective.sanitise();

    // --- Fast paths -------------------------------------------------------
    // A thumbnail render must never touch a model: hosts generate thumbnails constantly while
    // scrubbing the effect list, and loading a 500 MB network for one is pure waste.
    if (ctx.thumbnailRender || isPassThrough(effective) || (selectionOnly_ && !selectionRefiner_)) {
        copyImage(srcStraight, dst);
        stats.totalMs = total.elapsedMs();
        stats.message = ctx.thumbnailRender ? "thumbnail: pass-through" : "pass-through";
        return Result::success();
    }

    // --- 1. Colour encoding for inference only ----------------------------
    // The composited output is derived from srcStraight, never from this buffer, so no choice here
    // can shift the rendered colours.
    if (ctx.draftQuality && effective.quality > QualityPreset::Draft256) {
        effective.quality = QualityPreset::Draft256;
    }

    ColorSpaceAssumption cs = effective.inputColorSpace;
    if (cs == ColorSpaceAssumption::Auto) {
        cs = autoDetect(srcStraight);
    }
    stats.appliedColorSpace = cs;

    const FloatImage* encoded = &srcStraight;
    if (cs != ColorSpaceAssumption::DisplayReferred) {
        copyImage(srcStraight, encodedFull_);
        toInferenceEncoding(encodedFull_, cs);
        encoded = &encodedFull_;
        stats.colourTransformed = true;
    }

    // --- 2. Matte resolution ----------------------------------------------
    int mw = 0;
    int mh = 0;
    computeMatteSize(effective, w, h, mw, mh);
    stats.matteWidth = mw;
    stats.matteHeight = mh;

    // --- 3. Downscale ------------------------------------------------------
    const FloatImage* inferenceImage = encoded;
    if (mw != w || mh != h) {
        inferenceImg_.resize(mw, mh);
        resizeArea(*encoded, inferenceImg_);
        inferenceImage = &inferenceImg_;
    }

    if (aborted()) {
        return Result::fail(Status::Cancelled, "aborted before segmentation");
    }

    // --- 4. Raw matte ------------------------------------------------------
    MatteSource* source = (matteSource_ != nullptr) ? matteSource_ : fallback_.get();
    fallback_->setSettings({effective.fallbackKeyTolerance, effective.fallbackKeySoftness, 4});
    rawMatte_.resize(mw, mh);
    stats.usedFallbackKey = !selectionOnly_ && (matteSource_ == nullptr);

    bool cacheAllowed = false;
    uint64_t inputHash = 0;
    uint64_t settingsHash = 0;
    if (!selectionOnly_ && effective.enableMatteCache && effective.cacheSizeMB > 0) {
        const uint64_t matteBytes = static_cast<uint64_t>(mw) * static_cast<uint64_t>(mh) *
                                    static_cast<uint64_t>(sizeof(float));
        const uint64_t cacheBudget = static_cast<uint64_t>(effective.cacheSizeMB) * 1024u * 1024u;
        cacheAllowed = matteBytes > 0 && matteBytes <= cacheBudget;
        if (cacheAllowed) {
            inputHash =
                HashBuilder()
                    .i32(mw)
                    .i32(mh)
                    .bytes(inferenceImage->data(), inferenceImage->floatCount() * sizeof(float))
                    .value();
            settingsHash = effective.rawMatteHash();
        }
    }
    if (!cacheAllowed) {
        matteCacheValid_ = false;
    }

    const bool cacheHit = cacheAllowed && matteCacheValid_ && cachedInputHash_ == inputHash &&
                          cachedSettingsHash_ == settingsHash && cachedSource_ == source &&
                          cachedMatteWidth_ == mw && cachedMatteHeight_ == mh &&
                          rawMatteCache_.width() == mw && rawMatteCache_.height() == mh;

    if (selectionOnly_) {
        rawMatte_.fill(0.0f);
    } else if (cacheHit) {
        std::memcpy(rawMatte_.data(), rawMatteCache_.data(),
                    rawMatte_.floatCount() * sizeof(float));
        stats.matteCacheHit = true;
    } else {
        ScopeTimer t;
        const Result st = source->acquire(*inferenceImage, rawMatte_);
        stats.matteSourceMs = t.elapsedMs();
        stats.matteSourceRan = true;
        if (!st.ok()) {
            stats.message = st.toString();
            AIBGR_LOGE("matte source '%s' failed: %s", source->name(), st.message.c_str());
            // Degrade rather than fail: hand the host the original frame.
            copyImage(srcStraight, dst);
            stats.totalMs = total.elapsedMs();
            return Result::success();
        }
        if (cacheAllowed) {
            rawMatteCache_.resize(mw, mh);
            std::memcpy(rawMatteCache_.data(), rawMatte_.data(),
                        rawMatte_.floatCount() * sizeof(float));
            cachedInputHash_ = inputHash;
            cachedSettingsHash_ = settingsHash;
            cachedMatteWidth_ = mw;
            cachedMatteHeight_ = mh;
            cachedSource_ = source;
            matteCacheValid_ = true;
        }
    }

    ScopeTimer refinementTimer;

    // --- 5. Components, despeckle and processing mode ---------------------
    if (!selectionOnly_) {
        const bool largestOnly = effective.processingMode == ProcessingMode::LargestSubjectOnly;
        refinement_.filterComponents(rawMatte_, effective.despecklePx, largestOnly);
        if (effective.processingMode == ProcessingMode::InvertRemoveSubject) {
            // Clean the detected subject before inverting it; otherwise every disconnected
            // background region would be treated as a separate subject.
            invertMatte(rawMatte_);
        }
    }

    // --- 6. Global matte bias ---------------------------------------------
    if (!selectionOnly_ && effective.shiftMatte != 0.0f) {
        shiftMatte(rawMatte_, effective.shiftMatte);
    }
    rawMatte_.clamp01();
    stats.refineMs += refinementTimer.lapMs();

    if (aborted()) {
        return Result::fail(Status::Cancelled, "aborted after segmentation");
    }

    // --- 8. Upscale the matte back to frame resolution ---------------------
    Matte* finalMatte = &rawMatte_;
    if (mw != w || mh != h) {
        fullMatte_.resize(w, h);
        if (!selectionOnly_ && effective.detailRefinement > 0.0f) {
            // Joint edge-aware upsampling transfers boundary detail from the source image. Mix it
            // with bicubic output so zero is a plain upscale and 100 is the strongest edge
            // guidance.
            resizeEdgeAware(rawMatte_, *inferenceImage, *encoded, fullMatte_);
            const float amount = std::clamp(effective.detailRefinement / 100.0f, 0.0f, 1.0f);
            if (amount < 1.0f) {
                bicubicMatte_.resize(w, h);
                resizeBicubic(rawMatte_, bicubicMatte_);
                for (std::size_t i = 0; i < fullMatte_.floatCount(); ++i) {
                    fullMatte_.data()[i] =
                        bicubicMatte_.data()[i] * (1.0f - amount) + fullMatte_.data()[i] * amount;
                }
            }
        } else {
            resizeBicubic(rawMatte_, fullMatte_);
        }
        finalMatte = &fullMatte_;
        stats.matteUpscaled = true;
    }

    if (selectionRefiner_) {
        // Keep refiners in canonical foreground-alpha space. The compositor applies Matte Invert
        // once at output; forwarding it here would invert the mask twice for box selection.
        const Result selected = selectionRefiner_->refine(*encoded, *finalMatte, false);
        if (!selected.ok()) {
            AIBGR_LOGE("guided selection: %s", selected.toString().c_str());
            if (selectionOnly_) {
                copyImage(srcStraight, dst);
                stats.message = "selection failed: pass-through";
                stats.totalMs = total.elapsedMs();
                return Result::success();
            }
        }
    }

    // Box selection returns a full-resolution matte from its own model path. Apply the component
    // controls after it has produced a mask; the automatic path was cleaned at model resolution.
    refinementTimer.reset();
    if (selectionOnly_ && selectionRefiner_) {
        if (effective.processingMode == ProcessingMode::InvertRemoveSubject) {
            invertMatte(*finalMatte);
        }
        if (effective.shiftMatte != 0.0f) {
            shiftMatte(*finalMatte, effective.shiftMatte);
        }
        refinement_.filterComponents(*finalMatte, effective.despecklePx,
                                     effective.processingMode ==
                                         ProcessingMode::LargestSubjectOnly);
    }
    refinement_.expand(*finalMatte, effective.edgeExpansion);
    refinement_.feather(*finalMatte, effective.edgeFeather);
    refinement_.smooth(*encoded, *finalMatte, effective.edgeSmoothing / 100.0f);
    finalMatte->clamp01();
    stats.refineMs += refinementTimer.elapsedMs();

    // Apply manual corrections at full resolution, so thin painted strokes are not
    // reduced to the AI model's 320-pixel input. On mismatch leave the base matte intact.
    if (matteOverride_) {
        const Result corrected = matteOverride_->apply(*finalMatte, effective.matteInvert);
        if (!corrected.ok())
            AIBGR_LOGE("guidance mask: %s", corrected.toString().c_str());
    }

    if (brushOverride_) {
        const Result painted = brushOverride_->apply(*finalMatte, effective.matteInvert);
        if (!painted.ok())
            AIBGR_LOGE("brush correction: %s", painted.toString().c_str());
    }

    // --- 9. Composite ------------------------------------------------------
    {
        ScopeTimer t;
        composite(srcStraight, *finalMatte, effective, dst);
        stats.compositeMs = t.elapsedMs();
    }

    stats.totalMs = total.elapsedMs();
    return Result::success();
}

void Pipeline::releaseBuffers() noexcept {
    encodedFull_.release();
    inferenceImg_.release();
    rawMatte_.release();
    rawMatteCache_.release();
    fullMatte_.release();
    bicubicMatte_.release();
    refinement_.release();
    matteCacheValid_ = false;
    cachedInputHash_ = 0;
    cachedSettingsHash_ = 0;
    cachedMatteWidth_ = 0;
    cachedMatteHeight_ = 0;
    cachedSource_ = nullptr;
}

} // namespace aibgr
