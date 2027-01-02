#!/usr/bin/env bash
set -euo pipefail
arch="${2:-$(uname -m)}"
cache="${3:-y}"

archive=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
compiler_source=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/smoke-macos-package.c
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
cd "$scratch"
zstd -qdc "$archive" | tar -xf -
sdk="$scratch/dist"

# Check the actual ABI install name on this slice, not only the filenames.
rime_lib="$sdk/lib/librime.dylib"
soname='@rpath/librime.1.dylib'
test "$(readlink "$rime_lib")" = librime.1.dylib
versioned=$(readlink "$sdk/lib/librime.1.dylib")
case "$versioned" in
  librime.1.*.dylib) test -f "$sdk/lib/$versioned" ;;
  *) echo "Invalid versioned rime dylib: $versioned" >&2; exit 1 ;;
esac
xcrun otool -arch "$arch" -D "$rime_lib" | grep -Fx "$soname"
xcrun otool -arch "$arch" -L "$rime_lib" | grep -F "$soname (compatibility version 1.0.0,"
for dependent in "$sdk"/bin/rime_* "$sdk"/lib/rime-plugins/*.dylib; do
  xcrun otool -arch "$arch" -L "$dependent" | grep -F "$soname ("
done

# A unique config and dictionary names prevent OpenCC from silently using an
# installed copy or the Xmake package cache if the archive is incomplete.
python3 - "$sdk/share/opencc" <<'PY'
import json
from pathlib import Path
import shutil
import sys

root = Path(sys.argv[1])

def dict_files(node):
    if isinstance(node, dict):
        if isinstance(node.get("file"), str):
            yield node
        for value in node.values():
            yield from dict_files(value)
    elif isinstance(node, list):
        for value in node:
            yield from dict_files(value)

for name in ("t2s.json", "s2hkp.json", "hk2sp.json"):
    config = json.loads((root / name).read_text(encoding="utf-8"))
    for entry in dict_files(config):
        if not (root / entry["file"]).is_file():
            raise SystemExit(f"{name}: missing packaged dictionary {entry['file']}")
    if name == "t2s.json":
        for entry in dict_files(config):
            src = root / entry["file"]
            dst = src.with_name("package-smoke-" + src.name)
            shutil.copyfile(src, dst)
            entry["file"] = str(dst.relative_to(root))
        (root / "package-smoke.json").write_text(json.dumps(config), encoding="utf-8")
PY

mkdir -p user
cat > user/default.yaml <<'YAML'
schema_list:
  - schema: package_smoke
YAML
cat > user/package_smoke.schema.yaml <<'YAML'
schema:
  schema_id: package_smoke
  name: Package smoke test
speller:
  alphabet: abc
engine:
  segmentors: [abc_segmentor, fallback_segmentor]
  translators: [lua_translator@package_smoke_translator]
  filters: [simplifier]
simplifier:
  opencc_config: package-smoke.json
YAML
cat > user/rime.lua <<'LUA'
function package_smoke_translator(input, seg)
  if input == "a" then
    yield(Candidate("smoke", seg.start, seg._end, "電話號碼", ""))
  end
end
LUA

unset DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH DYLD_INSERT_LIBRARIES
/usr/bin/arch "-$arch" "$sdk/bin/rime_deployer" > deployer-usage.txt
grep -q '^Usage:' deployer-usage.txt
# Exercise the packaged deployer instead of assuming a YAML cache layout.
/usr/bin/arch "-$arch" "$sdk/bin/rime_deployer" --build \
  "$scratch/user" "$sdk/share" "$scratch/user/build"
case "$cache" in
  y)
    test -s user/build/default.config.bin
    test -s user/build/package_smoke.schema.bin
    test ! -e user/build/default.yaml
    test ! -e user/build/package_smoke.schema.yaml
    ;;
  n)
    test -s user/build/default.yaml
    test -s user/build/package_smoke.schema.yaml
    test ! -e user/build/default.config.bin
    test ! -e user/build/package_smoke.schema.bin
    ;;
  *) echo "Unknown MessagePack cache mode: $cache" >&2; exit 2 ;;
esac
xcrun clang -arch "$arch" -Wall -Wextra -Werror "$compiler_source" \
  -I"$sdk/include" -L"$sdk/lib" -lrime -Wl,-rpath,@loader_path/dist/lib \
  -o package-smoke
/usr/bin/arch "-$arch" ./package-smoke "$scratch/user" "$sdk/share"
