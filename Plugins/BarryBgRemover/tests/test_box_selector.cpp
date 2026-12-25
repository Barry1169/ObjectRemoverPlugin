// SPDX-License-Identifier: MIT
#include "TestCase.h"
#include "inference/BoxSelector.h"
#include <cstdlib>
#include <fstream>
using namespace aibgr;
TEST(boxSelection, rejectsMissingModels) {
    BoxSelector selector; CHECK(!selector.open("missing","missing","missing").ok());
    FloatImage im(2,2); Matte m(2,2); CHECK(!selector.refine(im,m,false).ok());
}

TEST(boxSelection, buildsCombinedBoxAndMultiplePointPrompts) {
    FrameContext ctx; ctx.renderWindow={0,0,1000,500};
    const BrushStroke addBox{true,1,{{800,400},{100,100}},false,true,false};
    const BrushStroke addPt1{true,1,{{300,250}},false,false,true};
    const BrushStroke remPt1{false,1,{{150,150}},false,false,true};
    const BrushStroke addPt2{true,1,{{500,300}},false,false,true};
    const auto q=buildSamPromptQueries({addBox,addPt1,remPt1,addPt2},ctx,1000,500,1000,500);
    CHECK_EQ(q.size(),size_t(1));
    CHECK(q[0].keep); CHECK(q[0].hasBox);
    CHECK_EQ(q[0].labels.size(),size_t(5));
    CHECK_EQ(q[0].coords.size(),size_t(10));
    CHECK_NEAR(q[0].labels[0],2.0,1e-6); CHECK_NEAR(q[0].labels[1],3.0,1e-6);
    CHECK_NEAR(q[0].labels[2],1.0,1e-6); CHECK_NEAR(q[0].labels[3],0.0,1e-6);
    CHECK_NEAR(q[0].labels[4],1.0,1e-6);
    // Box corners are sorted TL->BR with OFX bottom-up Y flipped to encoder top-down Y.
    CHECK_NEAR(q[0].coords[0],100.0,1e-4); CHECK_NEAR(q[0].coords[1],100.0,1e-4);
    CHECK_NEAR(q[0].coords[2],800.0,1e-4); CHECK_NEAR(q[0].coords[3],400.0,1e-4);
    CHECK_NEAR(q[0].coords[4],300.0,1e-4); CHECK_NEAR(q[0].coords[5],250.0,1e-4);
    CHECK_NEAR(q[0].coords[6],150.0,1e-4); CHECK_NEAR(q[0].coords[7],350.0,1e-4);
    CHECK_NEAR(q[0].coords[8],500.0,1e-4); CHECK_NEAR(q[0].coords[9],200.0,1e-4);
}

TEST(boxSelection, removeBoxFlipsPointLabelsToMatchKeepRemove) {
    FrameContext ctx; ctx.renderWindow={0,0,200,100};
    const BrushStroke addBox{true,1,{{10,10},{190,90}},false,true,false};
    const BrushStroke remBox{false,1,{{50,20},{150,80}},false,true,false};
    const BrushStroke keepPt{true,1,{{70,50}},false,false,true};   // protect from removal => 0
    const BrushStroke remPt{false,1,{{120,50}},false,false,true};  // include in removal   => 1
    const auto q=buildSamPromptQueries({addBox,remBox,keepPt,remPt},ctx,200,100,200,100);
    CHECK_EQ(q.size(),size_t(2));
    CHECK(q[0].keep); CHECK_EQ(q[0].labels.size(),size_t(2));
    CHECK(!q[1].keep); CHECK_EQ(q[1].labels.size(),size_t(4));
    CHECK_NEAR(q[1].labels[0],2.0,1e-6); CHECK_NEAR(q[1].labels[1],3.0,1e-6);
    CHECK_NEAR(q[1].labels[2],0.0,1e-6); CHECK_NEAR(q[1].labels[3],1.0,1e-6);
}

TEST(boxSelection, standalonePointsAndLimitsAndProxyTransform) {
    FrameContext proxy; proxy.renderScaleX=proxy.renderScaleY=0.5; proxy.renderWindow={10,20,210,120};
    const BrushStroke pt1{true,1,{{120,140}},false,false,true}; // (60-10, 70-20) = (50, 50) -> y flipped 100-50=50
    const BrushStroke pt2{false,1,{{220,160}},false,false,true}; // (110-10, 80-20) = (100, 60) -> y flipped 40
    const auto q=buildSamPromptQueries({pt1,pt2},proxy,200,100,200,100);
    CHECK_EQ(q.size(),size_t(1));
    CHECK(q[0].keep); CHECK(!q[0].hasBox); CHECK_EQ(q[0].labels.size(),size_t(2));
    CHECK_NEAR(q[0].labels[0],1.0,1e-6); CHECK_NEAR(q[0].labels[1],0.0,1e-6);
    CHECK_NEAR(q[0].coords[0],50.0,1e-4); CHECK_NEAR(q[0].coords[1],50.0,1e-4);
    CHECK_NEAR(q[0].coords[2],100.0,1e-4); CHECK_NEAR(q[0].coords[3],40.0,1e-4);

    // Negative-only points without an add box/point must fail loudly.
    bool threw=false;
    try { (void)buildSamPromptQueries({pt2},proxy,200,100,200,100); } catch (const std::runtime_error&) { threw=true; }
    CHECK(threw);

    // Too many points on a single prompt must fail loudly.
    std::vector<BrushStroke> many;
    many.push_back({true,1,{{10,10},{100,100}},false,true,false});
    for(size_t i=0;i<kMaxAiPointsPerPrompt+1;++i) many.push_back({true,1,{{50,50}},false,false,true});
    threw=false;
    try { (void)buildSamPromptQueries(many,FrameContext{},200,200,200,200); } catch (const std::runtime_error&) { threw=true; }
    CHECK(threw);
}
TEST(boxSelection, realTreeImageWhenProvided) {
    const char* runtime=std::getenv("AIBGR_TEST_ORT");
    const char* enc=std::getenv("AIBGR_TEST_BOX_ENCODER"), *dec=std::getenv("AIBGR_TEST_BOX_DECODER");
    const char* raw=std::getenv("AIBGR_TEST_BOX_TREE_RAW");
    if(!runtime||!enc||!dec||!raw) return;
    FloatImage image(1024,574); std::ifstream in(raw,std::ios::binary);
    in.read(reinterpret_cast<char*>(image.data()),static_cast<std::streamsize>(image.floatCount()*sizeof(float)));
    CHECK(in.good()); if(!in.good()) return;
    BoxSelector selector; auto loaded=selector.open(runtime,enc,dec); CHECK_MSG(loaded.ok(),loaded.toString()); if(!loaded.ok()) return;
    FrameContext ctx; ctx.renderWindow={0,0,1024,574};
    BrushStroke box{true,1,{{100,4},{825,573}},false,true};
    selector.configure({box},ctx); Matte result(1024,574); result.fill(0.5f);
    auto r=selector.refine(image,result,false); CHECK_MSG(r.ok(),r.toString()); if(!r.ok())return;
    CHECK(result.at(500,250)>0.9f); CHECK(result.at(40,400)<0.1f); CHECK(result.at(300,125)>0.9f);
    // Alternate hypothesis recovers part of the missing left foliage on this supplied image.
    selector.configure({box},ctx,true); Matte detail(1024,574); detail.fill(0.5f);
    CHECK(selector.refine(image,detail,false).ok());
    size_t gained=0, foliage=0, lost=0;
    for(int y=0;y<574;++y) for(int x=0;x<1024;++x) {
        if(detail.at(x,y)>result.at(x,y)+0.1f) { ++gained; if(x>=120&&x<330&&y>=280&&y<450) ++foliage; }
        if(detail.at(x,y)+0.001f<result.at(x,y)) ++lost;
    }
    CHECK(gained>100); CHECK(foliage>100); CHECK_EQ(lost,size_t(0)); CHECK(detail.at(40,400)<0.1f);
    selector.configure({box},ctx); Matte normalAgain(1024,574);
    CHECK(selector.refine(image,normalAgain,false).ok()); CHECK_NEAR(normalAgain.at(500,250),result.at(500,250),1e-5);
    BrushStroke removeLeft{false,1,{{249,14},{366,164}},false,true};
    selector.configure({box,removeLeft},ctx); Matte removed(1024,574); removed.fill(0.5f);
    CHECK(selector.refine(image,removed,false).ok());
    CHECK(removed.at(300,125)<0.1f); CHECK(removed.at(500,250)>0.9f);
    BrushStroke addLeft=removeLeft; addLeft.keep=true;
    selector.configure({box,removeLeft,addLeft},ctx); Matte restored(1024,574); restored.fill(0.5f);
    CHECK(selector.refine(image,restored,false).ok()); CHECK(restored.at(300,125)>0.9f);
    selector.configure({box},ctx);
    Matte inverted(1024,574); inverted.fill(0.5f); CHECK(selector.refine(image,inverted,true).ok());
    CHECK_NEAR(result.at(500,250)+inverted.at(500,250),1.0,1e-5);
    CHECK_NEAR(result.at(40,400)+inverted.at(40,400),1.0,1e-5);
    // Same canonical box at proxy scale / nonzero window produces the same mask.
    FrameContext proxy; proxy.renderScaleX=proxy.renderScaleY=0.5; proxy.renderWindow={10,20,1034,594};
    BrushStroke transformed{true,1,{{220,48},{1670,1186}},false,true};
    selector.configure({transformed},proxy); Matte again(1024,574); again.fill(0.5f);
    CHECK(selector.refine(image,again,false).ok()); CHECK_NEAR(again.at(500,250),result.at(500,250),1e-5);
    selector.clearCache(); CHECK(selector.refine(image,again,false).ok()); CHECK_NEAR(again.at(40,400),result.at(40,400),1e-5);
}
