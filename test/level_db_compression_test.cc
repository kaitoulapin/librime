// Copyright RIME Developers
// Distributed under the BSD License

#include <filesystem>
#include <memory>
#include <string>

#include <gtest/gtest.h>
#include <leveldb/db.h>
#include <rime/dict/level_db.h>

namespace rime {
namespace {

class LevelDbCompressionTest : public ::testing::Test {
 protected:
  void SetUp() override {
    directory_ = std::filesystem::current_path() / "rime-leveldb-snappy-test";
    created_ = std::filesystem::create_directory(directory_);
    ASSERT_TRUE(created_);
  }

  void TearDown() override {
    if (created_) {
      std::error_code error;
      std::filesystem::remove_all(directory_, error);
      EXPECT_FALSE(error);
    }
  }

  std::filesystem::path directory_;
  bool created_ = false;
};

TEST_F(LevelDbCompressionTest, ReadsCompactedSnappyTablesThroughCacheDb) {
  constexpr int records = 1500;
  const std::string value(512, 'a');
  const auto database = directory_ / "synthetic.userdb";
  {
    leveldb::Options options;
    options.create_if_missing = true;
    options.compression = leveldb::kSnappyCompression;
    options.write_buffer_size = 64 * 1024;
    leveldb::DB* raw = nullptr;
    auto status = leveldb::DB::Open(options, database.string(), &raw);
    std::unique_ptr<leveldb::DB> db(raw);
    ASSERT_TRUE(status.ok()) << status.ToString();
    for (int i = 0; i < records; ++i) {
      status = db->Put(leveldb::WriteOptions(),
                       "synthetic-" + std::to_string(i), value);
      ASSERT_TRUE(status.ok()) << status.ToString();
    }
    db->CompactRange(nullptr, nullptr);
  }

  // A write/read round trip alone succeeds even with Snappy compiled out.
  // Verify that actual SST tables contain compressed data, not merely
  // uncompressed fallback blocks.
  std::uintmax_t table_bytes = 0;
  for (const auto& file : std::filesystem::directory_iterator(database)) {
    if (file.path().extension() == ".ldb" ||
        file.path().extension() == ".sst") {
      table_bytes += file.file_size();
    }
  }
  ASSERT_GT(table_bytes, 0u);
  ASSERT_LT(table_bytes, records * value.size() / 2)
      << "LevelDB silently disabled Snappy compression";

  CachedLevelDb db(path{database.string()}, "snappy_regression");
  ASSERT_TRUE(db.OpenReadOnly());
  auto accessor = db.Query("synthetic-");
  ASSERT_NE(accessor, nullptr);
  string key, actual;
  int read = 0;
  while (accessor->GetNextRecord(&key, &actual)) {
    ASSERT_EQ(actual, value);
    ++read;
  }
  EXPECT_FALSE(accessor->failed());
  EXPECT_EQ(read, records);
  accessor.reset();
  EXPECT_TRUE(db.Close());
}

}  // namespace
}  // namespace rime
