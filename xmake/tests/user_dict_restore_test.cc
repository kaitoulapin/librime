#include <algorithm>
#include <chrono>
#include <future>
#include <thread>

#include <gtest/gtest.h>

#include <rime/deployer.h>
#include <rime/dict/user_db.h>
#include <rime/lever/user_dict_manager.h>

#ifdef _WIN32
#include <windows.h>
#endif

namespace rime {

TEST(RimeXbuildRestoreTest, CleansTemporaryDatabase) {
  auto* component = UserDb::Require("userdb");
  ASSERT_TRUE(component);
  the<Db> db(component->Create("xbuild_restore_fixture"));
  the<Db> temp(component->Create(".temp"));
  if (db->Exists())
    ASSERT_TRUE(db->Remove());
  if (temp->Exists())
    ASSERT_TRUE(temp->Remove());

  const path snapshot("xbuild_restore_fixture.userdb.txt");
  ASSERT_TRUE(db->Open());
  ASSERT_TRUE(db->Update("code \tword", "c=3 d=0.5 t=1"));
  ASSERT_TRUE(db->Backup(snapshot));
  ASSERT_TRUE(db->Close());
  ASSERT_TRUE(db->Remove());

  ASSERT_TRUE(temp->Open());
  ASSERT_TRUE(temp->Close());
  Deployer deployer;
  deployer.user_data_dir = path(".");
  UserDictManager manager(&deployer);
  UserDictList names;
  manager.GetUserDictList(&names);
  EXPECT_EQ(std::find(names.begin(), names.end(), ".temp"), names.end());

#ifdef _WIN32
  // The Win32 sharing violation is deterministic, and the handle is released
  // during the bounded retry window.
  auto logfile = temp->file_path() / "LOG";
  const HANDLE held = CreateFileW(logfile.c_str(), GENERIC_READ,
                                  FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                                  OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  ASSERT_NE(held, INVALID_HANDLE_VALUE);
  EXPECT_FALSE(manager.Restore(snapshot));
  EXPECT_TRUE(temp->Exists());
  auto release = std::async(std::launch::async, [held]() {
    std::this_thread::sleep_for(std::chrono::milliseconds(180));
    CloseHandle(held);
  });
#endif
  const bool restored = manager.Restore(snapshot);
#ifdef _WIN32
  release.get();
#endif
  EXPECT_TRUE(restored);
  EXPECT_FALSE(temp->Exists());
  ASSERT_TRUE(db->OpenReadOnly());
  string value;
  EXPECT_TRUE(db->Fetch("code \tword", &value));
  EXPECT_EQ(UserDbValue(value).commits, 3);
  EXPECT_TRUE(db->Close());
  EXPECT_TRUE(db->Remove());
  std::filesystem::remove(snapshot);
}

}  // namespace rime
