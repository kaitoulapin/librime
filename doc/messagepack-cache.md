# Experimental compiled configuration cache

This is an experimental compiled-cache format, not a replacement for the Rime
YAML configuration language. Rabbit builds retain YAML by default; opt in to
MessagePack with `--messagepack_cache=y`.

    xmake f -p windows -a x64 -m release --toolchain=msvc --messagepack_cache=y --merged_plugins=y --tests=y -y
    xmake build rime_test
    cargo test --locked --manifest-path src-rs/config-cache/Cargo.toml
    xmake test

Install the Rust toolchain and the standard library target matching the C++
toolchain. The opt-in cache passed Commit CI #141 on MSVC, clang-cl, MinGW
UCRT, Linux, macOS (Universal package), FreeBSD and Docker. Android builds
require the matching Rust Android target and NDK.
Windows MSVC debug builds using MTd must leave the cache disabled until the
debug CRT combination is supported. The default `--messagepack_cache=n` retains
the YAML cache implementation and does not build or require Rust.

## Format and ownership

- Source and editable configuration remain YAML, including patch/include
  directives. The ordinary compilation pipeline still uses yaml-cpp.
- In the default staging location, compiled configurations are stored as
  `build/<id>.schema.bin` for schemas and `build/<id>.config.bin` for other
  compiled configurations, alongside the existing dictionary `.table.bin`,
  `.prism.bin`, and `.reverse.bin` files. The explicit type suffix avoids
  collisions. An explicitly supplied staging directory is honored. Existing
  compiled YAML files are not modified or removed; the binary readiness marker
  `.rabbit-cache-ready` is separate from the YAML deployment timestamp in
  user.yaml. Earlier experimental `rabbit-build/` and `.rimec` caches are
  ignored and rebuilt as needed from YAML sources, not deleted.
  Dictionary files are shared; a switch between formats can rebuild spelling
  (prism) indexes because their checksum includes the compiled schema bytes.
- A versioned header stores magic bytes, little-endian payload length and
  CRC-32. The body is MessagePack with byte-string scalar values and map keys,
  arrays and maps. Scalars are never interpreted as numeric or boolean MP types.
  The C++ projection omits null children as the original YAML emitter does.
  Multiline scalars use a legacy in-memory YAML round trip before encoding to
  retain its block-scalar clipping and line-break behavior (the MessagePack
  compiler does not emit compiled YAML).
- Rust uses bounded decoding, checks lengths, nesting and trailing data,
  validates the checksum and atomically replaces the cache via a temporary file.
  CRC-32 detects accidental corruption; it is not an authentication mechanism.
- The existing logical resource names, public C API, configuration API and
  dictionary formats remain unchanged. A Rust static library and generated CXX
  bridge are internal to librime.
  The Rust crate lives under `src-rs/config-cache`; `model.rs`, `codec.rs`
  and `storage.rs` are safe Rust independent of CXX. Only `ffi.rs` owns
  the wire conversion and CXX bridge. Encoding borrows scalar buffers, and
  decoding moves owned buffers directly into the destination vector.

## Validation and limitations

The native timestamp tests exercise source preservation, patch changes,
same-second invalidation, unchanged-cache reuse, malformed-cache recovery,
and the independent maintenance marker. Rust tests exercise codec round trips,
raw byte preservation, truncated/corrupt payloads and invalid node sequences.

Before enabling this in a client, inspect any direct accesses to
build/*.yaml or hard-coded dictionary paths in third-party plugins.
The Rabbit frontend preview, its deployment snapshot and frontend cache
existence checks must still be adapted to use the existing configuration API
or the actual staging directory. This experiment does not modify a frontend
or install a new DLL in the system.

## Local A/B record (2026-12-25)

Base revision: 8ed24e3b1fa1180632d0fe1bb421a3e3f86b3dd5 (Rabbit HEAD).
Both arms were built from the experiment branch with the cache option off/on.
Windows 11 26H2 build 26300.10253, Intel Core Ultra 5 125H, x64 MSVC 2022
14.44.35207, Rust 1.100.1, Release, merged Lua/Octagram/Predict plugins.
Each arm used independent synthetic user directories and the same packaged
input resources. No installed IME or actual user profile was modified.

| Measurement | YAML | MessagePack |
| --- | ---: | ---: |
| Luna Pinyin config open/read/close, median | 5.396 ms | 0.774 ms |
| Rime Ice config open/read/close, median | 5.962 ms | 0.870 ms |
| Luna Pinyin warm deploy, median | 80.135 ms | 51.543 ms |
| Rime Ice warm deploy, median | 1,257.568 ms | 1,012.509 ms |
| Luna Pinyin compiled config bytes (3 files) | 55,695 | 40,854 |
| Rime Ice compiled config bytes (12 files) | 501,739 | 363,108 |
| DLL bytes | 3,947,008 | 4,151,296 |
| Exported symbols | 893 | 893 |

Config opens were tested over three alternating rounds of 400 operations per
arm. Warm deployment medians used three alternating runs. Extended replay
used 2,590 keys per scheme/arm including editing, paging, punctuation, ascii
mode and full-shape toggles, and compared candidate text/comments/order,
preedit, selection/cursor, commit, and public config snapshots. Result
hashes matched for both schemes; commits were 375 and 377 per arm,
respectively. Synchronized user dictionary records also matched (35 and 32).
The ordinary packaged Origin dataset reported missing quick5 in both arms;
the isolated A/B enabled only luna_pinyin with six candidates in a custom
patch, without modifying the shared data. Ice emitted the same pre-existing
OpenCC schema warning in both arms.

One cold deployment sample per scheme was effectively comparable
(Luna Pinyin 2.975 s vs 2.892 s, Ice 13.840 s vs 13.417 s).
The input keystroke path does not decode the cache per key; these samples
do not establish a hot-path speedup. Dictionary compilation and synchronization
are still distinct operations.

Native tests: 279/279 with the option off, 281/281 with it on (one existing
disabled test in each). Rust: 4/4; fmt, Clippy, and the C++ lint passed.
The complete PE export name sets matched. Automatic first build, unchanged
skip, damaged default recovery, missing schema recovery and return to the YAML
build were verified with independently copied test data.
