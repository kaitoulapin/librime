#!/usr/bin/env python3
"""Fail before publishing if any expected Xmake archive is missing or misplaced."""

import sys
from pathlib import Path


def expected_archives(version):
    assets = {}
    for compiler, arches in (("msvc", ("x64", "x86", "arm64")),
                             ("clang", ("x64", "arm64"))):
        for arch in arches:
            target = f"Windows-{compiler}-{arch}"
            assets[f"artifact-{target}"] = {
                f"rime-{version}-{target}.7z",
                f"rime-deps-{version}-{target}.7z",
            }
    assets["artifact-Windows-mingw-x64"] = {
        f"rime-{version}-Windows-mingw-x64.tar.bz2",
    }
    assets["artifact-macOS-universal"] = {
        f"rime-{version}-macOS-universal.tar.zst",
    }
    return {f"{producer}/{archive}" for producer, names in assets.items()
            for archive in names}


def main(root, version):
    expected = expected_archives(version)
    actual = {p.relative_to(root).as_posix() for p in root.rglob("*") if p.is_file()}
    missing = expected - actual
    unexpected = actual - expected
    empty = {name for name in actual & expected if (root / name).stat().st_size == 0}
    for label, names in (("Missing", missing), ("Unexpected", unexpected),
                         ("Empty", empty)):
        for name in sorted(names):
            print(f"{label}: {name}", file=sys.stderr)
    if missing or unexpected or empty:
        return 1
    print(f"Validated {len(expected)} archives:")
    for name in sorted(expected):
        print(f"  {name}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(f"Usage: {sys.argv[0]} ARTIFACT_DIR VERSION")
    sys.exit(main(Path(sys.argv[1]), sys.argv[2]))
