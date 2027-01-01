#ifdef RIME_MESSAGEPACK_CACHE
#include <rime/config/compiled_cache.h>
#include <rime/config/config_data.h>
#include <rime/config/config_types.h>
#include <sstream>
#include <stdexcept>
#include "rime-config-cache/src/ffi.rs.h"

namespace rime {
namespace {
constexpr size_t max_depth = 128;
constexpr size_t max_nodes = 2000000;
constexpr size_t max_bytes = 64 * 1024 * 1024;
using cache::Kind;
using cache::Node;
using Nodes = rust::Vec<Node>;

bool present(const an<ConfigItem>& item) {
  return item && item->type() != ConfigItem::kNull;
}

Node scalar(const string& value, bool& multiline) {
  multiline |= value.find_first_of("\r\n") != string::npos;
  if (value.size() > max_bytes)
    throw std::runtime_error("compiled config scalar too large");
  Node node{Kind::Scalar, 0, {}};
  node.bytes.reserve(value.size());
  for (unsigned char byte : value)
    node.bytes.push_back(byte);
  return node;
}

uint32_t checked_count(size_t size) {
  if (size > max_nodes)
    throw std::runtime_error("compiled config collection too large");
  return static_cast<uint32_t>(size);
}

void push(Nodes& nodes, Node node) {
  if (nodes.size() >= max_nodes)
    throw std::runtime_error("compiled config node limit exceeded");
  nodes.push_back(std::move(node));
}

// Match the legacy YAML emitter: null children in maps and sequences are
// omitted.
void flatten(const an<ConfigItem>& item,
             Nodes& nodes,
             size_t depth,
             bool& multiline) {
  if (depth > max_depth)
    throw std::runtime_error("compiled config nesting limit exceeded");
  if (!present(item)) {
    push(nodes, Node{Kind::Null, 0, {}});
  } else if (auto value = As<ConfigValue>(item)) {
    push(nodes, scalar(value->str(), multiline));
  } else if (auto list = As<ConfigList>(item)) {
    size_t count = 0;
    for (const auto& child : *list)
      if (present(child))
        ++count;
    push(nodes, Node{Kind::List, checked_count(count), {}});
    for (const auto& child : *list)
      if (present(child))
        flatten(child, nodes, depth + 1, multiline);
  } else if (auto map = As<ConfigMap>(item)) {
    size_t count = 0;
    for (const auto& entry : *map)
      if (present(entry.second))
        ++count;
    push(nodes, Node{Kind::Map, checked_count(count), {}});
    for (const auto& entry : *map) {
      if (!present(entry.second))
        continue;
      push(nodes, scalar(entry.first, multiline));
      flatten(entry.second, nodes, depth + 1, multiline);
    }
  } else {
    throw std::runtime_error("unknown config item");
  }
}

string bytes(const Node& node) {
  return string(node.bytes.begin(), node.bytes.end());
}

an<ConfigItem> restore(const Nodes& nodes, size_t& cursor, size_t depth) {
  if (depth > max_depth || cursor >= nodes.size())
    throw std::runtime_error("invalid compiled config tree");
  const auto& node = nodes[cursor++];
  switch (node.kind) {
    case Kind::Null:
      return nullptr;
    case Kind::Scalar:
      return New<ConfigValue>(bytes(node));
    case Kind::List: {
      auto list = New<ConfigList>();
      for (uint32_t i = 0; i < node.count; ++i)
        list->Append(restore(nodes, cursor, depth + 1));
      return list;
    }
    case Kind::Map: {
      auto map = New<ConfigMap>();
      for (uint32_t i = 0; i < node.count; ++i) {
        if (cursor >= nodes.size() || nodes[cursor].kind != Kind::Scalar)
          throw std::runtime_error("invalid compiled config map key");
        const auto key = bytes(nodes[cursor++]);
        if (map->HasKey(key))
          throw std::runtime_error("duplicate compiled config key");
        map->Set(key, restore(nodes, cursor, depth + 1));
      }
      return map;
    }
    default:
      throw std::runtime_error("invalid compiled config kind");
  }
}
}  // namespace

bool read_compiled_cache(const path& file, an<ConfigItem>& root) {
  try {
    const auto nodes = cache::read_cache(file.to_utf8_string());
    size_t cursor = 0;
    auto parsed = restore(nodes, cursor, 0);
    if (cursor != nodes.size())
      return false;
    root = std::move(parsed);
    return true;
  } catch (const std::exception& e) {
    LOG(ERROR) << "invalid compiled config " << file << ": " << e.what();
    return false;
  }
}

bool write_compiled_cache(const path& file, const an<ConfigItem>& root) {
  try {
    Nodes nodes;
    bool multiline = false;
    flatten(root, nodes, 0, multiline);
    if (multiline) {
      // yaml-cpp uses literal block scalars in the legacy emitter. Its
      // clipping/line-break semantics depend on the surrounding collection;
      // preserve the exact persisted tree rather than approximating them.
      // This cold-path normalization never writes YAML to disk.
      ConfigData legacy;
      legacy.root = root;
      std::stringstream text;
      if (!legacy.SaveToStream(text) || !legacy.LoadFromStream(text))
        return false;
      nodes = Nodes{};
      flatten(legacy.root, nodes, 0, multiline);
    }
    cache::write_cache(file.to_utf8_string(),
                       rust::Slice<const Node>(nodes.data(), nodes.size()));
    return true;
  } catch (const std::exception& e) {
    LOG(ERROR) << "could not save compiled config " << file << ": " << e.what();
    return false;
  }
}

}  // namespace rime
#endif
