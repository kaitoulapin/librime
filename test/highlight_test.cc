#include <gtest/gtest.h>

#include <cstdio>
#include <fstream>
#include <limits>

#include <rime_api.h>

namespace {

class RimeHighlightTest : public testing::Test {
 protected:
  void SetUp() override {
    std::ofstream file("highlight_test.schema.yaml");
    file << R"(
schema:
  schema_id: highlight_test
  name: Highlight
menu:
  page_size: 3
engine:
  segmentors: [punct_segmentor]
  translators: [punct_translator]
punctuator:
  half_shape:
    '.': [a, b, c, d, e]
)";
    file.close();
    ASSERT_TRUE(file.good());
    id = api->create_session();
    ASSERT_NE(0, id);
    ASSERT_TRUE(api->select_schema(id, "highlight_test"));
    ASSERT_TRUE(api->set_input(id, "."));
  }

  void TearDown() override {
    api->destroy_session(id);
    std::remove("highlight_test.schema.yaml");
  }

  void ExpectHighlight(int page, int index) {
    RIME_STRUCT(RimeContext, ctx);
    ASSERT_TRUE(api->get_context(id, &ctx));
    EXPECT_EQ(page, ctx.menu.page_no);
    EXPECT_EQ(index, ctx.menu.highlighted_candidate_index);
    EXPECT_EQ(page == 0 ? 3 : 2, ctx.menu.num_candidates);
    api->free_context(&ctx);
  }

  RimeApi* api = rime_get_api();
  RimeSessionId id = 0;
};

TEST_F(RimeHighlightTest, MissingCandidatesDoNotMoveTheHighlight) {
  ExpectHighlight(0, 0);
  EXPECT_FALSE(api->highlight_candidate(id, 5));
  EXPECT_FALSE(
      api->highlight_candidate(id, std::numeric_limits<size_t>::max()));
  ExpectHighlight(0, 0);
  ASSERT_TRUE(api->highlight_candidate(id, 3));
  EXPECT_FALSE(api->highlight_candidate_on_current_page(id, 2));
  ExpectHighlight(1, 0);
  EXPECT_TRUE(api->highlight_candidate_on_current_page(id, 1));
  EXPECT_FALSE(api->highlight_candidate_on_current_page(id, 1));
  ExpectHighlight(1, 1);
}

TEST_F(RimeHighlightTest, PagingStillStopsAtTheLastCandidate) {
  ASSERT_TRUE(api->highlight_candidate_on_current_page(id, 2));
  EXPECT_TRUE(api->change_page(id, False));
  ExpectHighlight(1, 1);
}

}  // namespace
