// Copyright RIME Developers
// Distributed under the BSD License

#include <filesystem>
#include <fstream>
#include <iterator>

#include <gtest/gtest.h>
#include <rime/dict/level_db_env.h>

#ifdef _WIN32
namespace {

class RimeLevelDbEnvTest : public ::testing::Test {
 protected:
  void SetUp() override {
    directory_ =
        std::filesystem::current_path() /
        ("rime-level-db-env-" + std::to_string(::GetCurrentProcessId()));
    created_ = std::filesystem::create_directory(directory_);
    ASSERT_TRUE(created_);
    source_ = directory_ / "000002.dbtmp";
    target_ = directory_ / "CURRENT";
    std::ofstream(source_) << "MANIFEST-000002";
    std::ofstream(target_) << "MANIFEST-000001";
  }

  void TearDown() override {
    if (created_) {
      std::error_code error;
      std::filesystem::remove_all(directory_, error);
      EXPECT_FALSE(error);
    }
  }

  static std::string Read(const std::filesystem::path& path) {
    std::ifstream file(path, std::ios::binary);
    return {std::istreambuf_iterator<char>(file), {}};
  }

  auto Rename() {
    return rime::LevelDbEnv()->RenameFile(source_.string(), target_.string());
  }

  bool created_ = false;
  std::filesystem::path directory_;
  std::filesystem::path source_;
  std::filesystem::path target_;
};

TEST_F(RimeLevelDbEnvTest, ReplaceExistingAndMoveToAbsentTarget) {
  ASSERT_TRUE(Rename().ok());
  EXPECT_EQ("MANIFEST-000002", Read(target_));
  EXPECT_FALSE(std::filesystem::exists(source_));

  ASSERT_TRUE(
      rime::LevelDbEnv()->RenameFile(target_.string(), source_.string()).ok());
  EXPECT_EQ("MANIFEST-000002", Read(source_));
  EXPECT_FALSE(std::filesystem::exists(target_));
}

TEST_F(RimeLevelDbEnvTest, ReplaceWithDeleteSharedReader) {
  const HANDLE file =
      ::CreateFileW(target_.c_str(), GENERIC_READ,
                    FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                    nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  ASSERT_NE(INVALID_HANDLE_VALUE, file);
  const rime::detail::ScopedFileHandle handle(file, &::CloseHandle);
  ASSERT_TRUE(Rename().ok());
  EXPECT_EQ("MANIFEST-000002", Read(target_));
  EXPECT_FALSE(std::filesystem::exists(source_));

  std::string original(15, '\0');
  DWORD read = 0;
  ASSERT_TRUE(::ReadFile(handle.get(), original.data(),
                         static_cast<DWORD>(original.size()), &read, nullptr));
  original.resize(read);
  EXPECT_EQ("MANIFEST-000001", original);
}

TEST_F(RimeLevelDbEnvTest, RetainsBothFilesWhenReplacementIsDenied) {
  const HANDLE file = ::CreateFileW(
      target_.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
      nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  ASSERT_NE(INVALID_HANDLE_VALUE, file);
  {
    const rime::detail::ScopedFileHandle handle(file, &::CloseHandle);
    EXPECT_FALSE(Rename().ok());
    EXPECT_EQ("MANIFEST-000001", Read(target_));
    EXPECT_EQ("MANIFEST-000002", Read(source_));
  }
  ASSERT_TRUE(Rename().ok());
  EXPECT_EQ("MANIFEST-000002", Read(target_));
}

TEST_F(RimeLevelDbEnvTest, ReplaceWithDeleteSharedSourceReader) {
  const HANDLE file =
      ::CreateFileW(source_.c_str(), GENERIC_READ,
                    FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                    nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  ASSERT_NE(INVALID_HANDLE_VALUE, file);
  const rime::detail::ScopedFileHandle handle(file, &::CloseHandle);
  ASSERT_TRUE(Rename().ok());
  EXPECT_EQ("MANIFEST-000002", Read(target_));
  EXPECT_FALSE(std::filesystem::exists(source_));
}

}  // namespace
#endif
