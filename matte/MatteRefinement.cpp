// SPDX-License-Identifier: MIT
#include "matte/MatteRefinement.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>

namespace aibgr {
namespace {

constexpr float kComponentAlphaThreshold = 0.01f;

float finiteAlpha(float value) noexcept {
    return std::isfinite(value) ? std::clamp(value, 0.0f, 1.0f) : 0.0f;
}

float guideChannel(float value) noexcept {
    return std::isfinite(value) ? std::clamp(value, 0.0f, 1.0f) : 0.0f;
}

} // namespace

void MatteRefinement::filterComponents(Matte& matte, int minimumArea, bool keepLargest) {
    if (matte.empty() || (minimumArea <= 1 && !keepLargest)) {
        return;
    }

    const int width = matte.width();
    const int height = matte.height();
    const std::size_t count = matte.floatCount();
    labels_.assign(count, 0);
    queue_.clear();
    componentSizes_.clear();
    if (queue_.capacity() < count) {
        queue_.reserve(count);
    }

    int largestLabel = 0;
    std::size_t largestSize = 0;
    int nextLabel = 0;
    for (std::size_t seed = 0; seed < count; ++seed) {
        if (labels_[seed] != 0 || finiteAlpha(matte.data()[seed]) <= kComponentAlphaThreshold) {
            continue;
        }

        ++nextLabel;
        labels_[seed] = nextLabel;
        queue_.clear();
        queue_.push_back(seed);
        std::size_t head = 0;
        std::size_t area = 0;

        while (head < queue_.size()) {
            const std::size_t index = queue_[head++];
            ++area;
            const int x = static_cast<int>(index % static_cast<std::size_t>(width));
            const int y = static_cast<int>(index / static_cast<std::size_t>(width));
            const int y0 = std::max(0, y - 1);
            const int y1 = std::min(height - 1, y + 1);
            const int x0 = std::max(0, x - 1);
            const int x1 = std::min(width - 1, x + 1);
            for (int ny = y0; ny <= y1; ++ny) {
                for (int nx = x0; nx <= x1; ++nx) {
                    const std::size_t neighbour = static_cast<std::size_t>(ny) * width + nx;
                    if (labels_[neighbour] == 0 &&
                        finiteAlpha(matte.data()[neighbour]) > kComponentAlphaThreshold) {
                        labels_[neighbour] = nextLabel;
                        queue_.push_back(neighbour);
                    }
                }
            }
        }

        componentSizes_.push_back(area);
        if (area > largestSize) {
            largestSize = area;
            largestLabel = nextLabel;
        }
    }

    if (nextLabel == 0) {
        return;
    }

    for (std::size_t i = 0; i < count; ++i) {
        const int label = labels_[i];
        if (label == 0) {
            continue;
        }
        const std::size_t area = componentSizes_[static_cast<std::size_t>(label - 1)];
        if ((keepLargest && label != largestLabel) ||
            (minimumArea > 1 && area < static_cast<std::size_t>(minimumArea))) {
            matte.data()[i] = 0.0f;
        }
    }
}

void MatteRefinement::extremaAxis(const Matte& source, Matte& destination, int radius,
                                  bool horizontal, bool maximum) {
    const int width = source.width();
    const int height = source.height();
    destination.resize(width, height);
    const int length = horizontal ? width : height;
    const int lines = horizontal ? height : width;
    if (length <= 0 || lines <= 0) {
        return;
    }
    if (deque_.size() < static_cast<std::size_t>(length)) {
        deque_.resize(static_cast<std::size_t>(length));
    }

    for (int line = 0; line < lines; ++line) {
        int head = 0;
        int tail = 0;
        int right = -1;
        for (int position = 0; position < length; ++position) {
            const int targetRight = std::min(length - 1, position + radius);
            while (right < targetRight) {
                ++right;
                const float incoming =
                    finiteAlpha(horizontal ? source.at(right, line) : source.at(line, right));
                while (tail > head) {
                    const int last = deque_[static_cast<std::size_t>(tail - 1)];
                    const float lastValue =
                        finiteAlpha(horizontal ? source.at(last, line) : source.at(line, last));
                    if (maximum ? lastValue > incoming : lastValue < incoming) {
                        break;
                    }
                    --tail;
                }
                deque_[static_cast<std::size_t>(tail++)] = right;
            }

            const int left = std::max(0, position - radius);
            while (head < tail && deque_[static_cast<std::size_t>(head)] < left) {
                ++head;
            }
            const int chosen = deque_[static_cast<std::size_t>(head)];
            const float value =
                finiteAlpha(horizontal ? source.at(chosen, line) : source.at(line, chosen));
            if (horizontal) {
                destination.at(position, line) = value;
            } else {
                destination.at(line, position) = value;
            }
        }
    }
}

void MatteRefinement::expand(Matte& matte, float pixels) {
    if (matte.empty() || !std::isfinite(pixels) || std::fabs(pixels) < 0.5f) {
        return;
    }
    const int radius = std::clamp(static_cast<int>(std::lround(std::fabs(pixels))), 1, 1000);
    const bool maximum = pixels > 0.0f;
    extremaAxis(matte, scratchA_, radius, true, maximum);
    extremaAxis(scratchA_, matte, radius, false, maximum);
}

void MatteRefinement::blurAxis(const Matte& source, Matte& destination, int radius,
                               bool horizontal) {
    const int width = source.width();
    const int height = source.height();
    destination.resize(width, height);
    const int length = horizontal ? width : height;
    const int lines = horizontal ? height : width;
    if (length <= 0 || lines <= 0) {
        return;
    }

    for (int line = 0; line < lines; ++line) {
        const int initialRight = std::min(length - 1, radius);
        double sum = 0.0;
        for (int i = 0; i <= initialRight; ++i) {
            sum += finiteAlpha(horizontal ? source.at(i, line) : source.at(line, i));
        }
        for (int position = 0; position < length; ++position) {
            const int left = std::max(0, position - radius);
            const int right = std::min(length - 1, position + radius);
            const double divisor = static_cast<double>(right - left + 1);
            const float value = static_cast<float>(sum / divisor);
            if (horizontal) {
                destination.at(position, line) = value;
            } else {
                destination.at(line, position) = value;
            }

            const int remove = position - radius;
            if (remove >= 0) {
                sum -= finiteAlpha(horizontal ? source.at(remove, line) : source.at(line, remove));
            }
            const int add = position + radius + 1;
            if (add < length) {
                sum += finiteAlpha(horizontal ? source.at(add, line) : source.at(line, add));
            }
        }
    }
}

void MatteRefinement::feather(Matte& matte, float pixels) {
    if (matte.empty() || !std::isfinite(pixels) || pixels < 0.5f) {
        return;
    }
    const int radius = std::clamp(static_cast<int>(std::lround(pixels)), 1, 1000);
    blurAxis(matte, scratchA_, radius, true);
    blurAxis(scratchA_, scratchB_, radius, false);
    std::memcpy(matte.data(), scratchB_.data(), matte.floatCount() * sizeof(float));
}

void MatteRefinement::smooth(const FloatImage& guide, Matte& matte, float amount) {
    if (matte.empty() || guide.empty() || guide.width() != matte.width() ||
        guide.height() != matte.height() || !std::isfinite(amount) || amount <= 0.0f) {
        return;
    }
    amount = std::clamp(amount, 0.0f, 1.0f);
    scratchA_.resize(matte.width(), matte.height());

    for (int y = 0; y < matte.height(); ++y) {
        for (int x = 0; x < matte.width(); ++x) {
            const float centre = finiteAlpha(matte.at(x, y));
            bool boundary = false;
            if (x > 0) {
                boundary = std::fabs(finiteAlpha(matte.at(x - 1, y)) - centre) > 1.0e-5f;
            }
            if (!boundary && x + 1 < matte.width()) {
                boundary = std::fabs(finiteAlpha(matte.at(x + 1, y)) - centre) > 1.0e-5f;
            }
            if (!boundary && y > 0) {
                boundary = std::fabs(finiteAlpha(matte.at(x, y - 1)) - centre) > 1.0e-5f;
            }
            if (!boundary && y + 1 < matte.height()) {
                boundary = std::fabs(finiteAlpha(matte.at(x, y + 1)) - centre) > 1.0e-5f;
            }
            // Diagonal-only transitions can occur at thin or slanted edges. Check these only when
            // the centre and cardinal cross are flat, then use the full 3x3 kernel as usual.
            if (!boundary && x > 0 && y > 0) {
                boundary = std::fabs(finiteAlpha(matte.at(x - 1, y - 1)) - centre) > 1.0e-5f;
            }
            if (!boundary && x + 1 < matte.width() && y > 0) {
                boundary = std::fabs(finiteAlpha(matte.at(x + 1, y - 1)) - centre) > 1.0e-5f;
            }
            if (!boundary && x > 0 && y + 1 < matte.height()) {
                boundary = std::fabs(finiteAlpha(matte.at(x - 1, y + 1)) - centre) > 1.0e-5f;
            }
            if (!boundary && x + 1 < matte.width() && y + 1 < matte.height()) {
                boundary = std::fabs(finiteAlpha(matte.at(x + 1, y + 1)) - centre) > 1.0e-5f;
            }
            if (!boundary) {
                scratchA_.at(x, y) = centre;
                continue;
            }

            // Flat interiors skip RGB work; pixels with an alpha edge use the full 3x3 bilateral
            // kernel, reducing common-case cost while retaining diagonal boundary detail.
            const float* centreGuide = guide.pixel(x, y);
            float weighted = 0.0f;
            float weightSum = 0.0f;
            for (int dy = -1; dy <= 1; ++dy) {
                const int yy = y + dy;
                if (yy < 0 || yy >= matte.height()) {
                    continue;
                }
                for (int dx = -1; dx <= 1; ++dx) {
                    const int xx = x + dx;
                    if (xx < 0 || xx >= matte.width()) {
                        continue;
                    }
                    const float alpha = finiteAlpha(matte.at(xx, yy));
                    const float* neighbourGuide = guide.pixel(xx, yy);
                    float difference = 0.0f;
                    for (int channel = 0; channel < 3; ++channel) {
                        const float delta = guideChannel(centreGuide[channel]) -
                                            guideChannel(neighbourGuide[channel]);
                        difference += delta * delta;
                    }
                    difference /= 3.0f;
                    const float spatial = (dx == 0 && dy == 0)   ? 4.0f
                                          : (dx != 0 && dy != 0) ? 0.75f
                                                                 : 1.0f;
                    const float weight =
                        spatial / (1.0f + 40.0f * difference + 400.0f * difference * difference);
                    weighted += weight * alpha;
                    weightSum += weight;
                }
            }

            // The amount controls the strength at boundary pixels; flat interiors remain untouched.
            const float local = weightSum > 0.0f ? weighted / weightSum : centre;
            scratchA_.at(x, y) = std::clamp(centre + amount * (local - centre), 0.0f, 1.0f);
        }
    }
    std::memcpy(matte.data(), scratchA_.data(), matte.floatCount() * sizeof(float));
}

void MatteRefinement::release() noexcept {
    scratchA_.release();
    scratchB_.release();
    std::vector<int>().swap(labels_);
    std::vector<std::size_t>().swap(queue_);
    std::vector<std::size_t>().swap(componentSizes_);
    std::vector<int>().swap(deque_);
}

} // namespace aibgr
