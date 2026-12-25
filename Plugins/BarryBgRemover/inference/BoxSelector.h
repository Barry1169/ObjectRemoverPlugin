// SPDX-License-Identifier: MIT
#pragma once
#include "guidance/BrushStrokes.h"
#include <memory>
namespace aibgr {
constexpr size_t kMaxAiBoxes = 32;
constexpr size_t kMaxAiPointsPerPrompt = 64;
constexpr size_t kMaxAiPoints = 128;

/// One SAM/SAM2-compatible decoder prompt query.
/// `coords` holds flattened (x, y) pairs in encoder-space pixels (length = 2 * labels.size()).
/// `labels` uses the SAM prompt-encoding convention:
///   0 = exclude (background) point
///   1 = include (foreground) point
///   2 = box top-left corner
///   3 = box bottom-right corner
struct SamPromptQuery {
    bool keep = true;          ///< true = union into matte, false = subtract from matte
    bool hasBox = false;
    std::vector<float> coords; ///< flattened (x, y) coordinates in [0..w-1] x [0..h-1]
    std::vector<float> labels; ///< one label per coordinate pair
};

/// Groups ordered box and point prompts into SAM/SAM2-compatible decoder queries.
/// - Each valid box starts a new query (labels 2, 3).
/// - Point prompts placed after a box refine that box's query. Label semantics match
///   keep/remove relative to the box: for an add box, +point is 1 and -point is 0; for
///   a remove box, -point is 1 (part of removed region) and +point is 0 (protected from removal).
/// - Point prompts placed before any box are grouped into one standalone point query.
std::vector<SamPromptQuery> buildSamPromptQueries(
    const std::vector<BrushStroke>& strokes,
    const FrameContext& ctx,
    int imageWidth, int imageHeight,
    int encoderWidth, int encoderHeight);

/// Experimental prompt-based selection (EfficientSAM-Ti with SAM/SAM2-format box + point prompts).
/// One instance is used under the plugin's render mutex.
class BoxSelector final : public MatteRefiner {
public:
    BoxSelector(); ~BoxSelector();
    Result open(const std::string& runtime, const std::string& encoder, const std::string& decoder);
    void configure(std::vector<BrushStroke> strokes, FrameContext ctx, bool recoverDetail = false);
    Result refine(const FloatImage& image, Matte& matte, bool inverted) override;
    void clearCache() noexcept;
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
    std::vector<BrushStroke> strokes_;
    FrameContext ctx_;
    bool recoverDetail_ = false;
};
} // namespace aibgr
