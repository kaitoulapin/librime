//
// Copyright RIME Developers
// Distributed under the BSD License
//

#include <gtest/gtest.h>

#include <boost/uuid/random_generator.hpp>
#include <boost/uuid/uuid_io.hpp>

#include <rime/component.h>
#include <rime/config/compiled_cache.h>
#include <rime/deployer.h>
#include <rime/lever/deployment_tasks.h>

#include <algorithm>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <system_error>

#include <rime/algo/fs.h>
#include <rime/service.h>
#include <rime_api.h>
#include "rime/config/config_component.h"
#include "rime/registry.h"

namespace fs = std::filesystem;
using namespace rime;

class RimeDeploymentTasksTest : public ::testing::Test {
 protected:
  RimeDeploymentTasksTest() = default;

  void CleanUp() {
    std::error_code ec;
    fs::remove("installation.yaml", ec);
  }
  void SetUp() override { CleanUp(); }
  void TearDown() override { CleanUp(); }
};

TEST_F(RimeDeploymentTasksTest, InstallationUpdate) {
  Registry& r = Registry::instance();
  r.Register("installation_update", new Component<InstallationUpdate>);
  // initialization
  string sync_dir;
  {
    rime::Deployer deployer;
    deployer.distribution_code_name = "rime-test";
    deployer.distribution_name = "rime-test";
    deployer.distribution_version = "1.0.0";
    EXPECT_TRUE(
        deployer.RunTask("installation_update", rime::TaskInitializer()));
    Config config;
    EXPECT_TRUE(config.LoadFromFile(path("installation.yaml")));
    EXPECT_EQ(config["distribution_code_name"].ToString(), "rime-test");
    EXPECT_EQ(config["distribution_name"].ToString(), "rime-test");
    EXPECT_EQ(config["distribution_version"].ToString(), "1.0.0");
    EXPECT_TRUE(config.HasKey("backup_config_files"));
    EXPECT_TRUE(config.HasKey("install_time"));
    EXPECT_TRUE(config.HasKey("installation_id"));
    EXPECT_TRUE(config.HasKey("rime_version"));
    EXPECT_TRUE(config.HasKey("sync_dir"));
    sync_dir = config["sync_dir"].ToString();
    EXPECT_EQ(path(sync_dir), path(".") / "sync");
    EXPECT_FALSE(config.HasKey("update_time"));
  }
  // update
  string update_time;
  {
    rime::Deployer deployer;
    deployer.distribution_code_name = "rime-test";
    deployer.distribution_name = "rime-test";
    deployer.distribution_version = "2.0.0";
    EXPECT_TRUE(
        deployer.RunTask("installation_update", rime::TaskInitializer()));
    Config config;
    EXPECT_TRUE(config.LoadFromFile(path("installation.yaml")));
    EXPECT_EQ(config["distribution_code_name"].ToString(), "rime-test");
    EXPECT_EQ(config["distribution_name"].ToString(), "rime-test");
    EXPECT_EQ(config["distribution_version"].ToString(), "2.0.0");
    EXPECT_TRUE(config.HasKey("backup_config_files"));
    EXPECT_TRUE(config.HasKey("install_time"));
    EXPECT_TRUE(config.HasKey("installation_id"));
    EXPECT_TRUE(config.HasKey("rime_version"));
    EXPECT_TRUE(config.HasKey("sync_dir"));
    EXPECT_EQ(config["sync_dir"].ToString(), sync_dir);
    EXPECT_TRUE(config.HasKey("update_time"));
    update_time = config["update_time"].ToString();
    EXPECT_TRUE(!update_time.empty());
  }
  // no update
  {
    rime::Deployer deployer;
    deployer.distribution_code_name = "rime-test";
    deployer.distribution_name = "rime-test";
    deployer.distribution_version = "2.0.0";
    EXPECT_TRUE(
        deployer.RunTask("installation_update", rime::TaskInitializer()));
    Config config;
    EXPECT_TRUE(config.LoadFromFile(path("installation.yaml")));
    EXPECT_EQ(config["update_time"].ToString(), update_time);
    EXPECT_TRUE(config.HasKey("sync_dir"));
    EXPECT_EQ(config["sync_dir"].ToString(), sync_dir);
  }
}

TEST_F(RimeDeploymentTasksTest, InstallationUpdateRecover) {
  Registry& r = Registry::instance();
  r.Register("installation_update", new Component<InstallationUpdate>);
  // write a corrupted installation.yaml
  {
    std::ofstream fout("installation.yaml");
    fout << "|\n  abc";  // root node is a scalar
    fout.close();
    Config config;
    config.LoadFromFile(path("installation.yaml"));
    EXPECT_TRUE(config.IsValue(""));
  }
  {
    rime::Deployer deployer;
    deployer.distribution_code_name = "rime-test";
    deployer.distribution_name = "rime-test";
    deployer.distribution_version = "2.0.0";
    EXPECT_TRUE(
        deployer.RunTask("installation_update", rime::TaskInitializer()));
    Config config;
    EXPECT_TRUE(config.LoadFromFile(path("installation.yaml")));
    EXPECT_TRUE(config.LoadFromFile(path("installation.yaml")));
    EXPECT_EQ(config["distribution_code_name"].ToString(), "rime-test");
    EXPECT_EQ(config["distribution_name"].ToString(), "rime-test");
    EXPECT_EQ(config["distribution_version"].ToString(), "2.0.0");
    EXPECT_TRUE(config.HasKey("backup_config_files"));
    EXPECT_TRUE(config.HasKey("install_time"));
    EXPECT_TRUE(config.HasKey("installation_id"));
    EXPECT_TRUE(config.HasKey("rime_version"));
    EXPECT_TRUE(config.HasKey("sync_dir"));
    EXPECT_FALSE(config.HasKey("update_time"));  // as if it is newly installed
  }
}

namespace {

// Use the actual deployment API, with separate source and staging directories.
// Restore the global test runtime even when an assertion exits the test early.
class RimeConfigTimestampTest : public testing::Test {
 protected:
  void SetUp() override {
    root_ = fs::temp_directory_path() /
            boost::uuids::to_string(boost::uuids::random_generator()());
    created_ = fs::create_directory(root_);
    ASSERT_TRUE(created_);
    ASSERT_TRUE(fs::create_directory(root_ / "shared"));
    ASSERT_TRUE(fs::create_directory(root_ / "user"));
    const auto shared_dir = (root_ / "shared").u8string();
    const auto user_dir = (root_ / "user").u8string();
    RIME_STRUCT(RimeTraits, traits);
    traits.shared_data_dir = shared_dir.c_str();
    traits.user_data_dir = user_dir.c_str();
    api_->finalize();
    switched_ = true;
    api_->deployer_initialize(&traits);
  }

  void TearDown() override {
    if (switched_) {
      api_->finalize();
      RIME_STRUCT(RimeTraits, traits);
      traits.shared_data_dir = traits.user_data_dir = traits.prebuilt_data_dir =
          traits.staging_dir = ".";
      traits.app_name = "rime.test";
      api_->initialize(&traits);
    }
    if (created_) {
      std::error_code ec;
      fs::remove_all(root_, ec);
      EXPECT_FALSE(ec);
    }
  }

  void Write(const fs::path& file, const char* text) {
    std::ofstream out(file);
    out << text;
    out.close();
    EXPECT_TRUE(out.good());
  }

  bool Deploy() {
    return api_->deploy_config_file("frontend.yaml", "config_version") != False;
  }

  void ExpectStyle(int font_point, const char* layout) {
    Config config;
    ASSERT_TRUE(config.LoadFromFile(path(
        root_ / "user" / "build" / compiled_cache_filename("frontend.yaml"))));
    EXPECT_EQ(config["style"]["font_point"].ToInt(), font_point);
    EXPECT_EQ(config["style"]["layout"].ToString(), layout);
  }

  RimeApi* const api_ = rime_get_api();
  fs::path root_;
  bool created_ = false;
  bool switched_ = false;
};

TEST_F(RimeConfigTimestampTest, SetupReplacesProfileAndNullInitReusesIt) {
  Write(root_ / "user/installation.yaml",
        "installation_id: old-id\nsync_dir: old-sync\nbackup_config_files: "
        "false\n");
  ASSERT_TRUE(api_->run_task("installation_update"));
  auto& deployer = Service::instance().deployer();
  EXPECT_EQ("old-id", deployer.user_id);
  EXPECT_FALSE(deployer.backup_config_files);
  api_->finalize();

  RIME_STRUCT(RimeTraits, next);
  const auto next_dir = (root_ / "next").u8string();
  next.user_data_dir = next_dir.c_str();
  next.distribution_name = "next";
  api_->setup(&next);
  api_->deployer_initialize(nullptr);
  EXPECT_EQ(path("."), deployer.shared_data_dir);
  EXPECT_EQ(path(".") / "build", deployer.prebuilt_data_dir);
  EXPECT_EQ(root_ / "next" / "build", deployer.staging_dir);
  EXPECT_EQ(root_ / "next/sync", deployer.sync_dir);
  EXPECT_EQ("unknown", deployer.user_id);
  EXPECT_TRUE(deployer.backup_config_files);
  ASSERT_TRUE(api_->run_task("installation_update"));
  const auto next_id = deployer.user_id;
  EXPECT_NE("old-id", next_id);
  EXPECT_NE("unknown", next_id);

  api_->finalize();
  api_->initialize(nullptr);
  EXPECT_EQ(next_id, deployer.user_id);
  EXPECT_EQ(root_ / "next", deployer.user_data_dir);
  api_->finalize();
  RIME_STRUCT(RimeTraits, defaults);
  api_->setup(&defaults);
  EXPECT_EQ(path("."), deployer.user_data_dir);
  EXPECT_EQ("unknown", deployer.user_id);
  EXPECT_TRUE(deployer.distribution_name.empty());
}

TEST_F(RimeConfigTimestampTest, DirectDeployerInitDoesNotReuseAnotherUser) {
  Write(root_ / "user/installation.yaml",
        "installation_id: old-id\nsync_dir: old-sync\nbackup_config_files: "
        "false\n");
  ASSERT_TRUE(api_->run_task("installation_update"));
  auto& deployer = Service::instance().deployer();
  EXPECT_FALSE(deployer.backup_config_files);
  Write(root_ / "user/installation.yaml", "installation_id: old-id\n");
  ASSERT_TRUE(api_->run_task("installation_update"));
  EXPECT_TRUE(deployer.backup_config_files);
  api_->finalize();
  RIME_STRUCT(RimeTraits, traits);
  const auto other = (root_ / "other").u8string();
  traits.user_data_dir = other.c_str();
  api_->deployer_initialize(&traits);
  EXPECT_EQ("unknown", deployer.user_id);
  EXPECT_EQ(root_ / "other/sync", deployer.sync_dir);
  EXPECT_EQ(path("."), deployer.shared_data_dir);
}

TEST_F(RimeConfigTimestampTest, PreservesUserSourceConfigurations) {
  struct Case {
    const char* name;
    const char* shared_version;
    const char* user_version;
  };
  const Case cases[] = {
      {"default", "2026-02-06", "LTS"},
      {"weasel", "2024-09-25", "LTS"},
      {"older", "2.0", "1.0"},
      {"customized", "1.0", "1.0.custom.123"},
  };
  const auto read = [](const fs::path& file) {
    std::ifstream stream(file, std::ios::binary);
    return string(std::istreambuf_iterator<char>(stream),
                  std::istreambuf_iterator<char>());
  };
  for (const auto& item : cases) {
    SCOPED_TRACE(item.name);
    const string name = string(item.name) + ".yaml";
    const auto shared = root_ / "shared" / name;
    const auto user = root_ / "user" / name;
    const string shared_yaml = string("config_version: '") +
                               item.shared_version + "'\nvalue: shared\n";
    const string user_yaml =
        string("config_version: '") + item.user_version + "'\nvalue: user\n";
    Write(shared, shared_yaml.c_str());
    Write(user, user_yaml.c_str());
    const auto original = read(user);
    const auto timestamp = fs::last_write_time(user);
    ASSERT_TRUE(api_->deploy_config_file(name.c_str(), "config_version"));
    EXPECT_TRUE(fs::is_regular_file(user));
    EXPECT_EQ(read(user), original);
    if (fs::is_regular_file(user))
      EXPECT_EQ(fs::last_write_time(user), timestamp);
    EXPECT_FALSE(fs::exists(root_ / "user/trash" / name));
    Config compiled;
    ASSERT_TRUE(compiled.LoadFromFile(
        path(root_ / "user" / "build" / compiled_cache_filename(name))));
    EXPECT_EQ(compiled["value"].ToString(), "user");
  }
}

TEST_F(RimeConfigTimestampTest, InvalidatesSameSecondEditsAndReusesCache) {
  using namespace std::chrono;
  const auto source = root_ / "shared/frontend.yaml";
  const auto patch = root_ / "user/frontend.custom.yaml";
  const auto built =
      root_ / "user" / "build" / compiled_cache_filename("frontend.yaml");
  Write(
      source,
      "config_version: '1.0'\nstyle:\n  font_point: 12\n  layout: vertical\n");
  ASSERT_TRUE(Deploy());
  ExpectStyle(12, "vertical");
  {
    Config config;
    ASSERT_TRUE(config.LoadFromFile(path(built)));
    if (!config.IsMap("__build_info/timestamps"))
      GTEST_SKIP() << "Built without configuration timestamps";
  }

  // Deterministically simulate two saves inside one second.
  const auto second =
      time_point_cast<seconds>(fs::file_time_type::clock::now()) - seconds(20);
  const auto first_time = second + milliseconds(200);
  const auto second_time = second + milliseconds(400);
  Write(patch, "patch:\n  style/font_point: 20\n  style/layout: horizontal\n");
  fs::last_write_time(patch, first_time);
  const auto first_actual = fs::last_write_time(patch);
  ASSERT_TRUE(Deploy());
  ExpectStyle(20, "horizontal");

  // Mark the built file without changing its contents; a cache hit must not
  // rewrite it or trigger a false-positive invalidation.
  fs::last_write_time(built, second - seconds(60));
  const auto cached_time = fs::last_write_time(built);
  ASSERT_TRUE(Deploy());
  EXPECT_EQ(cached_time, fs::last_write_time(built));

  Write(patch, "patch:\n  style/layout: horizontal\n");
  fs::last_write_time(patch, second_time);
  const auto second_actual = fs::last_write_time(patch);
  if (first_actual == second_actual ||
      time_point_cast<seconds>(first_actual) !=
          time_point_cast<seconds>(second_actual))
    GTEST_SKIP() << "Filesystem does not preserve distinct subsecond times";
  ASSERT_TRUE(Deploy());
  ExpectStyle(12, "horizontal");

  // Older builds saved integer seconds. Updating must migrate them once.
  {
    Config config;
    ASSERT_TRUE(config.LoadFromFile(path(built)));
    ASSERT_TRUE(config.SetInt("__build_info/timestamps/frontend", 123));
    ASSERT_TRUE(config.SaveToFile(path(built)));
  }
  ASSERT_TRUE(Deploy());
  {
    Config config;
    ASSERT_TRUE(config.LoadFromFile(path(built)));
    EXPECT_EQ(config["__build_info"]["timestamps"]["frontend"].ToString(),
              filesystem::file_timestamp(fs::last_write_time(source)));
  }

  ASSERT_TRUE(fs::remove(patch));
  ASSERT_TRUE(Deploy());
  ExpectStyle(12, "vertical");
  fs::last_write_time(built, second - seconds(60));
  const auto missing_cached_time = fs::last_write_time(built);
  ASSERT_TRUE(Deploy());
  EXPECT_EQ(missing_cached_time, fs::last_write_time(built));
}

}  // namespace

#ifdef RIME_MESSAGEPACK_CACHE
TEST(CompiledCacheNamingTest, UsesDistinctBinaryTypeSuffixes) {
  EXPECT_EQ(compiled_cache_filename("default.yaml"), "default.config.bin");
  EXPECT_EQ(compiled_cache_filename("luna_pinyin.schema.yaml"),
            "luna_pinyin.schema.bin");
  EXPECT_EQ(compiled_cache_filename("luna_pinyin.table.yaml"),
            "luna_pinyin.table.config.bin");
  EXPECT_EQ(compiled_cache_filename("luna_pinyin.table.bin"),
            "luna_pinyin.table.bin");
}

TEST_F(RimeConfigTimestampTest, FailedMessagePackWriteKeepsChanges) {
  Config config;
  config["retry"] = "value";
  ASSERT_TRUE(config.modified());
  const auto directory = root_ / "missing";
  const auto file = directory / "retry.config.bin";
  EXPECT_FALSE(config.SaveToFile(path(file)));
  EXPECT_TRUE(config.modified());
  ASSERT_TRUE(fs::create_directory(directory));
  ASSERT_TRUE(config.SaveToFile(path(file)));
  EXPECT_FALSE(config.modified());
  Config persisted;
  ASSERT_TRUE(persisted.LoadFromFile(path(file)));
  EXPECT_EQ(persisted["retry"].ToString(), "value");
}

TEST_F(RimeConfigTimestampTest, MessagePackMatchesYamlAndRecoversCache) {
  const auto source = root_ / "shared/frontend.yaml";
  const auto binary =
      root_ / "user" / "build" / compiled_cache_filename("frontend.yaml");
  const auto yaml = root_ / "user" / "legacy.yaml";
  Write(source, R"(config_version: "1.0"
style:
  text: "001"
  null_text: "null"
  multiline: "first\nsecond"
  crlf: "first\r\nsecond\r\n"
  nested:
    inner:
      list: ["first\nsecond", "trailing\n", "two\n\n"]
  bool_text: "true"
  empty_text: ""
  unicode: "日本語"
  list: [first, null, "last"]
  empty_map: {}
  empty_list: []
  null_field: null
)");
  ASSERT_TRUE(Deploy());
  ASSERT_TRUE(fs::exists(binary));
  EXPECT_EQ(binary.filename(), "frontend.config.bin");
  EXPECT_FALSE(fs::exists(root_ / "user" / "rabbit-build"));
  EXPECT_FALSE(fs::exists(root_ / "user" / "build/frontend.yaml"));
  Config compiled;
  ASSERT_TRUE(compiled.LoadFromFile(path(binary)));
  Config original;
  ASSERT_TRUE(original.LoadFromFile(path(source)));
  ASSERT_TRUE(original.SaveToFile(path(yaml)));
  Config legacy;
  ASSERT_TRUE(legacy.LoadFromFile(path(yaml)));
  // Remove generated dependency metadata before comparing the emitted tree.
  compiled.SetItem("__build_info", nullptr);
  const auto comparison = root_ / "user" / "comparison.yaml";
  ASSERT_TRUE(compiled.SaveToFile(path(comparison)));
  const auto read = [](const fs::path& file) {
    std::ifstream stream(file, std::ios::binary);
    return string(std::istreambuf_iterator<char>(stream),
                  std::istreambuf_iterator<char>());
  };
  const auto canonical_yaml = root_ / "user" / "canonical-legacy.yaml";
  ASSERT_TRUE(legacy.SaveToFile(path(canonical_yaml)));
  EXPECT_EQ(read(comparison), read(canonical_yaml));
  EXPECT_EQ(compiled["style"]["null_text"].ToString(),
            legacy["style"]["null_text"].ToString());
  EXPECT_EQ(compiled["style"]["multiline"].ToString(),
            legacy["style"]["multiline"].ToString());
  EXPECT_EQ(compiled["style"]["list"].size(), legacy["style"]["list"].size());
  EXPECT_EQ(compiled["style"]["crlf"].ToString(),
            legacy["style"]["crlf"].ToString());
  const auto old_bytes = fs::file_size(binary);
  Write(binary, "corrupt");
  Config broken;
  EXPECT_FALSE(broken.LoadFromFile(path(binary)));
  ASSERT_TRUE(Deploy());
  ASSERT_TRUE(compiled.LoadFromFile(path(binary)));
  EXPECT_EQ(fs::file_size(binary), old_bytes);
  EXPECT_EQ(compiled["style"]["text"].ToString(), "001");
  EXPECT_TRUE(fs::is_regular_file(source));
  EXPECT_TRUE(fs::is_regular_file(yaml));
}

TEST_F(RimeConfigTimestampTest, MessagePackAutoMaintenanceIsIndependent) {
  const auto user = root_ / "user";
  const auto shared = root_ / "shared";
  const auto build = user / "build";
  ASSERT_TRUE(fs::create_directory(build));
  Write(build / "default.yaml", "legacy: true\n");
  // A cache in the former experimental directory must not be selected.
  const auto former_build = user / "rabbit-build";
  ASSERT_TRUE(fs::create_directory(former_build));
  Write(former_build / "default.config.bin", "old experimental cache");
  Write(user / "user.yaml", "var:\n  last_build_time: 1234\n");
  Write(shared / "default.yaml", "config_version: '1.0'\nschema_list: []\n");
  const auto old_time = fs::last_write_time(build / "default.yaml");

  ASSERT_TRUE(api_->start_maintenance(False));
  api_->join_maintenance_thread();
  const auto marker = build / ".rabbit-cache-ready";
  const auto config_path = build / "default.config.bin";
  ASSERT_TRUE(fs::exists(marker));
  ASSERT_TRUE(fs::exists(config_path));
  Config current;
  ASSERT_TRUE(current.LoadFromFile(path(config_path)));
  EXPECT_TRUE(current.GetList("schema_list"));
  EXPECT_FALSE(current.HasKey("legacy"));
  // Directory timestamp setters are not portable (notably MinGW). Move the
  // regular readiness marker past the newest source timestamp instead.
  const auto newest =
      (std::max)({fs::last_write_time(marker), fs::last_write_time(user),
                  fs::last_write_time(shared),
                  fs::last_write_time(shared / "default.yaml")});
  fs::last_write_time(marker, newest + std::chrono::seconds(2));
  EXPECT_FALSE(api_->start_maintenance(False));
  api_->join_maintenance_thread();

  // Old experimental extensions must not prevent automatic deployment.
  const auto former_cache = build / "default.rimec";
  ASSERT_TRUE(fs::copy_file(config_path, former_cache));
  const auto former_time = fs::last_write_time(former_cache);
  ASSERT_TRUE(fs::remove(config_path));
  ASSERT_TRUE(api_->start_maintenance(False));
  api_->join_maintenance_thread();
  ASSERT_TRUE(fs::exists(config_path));
  EXPECT_EQ(fs::last_write_time(former_cache), former_time);

  Write(config_path, "bad cache");
  ASSERT_TRUE(api_->start_maintenance(False));
  api_->join_maintenance_thread();
  Config repaired;
  ASSERT_TRUE(repaired.LoadFromFile(path(config_path)));
  EXPECT_TRUE(repaired.GetList("schema_list"));
  EXPECT_EQ(fs::last_write_time(build / "default.yaml"), old_time);
  Config legacy;
  ASSERT_TRUE(legacy.LoadFromFile(path(build / "default.yaml")));
  EXPECT_TRUE(legacy["legacy"].ToBool());
  EXPECT_EQ(fs::file_size(former_build / "default.config.bin"), 22u);

  Config user_config;
  ASSERT_TRUE(user_config.LoadFromFile(path(user / "user.yaml")));
  EXPECT_EQ(user_config["var"]["last_build_time"].ToInt(), 1234);
}
#endif
