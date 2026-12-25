#include <gtest/gtest.h>

#include <cstdio>
#include <fstream>
#include <string>

#include <rime_api.h>

namespace {

class RimeSwitchesTest : public testing::Test {
 protected:
  void SetUp() override {
    std::ofstream file("switches_test.schema.yaml");
    file << R"(
schema:
  schema_id: switches_test
  name: Switches
switches:
  - name: label
    states: ["\u4E2D\u6587", English]
    abbrev: [{bad: item}, EN]
  - name: broken
    states: [null, [nested]]
  - options: [null, first, {bad: option}, last]
    states: [null, First, Invalid, Last]
    reset: 2
engine:
  processors: [key_binder]
key_binder:
  bindings:
    - {when: always, accept: x, toggle: first}
    - {when: always, accept: y, unset_option: last}
)";
    file.close();
    ASSERT_TRUE(file.good());
    id = api->create_session();
    ASSERT_NE(0, id);
    ASSERT_TRUE(api->select_schema(id, "switches_test"));
  }

  void TearDown() override {
    api->destroy_session(id);
    std::remove("switches_test.schema.yaml");
  }

  RimeApi* api = rime_get_api();
  RimeSessionId id = 0;
};

TEST_F(RimeSwitchesTest, MissingLabelsAndAbbreviationFallback) {
  EXPECT_EQ(nullptr, api->get_state_label(id, "broken", False));
  auto missing = api->get_state_label_abbreviated(id, "broken", True, True);
  EXPECT_EQ(nullptr, missing.str);
  EXPECT_EQ(0, missing.length);
  auto fallback = api->get_state_label_abbreviated(id, "label", False, True);
  ASSERT_NE(nullptr, fallback.str);
  EXPECT_EQ("\xe4\xb8\xad", std::string(fallback.str, fallback.length));
  auto label = api->get_state_label_abbreviated(id, "label", True, True);
  ASSERT_NE(nullptr, label.str);
  EXPECT_EQ("EN", std::string(label.str, label.length));
  EXPECT_STREQ("\xe4\xb8\xad\xe6\x96\x87",
               api->get_state_label(id, "label", False));
}

TEST_F(RimeSwitchesTest, SkipInvalidOptionsWithoutRenumbering) {
  EXPECT_STREQ("First", api->get_state_label(id, "first", True));
  EXPECT_STREQ("Last", api->get_state_label(id, "last", True));
  api->set_option(id, "first", True);
  api->process_key(id, 'x', 0);
  EXPECT_FALSE(api->get_option(id, "first"));
  EXPECT_TRUE(api->get_option(id, "last"));
  api->process_key(id, 'y', 0);
  EXPECT_TRUE(api->get_option(id, "last"));
  api->process_key(id, 'x', 0);
  EXPECT_TRUE(api->get_option(id, "first"));
  EXPECT_FALSE(api->get_option(id, "last"));
}

}  // namespace
