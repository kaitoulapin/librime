// Copyright RIME Developers
// Distributed under the BSD License

#ifndef RIME_DICT_LEVEL_DB_ENV_H_
#define RIME_DICT_LEVEL_DB_ENV_H_

#include <leveldb/env.h>

#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <chrono>
#include <cstddef>
#include <cstring>
#include <limits>
#include <memory>
#include <new>
#include <string>
#include <system_error>
#include <thread>
#endif

namespace rime {

#ifdef _WIN32
namespace detail {

using ScopedFileHandle = std::unique_ptr<void, decltype(&::CloseHandle)>;

// Use the same Windows code page as the rest of LevelDB's ANSI file API.
// The handle-based rename requires an absolute UTF-16 destination path.
inline DWORD AbsoluteRenamePath(const std::string& path, std::wstring* result) {
  const int count =
      ::MultiByteToWideChar(CP_ACP, 0, path.c_str(), -1, nullptr, 0);
  if (!count)
    return ::GetLastError();
  std::wstring wide(count, L'\0');
  if (!::MultiByteToWideChar(CP_ACP, 0, path.c_str(), -1, wide.data(), count))
    return ::GetLastError();
  const DWORD length = ::GetFullPathNameW(wide.c_str(), 0, nullptr, nullptr);
  if (!length)
    return ::GetLastError();
  result->resize(length);
  const DWORD written =
      ::GetFullPathNameW(wide.c_str(), length, result->data(), nullptr);
  if (!written)
    return ::GetLastError();
  if (written >= length)
    return ERROR_INSUFFICIENT_BUFFER;
  result->resize(written);
  return ERROR_SUCCESS;
}

inline bool RenameUnsupported(DWORD error) {
  return error == ERROR_INVALID_FUNCTION || error == ERROR_NOT_SUPPORTED ||
         error == ERROR_INVALID_PARAMETER ||
         error == ERROR_CALL_NOT_IMPLEMENTED;
}

inline bool RenameRetryable(DWORD error) {
  return error == ERROR_ACCESS_DENIED || error == ERROR_SHARING_VIOLATION ||
         error == ERROR_LOCK_VIOLATION || error == ERROR_USER_MAPPED_FILE;
}

// FileRenameInfoEx replaces the directory entry in one operation, even when
// the old file has open handles that allow deletion. Unlike ReplaceFile,
// there is no separate metadata merge or replacement-file removal step.
inline DWORD RenameOnce(const std::string& from,
                        FILE_RENAME_INFO* info,
                        DWORD size,
                        const std::string& to) {
  const HANDLE file = ::CreateFileA(
      from.c_str(), DELETE,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  if (file == INVALID_HANDLE_VALUE)
    return ::GetLastError();

  DWORD error;
  {
    const ScopedFileHandle handle(file, &::CloseHandle);
    if (::SetFileInformationByHandle(handle.get(), FileRenameInfoEx, info,
                                     size))
      return ERROR_SUCCESS;
    error = ::GetLastError();
  }
  if (!RenameUnsupported(error))
    return error;

  // All LevelDB renames are on the same volume. Do not emulate a replacement
  // by deleting the destination first: it may name the last valid MANIFEST.
  return ::MoveFileExA(from.c_str(), to.c_str(), MOVEFILE_REPLACE_EXISTING)
             ? ERROR_SUCCESS
             : ::GetLastError();
}

class WindowsLevelDbEnv final : public leveldb::EnvWrapper {
 public:
  WindowsLevelDbEnv() : leveldb::EnvWrapper(leveldb::Env::Default()) {}

  leveldb::Status RenameFile(const std::string& from,
                             const std::string& to) override {
    std::wstring destination;
    DWORD error = AbsoluteRenamePath(to, &destination);
    if (error != ERROR_SUCCESS)
      return Failure(from, error);

    const auto filename_size = destination.size() * sizeof(wchar_t);
    constexpr auto prefix = offsetof(FILE_RENAME_INFO, FileName);
    if (filename_size >
        (std::numeric_limits<DWORD>::max)() - prefix - sizeof(wchar_t))
      return Failure(from, ERROR_FILENAME_EXCED_RANGE);
    const auto size =
        static_cast<DWORD>(prefix + filename_size + sizeof(wchar_t));
    auto buffer = std::make_unique<std::byte[]>(size);
    auto* info = ::new (buffer.get()) FILE_RENAME_INFO{};
    info->Flags =
        FILE_RENAME_FLAG_REPLACE_IF_EXISTS | FILE_RENAME_FLAG_POSIX_SEMANTICS;
    info->FileNameLength = static_cast<DWORD>(filename_size);
    std::memcpy(buffer.get() + prefix, destination.c_str(),
                filename_size + sizeof(wchar_t));

    // Retry only errors which may represent short-lived file sharing conflicts.
    // Never repair, remove or modify database files in response to these
    // errors.
    constexpr int kMaxRetries = 7;
    auto delay = std::chrono::milliseconds(1);
    for (int retry = 0;; ++retry) {
      error = RenameOnce(from, info, size, to);
      if (error == ERROR_SUCCESS)
        return leveldb::Status::OK();
      if (!RenameRetryable(error) || retry == kMaxRetries)
        return Failure(from, error);
      std::this_thread::sleep_for(delay);
      delay *= 2;
    }
  }

 private:
  static leveldb::Status Failure(const std::string& from, DWORD error) {
    return leveldb::Status::IOError(
        from, std::system_category().message(static_cast<int>(error)) +
                  " (Win32 " + std::to_string(error) + ")");
  }
};

}  // namespace detail
#endif

inline leveldb::Env* LevelDbEnv() {
#ifdef _WIN32
  // Like Env::Default(), this non-owning pointer has process lifetime.
  static detail::WindowsLevelDbEnv env;
  return &env;
#else
  return leveldb::Env::Default();
#endif
}

}  // namespace rime

#endif  // RIME_DICT_LEVEL_DB_ENV_H_
