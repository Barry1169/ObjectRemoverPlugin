// SPDX-License-Identifier: MIT
#pragma once

#include "core/FloatImage.h"
#include "matte/Matte.h"

#include <cstddef>
#include <vector>

namespace aibgr {

/// Reusable, host-agnostic matte cleanup operations. Scratch buffers grow on demand and are kept
/// between frames so repeated processing at the same resolution does not allocate again.
class MatteRefinement {
public:
    /// Removes connected alpha islands smaller than `minimumArea` and, optionally, all but the
    /// largest foreground component. Components use 8-connectivity and a low alpha threshold so
    /// antialiased edges remain attached to the body of the matte.
    void filterComponents(Matte& matte, int minimumArea, bool keepLargest);

    /// Expands (positive) or contracts (negative) the matte using a separable square structuring
    /// element. Radius is expressed in pixels of the matte being processed.
    void expand(Matte& matte, float pixels);

    /// Softens the matte boundary with a separable box blur. Radius is in matte pixels.
    void feather(Matte& matte, float pixels);

    /// One edge-aware bilateral smoothing pass guided by the RGB image. The amount is 0..1.
    void smooth(const FloatImage& guide, Matte& matte, float amount);

    /// Release internal scratch storage. Use only for an explicit cache purge.
    void release() noexcept;

private:
    void extremaAxis(const Matte& source, Matte& destination, int radius, bool horizontal,
                     bool maximum);
    void blurAxis(const Matte& source, Matte& destination, int radius, bool horizontal);

    Matte scratchA_;
    Matte scratchB_;
    std::vector<int> labels_;
    std::vector<std::size_t> queue_;
    std::vector<std::size_t> componentSizes_;
    std::vector<int> deque_;
};

} // namespace aibgr
