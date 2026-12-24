#ifndef RIME_FS_H_
#define RIME_FS_H_

#include <chrono>
#include <filesystem>
#include <string>

namespace rime {
namespace filesystem {

// Configuration build metadata is local to its filesystem. Preserve its native
// clock ticks without converting to Unix seconds or overflowing a nanosecond
// count (e.g. Windows uses a different epoch). The prefix invalidates old
// integer-second metadata once, and the period distinguishes clock formats.
inline constexpr char kMissingFileTimestamp[] = "missing";

inline std::string file_timestamp(std::filesystem::file_time_type time) {
  using period = std::filesystem::file_time_type::duration::period;
  return "file-time-v1:" + std::to_string(period::num) + "/" +
         std::to_string(period::den) + ":" +
         std::to_string(time.time_since_epoch().count());
}

template <typename TP>
inline std::time_t to_time_t(TP tp) {
  using namespace std::chrono;
  auto sctp = time_point_cast<system_clock::duration>(tp - TP::clock::now() +
                                                      system_clock::now());
  return system_clock::to_time_t(sctp);
}

}  // namespace filesystem
}  // namespace rime

#endif  // RIME_FS_H_