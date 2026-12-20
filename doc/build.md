# Building librime with Xmake

`xmake.lua` is the native build description for librime, its command-line tools
and tests. It does not invoke CMake for any first-party target. Third-party
libraries may use their own upstream build systems inside Xmake packages.

## Quick start

Install a released Xmake 3.1 or newer, a C++17 compiler and Git. Then run:

```sh
xmake f -m release
xmake build
xmake test
xmake install -o dist
```

On macOS, managed builds currently use a system Python 3.12.10 with pip,
setuptools and wheel to generate OpenCC dictionary data. Windows and Linux
managed builds provision the Python build tool through Xmake packages.

Targets can also be built individually, for example `xmake build rime` or
`xmake build rime_api_console`. A debug build starts with
`xmake f -m debug`.

## Dependencies

`--deps=managed` is the default. Versions are fixed in
[`xmake/packages.lua`](../xmake/packages.lua); packages are built for the active
toolchain and mode and kept in Xmake's package cache. Nothing is installed into
the source tree. Set `XMAKE_GLOBALDIR` to place that cache elsewhere.

For distributors and developers using an existing SDK, configure:

```sh
xmake f --deps=system --dep_prefix=/path/to/prefix
```

The prefix must contain `include/` and `lib/` with Boost, LevelDB, marisa-trie,
OpenCC, yaml-cpp, utfcpp and, when tests are enabled, GoogleTest. Set
`BOOST_ROOT` when Boost is installed separately. On Windows with MSVC the
system libraries must use the matching dynamic runtime. `managed` mode selects
the static MSVC runtime (`/MT`, or `/MTd` for Debug) for all packages and Rime
targets. The two dependency modes are never mixed implicitly.

Managed builds use OpenCC 1.4.2, matching the CMake submodule. The recipe builds
the library and dictionaries together from the pinned upstream source release.

OpenCC dictionaries are runtime data, not header dependencies. In `system`
mode pass their directory explicitly when running tests, for example
`--opencc_dict_dir=/path/to/share/opencc`.

## Options

| Option | Default | Meaning |
| --- | --- | --- |
| `--library=shared\|static` | `shared` | Library artifact. Tools and tests require the shared library. |
| `--deps=managed\|system` | `managed` | Where third-party libraries come from. |
| `--tests=y\|n` | `y` | Build and register the GoogleTest executable. |
| `--tools=y\|n` | `y` | Build the command-line tools. |
| `--logging=y\|n`, `--log_stderr=y\|n` | `y`, `n` | Logging facade and stderr mirroring. |
| `--threading=y\|n` | `y` | Deployer threading. |
| `--timestamp=y\|n` | `y` | Timestamp in generated schema artifacts. |
| `--data=y\|n` | `n` | Install `data/preset/*.yaml` when that optional data directory is present. |
| `--private_headers=y\|n` | `n` | Install private plugin headers as well. |
| `--merged_plugins=y\|n` | `n` | Compile pinned Lua, Octagram and Predict sources under `plugins/` into `rime`; used for the Windows MSVC bundles. |
| `--modular_plugins=y\|n` | `n` | Build Lua, Octagram and Predict as separate plugin libraries under `lib/rime-plugins`; used for macOS releases. |
| `--asan=y\|n` | `n` | AddressSanitizer for first-party GCC/Clang targets on Unix. |
| `--rime_data_dir=NAME`, `--rime_plugins_dir=NAME` | `rime-data`, `rime-plugins` | Runtime directory names compiled into the library and metadata. |

There is no environment-variable compatibility layer for the old CMake and
batch options. In particular `BUILD_STATIC` (static dependencies) and
`BUILD_SHARED_LIBS` (library kind) are separate choices here.

For Windows MSVC bundles, CI materializes the plugin sources with
`action-install-plugins-windows.bat` and then checks out fixed revisions:
librime-lua `e4f42df4b6fe12c448926cf6d0a46fe594d92d9f`, its Lua 5.4.9
thirdparty tree `9e5bb71db1544913f8005dadc3df8439c00d08b7`,
librime-octagram `57d18b9f58e5284bd891d559f6bdd16cf60341e9`, and
librime-predict `920bd41ebf6f9bf6855d14fbe80212e54e749791`.

## Output and installation

Build-tree products are under `build/`: the shared library is in
`build/<platform>/<arch>/<mode>/`, tools and their minimal data are in
`build/bin/`, and the test executable and test YAML files are in `build/test/`.
No generated configuration header is written below `src/`.

`xmake install -o PREFIX` installs public C headers, the import/static library,
the MSVC/Clang DLL, import library and PDB in `lib/`, the public tools in `bin/`,
preset data when present and enabled, `rime.pc` on non-MSVC toolchains, and the
modern `Rime::Rime` imported target and legacy variables under
`share/cmake/rime/`. The installed MSVC layout
keeps `rime.dll` in `lib/` for compatibility with existing SDK consumers.
`rime.pc` derives its prefix from `${pcfiledir}` so staged SDKs are
relocatable, and its `Libs.private` records dependency link flags for static
consumers. MinGW keeps `librime.dll` beside its tools and CI bundles the
UCRT64 runtime and third-party DLLs there as well. The MSVC/Clang CI bundles a
separate `rime-deps` archive with installed headers, libraries, tools and
OpenCC data. Tests and the extra console or benchmark executables are not
installed.

## Migration status

This branch is being migrated incrementally. The native Xmake graph currently
covers the monolithic shared or static `rime` library, its tools and
`rime_test`. The following work is required before the legacy entry points can
be removed:

- Extend the verified hosted matrix. The blocking
  [Xmake CI](../.github/workflows/xmake-ci.yml), organized into reusable
  per-OS workflows like the legacy pipeline, now builds, links and
  runs the tests and installs the SDK with managed dependencies on Linux
  x64/arm64 with GCC and Clang, macOS arm64, Windows x64/x86/arm64 with
  MSVC, Windows x64/arm64 Clang, and Windows MinGW UCRT64. Windows x64 Clang
  also passes after the workflow installs a checksum-pinned LLVM 22.1.8,
  since the hosted image's LLVM 20 is rejected by its Visual Studio 2026 STL.
  Linux x64 GCC Debug and Linux x64 Clang AddressSanitizer Debug are also
  gated. macOS universal artifacts, Windows Debug, the remaining sanitizer
  combinations and release packaging still need equivalent lanes. The
  system-dependency mode has been exercised locally on Windows x64 MSVC and
  in the hosted MinGW lane.
- Add the native plugin declaration/SDK described in the migration plan and
  port the external plugins used by releases. Until then the CMake build stays
  authoritative for plugin bundles outside Windows. The old top-level `plugins` variables are
  not read by Xmake. Windows MSVC, Clang and MinGW now compile pinned Lua,
  Octagram and Predict sources into librime; the merged-plugin switch is not
  a general external plugin SDK. A Windows probe that linked the sample as a separate DLL
  against `rime.dll` failed on unexported private C++ symbols such as
  `rime::UniqueTranslation`; the plugin boundary needs an explicit exported
  interface rather than a mechanical translation of the CMake object-library
  rule.
- Add separate `rime-dict`/`rime-gears`/`rime-levers` products and the sample
  plugin, then switch CI, Docker and release packaging. They still use the
  legacy build on this branch.
- Export transitive static-link requirements through the installed CMake
  package metadata. `rime.pc` now records dependency flags in `Libs.private`
  for `pkg-config --static`, but the legacy CMake lookup module does not yet
  export an imported static target with the same requirements.
- Make the test gate deterministic on local Windows. The hosted Windows lane
  passed, but local full-suite runs intermittently failed one `CacheDbTest`
  case with LevelDB reporting that it could not replace
  `cache_db_test.userdb.ref/000002.dbtmp`. The failing case passes when rerun
  in isolation; the file-replacement race or environment interaction still
  needs triage.

Pure consumer-side CMake files such as `cmake/RimeConfig.cmake` are metadata,
not a second build system. They remain installed and usable with CMake
projects consuming an installed librime.
