// Internal compiled config format; source and editable YAML stay unchanged.
#ifndef RIME_CONFIG_COMPILED_CACHE_H_
#define RIME_CONFIG_COMPILED_CACHE_H_

#include <rime/common.h>

namespace rime {

class ConfigItem;

inline constexpr const char* compiled_cache_directory() {
#ifdef RIME_MESSAGEPACK_CACHE
  return "rabbit-build";
#else
  return "build";
#endif
}

inline string compiled_cache_filename(string name) {
#ifdef RIME_MESSAGEPACK_CACHE
  if (name.size() >= 5 && name.compare(name.size() - 5, 5, ".yaml") == 0) {
    const bool schema = name.size() >= 12 &&
                        name.compare(name.size() - 12, 12, ".schema.yaml") == 0;
    name.replace(name.size() - 5, 5, schema ? ".bin" : ".config.bin");
  }
#endif
  return name;
}

#ifdef RIME_MESSAGEPACK_CACHE
bool read_compiled_cache(const path& file, an<ConfigItem>& root);
bool write_compiled_cache(const path& file, const an<ConfigItem>& root);
#endif
}  // namespace rime

#endif
