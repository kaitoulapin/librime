//
// Copyright RIME Developers
// Distributed under the BSD License
//
#include <filesystem>
#include <memory>

#include <gtest/gtest.h>

#include <rime/config.h>
#include <rime_api.h>
#include <rime_levers_api.h>

namespace {

constexpr const char* kConfigId = "customize_bool_test";
constexpr const char* kConfigFile = "customize_bool_test.custom.yaml";

}  // namespace

TEST(RimeLeversApiTest, FailedSaveCanBeRetried) {
  namespace fs = std::filesystem;
  const char* file = "retry_save_test.custom.yaml";
  auto* module = rime_get_api()->find_module("levers");
  ASSERT_NE(nullptr, module);
  auto* api = reinterpret_cast<RimeLeversApi*>(module->get_api());
  ASSERT_NE(nullptr, api);
  std::unique_ptr<RimeCustomSettings, decltype(api->custom_settings_destroy)>
      settings(api->custom_settings_init("retry_save_test", "rime_test"),
               api->custom_settings_destroy);
  ASSERT_TRUE(settings);
  ASSERT_TRUE(api->customize_int(settings.get(), "retry", 42));

  // A directory at the target path fails even when running as root.
  ASSERT_TRUE(fs::create_directory(file));
  EXPECT_FALSE(api->save_settings(settings.get()));
  EXPECT_TRUE(api->settings_is_modified(settings.get()));
  ASSERT_TRUE(fs::remove(file));
  ASSERT_TRUE(api->save_settings(settings.get()));
  EXPECT_FALSE(api->settings_is_modified(settings.get()));
  rime::Config saved;
  ASSERT_TRUE(saved.LoadFromFile(rime::path(file)));
  EXPECT_EQ("42", saved["patch"]["retry"].ToString());
  EXPECT_TRUE(fs::remove(file));
}

// In the default API flavor Bool is int. Ensure customize_bool() selects the
// bool overload of ConfigValue so the value is stored as "true"/"false" and
// can later be read back with GetBool().
TEST(RimeLeversApiTest, CustomizeBoolPersistsBoolean) {
  namespace fs = std::filesystem;
  fs::remove(kConfigFile);

  RimeApi* rime = rime_get_api();
  ASSERT_NE(rime, nullptr);
  RimeModule* module = rime->find_module("levers");
  ASSERT_NE(module, nullptr);
  auto* levers = reinterpret_cast<RimeLeversApi*>(module->get_api());
  ASSERT_NE(levers, nullptr);
  ASSERT_TRUE(RIME_API_AVAILABLE(levers, custom_settings_init));
  ASSERT_TRUE(RIME_API_AVAILABLE(levers, customize_bool));
  ASSERT_TRUE(RIME_API_AVAILABLE(levers, save_settings));

  RimeCustomSettings* settings =
      levers->custom_settings_init(kConfigId, "rime_test");
  ASSERT_NE(settings, nullptr);
  ASSERT_TRUE(levers->customize_bool(settings, "test_bool", True) != False);
  EXPECT_TRUE(levers->save_settings(settings) != False);
  levers->custom_settings_destroy(settings);

  rime::Config config;
  ASSERT_TRUE(config.LoadFromFile(rime::path(kConfigFile)));
  bool value = false;
  ASSERT_TRUE(config.GetBool("patch/test_bool", &value));
  EXPECT_TRUE(value);

  fs::remove(kConfigFile);
}
