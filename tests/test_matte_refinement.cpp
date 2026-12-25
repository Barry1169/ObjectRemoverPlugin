// SPDX-License-Identifier: MIT
#include "TestCase.h"

#include "core/FloatImage.h"
#include "matte/Matte.h"
#include "matte/MatteRefinement.h"

using namespace aibgr;

TEST(matteRefinement, removesSmallComponentsAndKeepsSoftEdges) {
    Matte matte(12, 10);
    matte.clear();
    for (int y = 2; y < 8; ++y) {
        for (int x = 3; x < 9; ++x) {
            matte.at(x, y) = 1.0f;
        }
    }
    matte.at(4, 2) = 0.35f; // a soft edge remains attached to the main component
    matte.at(0, 0) = 1.0f;  // isolated speck

    MatteRefinement refinement;
    refinement.filterComponents(matte, 2, false);

    CHECK_NEAR(matte.at(0, 0), 0.0f, 0.0);
    CHECK_NEAR(matte.at(4, 2), 0.35f, 0.0);
    CHECK_NEAR(matte.at(5, 5), 1.0f, 0.0);
}

TEST(matteRefinement, largestSubjectKeepsOneEightConnectedRegion) {
    Matte matte(10, 8);
    matte.clear();
    for (int y = 1; y < 6; ++y) {
        for (int x = 1; x < 6; ++x) {
            matte.at(x, y) = 1.0f;
        }
    }
    matte.at(8, 1) = 1.0f;
    matte.at(7, 2) = 1.0f; // diagonal contact is connected by the 8-neighbour rule

    MatteRefinement refinement;
    refinement.filterComponents(matte, 0, true);

    CHECK_NEAR(matte.at(2, 2), 1.0f, 0.0);
    CHECK_NEAR(matte.at(8, 1), 0.0f, 0.0);
    CHECK_NEAR(matte.at(7, 2), 0.0f, 0.0);
}

TEST(matteRefinement, expansionAndContractionUseBoundedSquareRadius) {
    Matte matte(7, 7);
    matte.clear();
    matte.at(3, 3) = 1.0f;
    MatteRefinement refinement;

    refinement.expand(matte, 1.0f);
    int expanded = 0;
    for (std::size_t i = 0; i < matte.floatCount(); ++i)
        expanded += matte.data()[i] > 0.5f;
    CHECK_EQ(expanded, 9);
    CHECK_NEAR(matte.at(2, 2), 1.0f, 0.0);
    CHECK_NEAR(matte.at(1, 1), 0.0f, 0.0);

    refinement.expand(matte, -1.0f);
    int contracted = 0;
    for (std::size_t i = 0; i < matte.floatCount(); ++i)
        contracted += matte.data()[i] > 0.5f;
    CHECK_EQ(contracted, 1);
    CHECK_NEAR(matte.at(3, 3), 1.0f, 0.0);
}

TEST(matteRefinement, featherSoftensAHardEdgeWithoutLeavingUnitRange) {
    Matte matte(9, 1);
    for (int x = 0; x < matte.width(); ++x)
        matte.at(x, 0) = x < 4 ? 0.0f : 1.0f;
    MatteRefinement refinement;
    refinement.feather(matte, 1.0f);

    CHECK(matte.at(3, 0) > 0.0f && matte.at(3, 0) < 0.5f);
    CHECK(matte.at(4, 0) > 0.5f && matte.at(4, 0) < 1.0f);
    for (std::size_t i = 0; i < matte.floatCount(); ++i) {
        CHECK(matte.data()[i] >= 0.0f && matte.data()[i] <= 1.0f);
    }
}

TEST(matteRefinement, smoothingSoftensBoundariesButRespectsStrongGuideEdges) {
    Matte matte(5, 1);
    FloatImage guide(5, 1);
    for (int x = 0; x < 5; ++x) {
        matte.at(x, 0) = x < 2 ? 0.0f : 1.0f;
        guide.pixel(x, 0)[0] = guide.pixel(x, 0)[1] = guide.pixel(x, 0)[2] = 0.0f;
        guide.pixel(x, 0)[3] = 1.0f;
    }
    MatteRefinement refinement;
    refinement.smooth(guide, matte, 1.0f);
    CHECK(matte.at(1, 0) > 0.0f && matte.at(1, 0) < 0.5f);
    CHECK(matte.at(2, 0) > 0.5f && matte.at(2, 0) < 1.0f);

    Matte protectedEdge(5, 1);
    FloatImage contrastGuide(5, 1);
    for (int x = 0; x < 5; ++x) {
        protectedEdge.at(x, 0) = x < 2 ? 0.0f : 1.0f;
        const float value = x < 2 ? 0.0f : 1.0f;
        contrastGuide.pixel(x, 0)[0] = contrastGuide.pixel(x, 0)[1] = contrastGuide.pixel(x, 0)[2] =
            value;
        contrastGuide.pixel(x, 0)[3] = 1.0f;
    }
    refinement.smooth(contrastGuide, protectedEdge, 1.0f);
    CHECK(protectedEdge.at(1, 0) < 0.01f);
    CHECK(protectedEdge.at(2, 0) > 0.99f);
}

TEST(matteRefinement, smoothingDetectsDiagonalOnlyAlphaEdges) {
    Matte matte(3, 3);
    matte.fill(0.5f);
    matte.at(0, 0) = 1.0f;
    FloatImage guide(3, 3);
    for (int y = 0; y < guide.height(); ++y) {
        for (int x = 0; x < guide.width(); ++x) {
            guide.pixel(x, y)[0] = guide.pixel(x, y)[1] = guide.pixel(x, y)[2] = 0.0f;
            guide.pixel(x, y)[3] = 1.0f;
        }
    }

    MatteRefinement refinement;
    refinement.smooth(guide, matte, 1.0f);

    // The centre's four cardinal alpha neighbours match it, but its top-left diagonal differs.
    CHECK(matte.at(1, 1) > 0.5f);
}

TEST(matteRefinement, emptyAndMismatchedInputsAreSafe) {
    Matte empty;
    FloatImage guide;
    MatteRefinement refinement;
    refinement.filterComponents(empty, 10, true);
    refinement.expand(empty, 5.0f);
    refinement.feather(empty, 5.0f);
    refinement.smooth(guide, empty, 1.0f);
    CHECK(empty.empty());

    Matte matte(2, 2);
    matte.fill(0.5f);
    refinement.smooth(FloatImage(3, 3), matte, 1.0f);
    CHECK_NEAR(matte.mean(), 0.5f, 0.0);
}
