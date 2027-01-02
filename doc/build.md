# Building librime with Xmake

`xmake.lua` is the native build description for librime, its command-line tools
and tests. It does not invoke CMake for any first-party target. Third-party
libraries may use their own upstream build systems inside Xmake packages.

Upstream defects fixed by this fork or deferred for later investigation are
tracked in [upstream-defects.md](upstream-defects.md). The user dictionary
restore cleanup fix is applied directly to the engine source.

## Quick start

Install a released Xmake 3.1 or newer, a C++17 compiler and Git. Then run:

```sh
xmake f -m release
xmake build
xmake test
xmake install -o dist
```

Managed OpenCC builds use a native Python 3.8+ interpreter when available.
Otherwise Xmake provisions a host interpreter. Dictionaries are generated
during the build; pip, setuptools and wheel are not required by the recipe.

Targets can also be built individually, for example `xmake build rime` or
`xmake build rime_api_console`. A debug build starts with
`xmake f -m debug`.

## Formatting check

Run `xmake lint` to check first-party C++ sources and headers without editing
them. The task installs a pinned prebuilt clang-format (23.1.8) for the host
on first use and reuses Xmake's package cache. Use `-y` to accept installation
non-interactively. No Python, LLVM compiler installation or configured
librime build is needed for lint. The managed package covers Windows, macOS
and glibc Linux on x64/ARM64; on other hosts or to use system tools, pass
`--clang-format=/path/to/clang-format`.

Use `xmake lint --list-files` to list the inputs without installing tools,
or `xmake lint --fix` to edit the selected files.
Use `xmake tidy` to check first-party translation units. It exports
`compile_commands.json` from the active Xmake configuration to `build-tidy/`.
The pinned clang-tidy wheel (23.1.7) includes the matching driver, resource
headers and clang-apply-replacements. It is installed only when tidy is run.
Xmake uses an available Python 3.10+ for the driver or provisions a host
interpreter if needed. Use `-y` to accept package installation non-interactively.

Use `--prepare` to export the database and validate `.clang-tidy` without
running the driver, `--source=PATH` to check one translation unit, or `--fix`
to apply fix-its. For a Debug analysis, run `xmake f -m debug` first.
The managed tidy build covers x64 Windows and x64/ARM64 macOS and glibc Linux.
On other hosts, or to use an LLVM installation you already have, pass
`--clang-tidy` and `--run-clang-tidy`; with `--fix`, use the matching
`clang-apply-replacements` next to clang-tidy, on PATH, or pass its location
with `--clang-apply-replacements`.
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
system libraries must match the configured CRT. Native Windows defaults to
the static MSVC runtime (`/MT`, or `/MTd` for Debug), including managed packages.
The two dependency modes are never mixed implicitly.

Managed builds use OpenCC 1.4.2, matching the previous CMake baseline. The recipe builds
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
| `--separate_libs=y\|n` | `n` | Build separate Unix shared libraries for dictionary, gears, levers and optional plugins. |
| `--sample=y\|n` | `n` | Build the example library, console and optional sample test. |
| `--private_headers=y\|n` | `n` | Install private plugin headers as well. |
| `--plugins=LIST` | `lua,octagram,predict,js` | Select plugins for either build mode, or use `none`. |
| `--merged_plugins=y\|n` | `n` | Compile selected plugin sources under `plugins/` into `rime`; used for the Windows MSVC bundles. |
| `--modular_plugins=y\|n` | `n` | Build selected plugins as separate libraries under `lib/rime-plugins`; used for macOS releases. |
| `--external_plugins=auto\|on\|off` | `auto` | Load plugins next to Unix shared libraries. Auto enables the loader for non-merged builds, even when no plugins are bundled. |
| `--asan=y\|n` | `n` | AddressSanitizer for first-party GCC/Clang targets on Unix. On Linux it also provides LeakSanitizer. |
| `--ubsan=y\|n` | `n` | UndefinedBehaviorSanitizer for first-party GCC/Clang targets on Unix. Reports fail the test instead of recovering. |
| `--tsan=y\|n` | `n` | ThreadSanitizer for first-party GCC/Clang targets on Unix; use a separate build from ASan/UBSan. |
| `--rime_data_dir=NAME`, `--rime_plugins_dir=NAME` | `rime-data`, `rime-plugins` | Runtime directory names compiled into the library and metadata. |


Managed builds require Snappy 1.2.2 support in LevelDB 1.23. The repository
recipe requires the exact managed Snappy package and builds a C++ link probe
in the same configuration as LevelDB. This avoids optional C-link detection
and multi-configuration try-compile CRT mismatches. Missing or incompatible
compression support fails the build instead of silently disabling it. This keeps
existing compressed user dictionaries readable. The compression regression
test checks actual compacted table size and reads the database through CacheDb.

System dependency mode also requires a Snappy-enabled LevelDB for compressed
user-dictionary compatibility. MSYS2's official LevelDB package explicitly
disables Snappy; the MinGW CI system-dependency job builds pinned LevelDB 1.23
with the distribution's Snappy library in its fresh CI prefix instead of
installing or overwriting the incompatible package.

UBSan's virtual-table checks require a LevelDB built with RTTI. Managed mode
enables RTTI in the same recipe only for UBSan; system mode requires an
RTTI-enabled LevelDB from the configured dependency prefix.

There is no environment-variable compatibility layer for the old CMake and
batch options. In particular `BUILD_STATIC` (static dependencies) and
`BUILD_SHARED_LIBS` (library kind) are separate choices here.

### Split libraries and sample

The default library is still a single `rime`. For a split shared-library
build on Linux, macOS or BSD, use:

```sh
xmake f -c --separate_libs=y
xmake
```

This produces `rime`, `rime-dict`, `rime-gears` and `rime-levers`, plus
`rime-plugins` if a nonempty merged or modular plugin set is selected.
Consumers of the split build should use `Rime::Rime` or `pkg-config rime`
so the companion libraries that register the modules are linked too.
The split layout is not supported on Windows; keep the single `rime.dll`
for Weasel.

The sample is independent of that setting:

```sh
xmake f -c --sample=y
xmake build sample_console
xmake run sample_console
xmake test "sample_test/*"
```

This builds `rime-sample` and `sample_console`, and exposes `sample_test`
when `--tests=y` (default). The console runs in its own build directory with
the sample schema so it does not overwrite the other tools' default data.
The sample is a shared-library-only option.


### Selecting plugins

`--plugins` selects the plugins for either build mode. The default list is
`lua,octagram,predict,js`; without a build mode enabled, the default build is
still core-only. `--plugins=none` explicitly selects no plugins.

On a clean checkout, Xmake fetches only the enabled plugins during
configuration. For example, to build the default plugins and charcode into librime:

```sh
xmake f --plugins=lua,octagram,predict,js,charcode --merged_plugins=y
xmake build rime
```

Xmake, CI and Docker use the repository and commit pins in
[`xmake/plugins/specs/`](../xmake/plugins/specs/), including the
separate Lua 5.4 source tree. Managed checkouts are reused under
`.xmake/rime-plugins/`; changing a pin or a patch creates a new cache entry.
A complete local checkout at `plugins/<name>` takes precedence and is not
updated or patched by Xmake. If it is incomplete, finish it (including Lua's
`thirdparty` tree) or move it aside to use the managed source instead.

Xmake applies the C++ export patch to managed Charcode sources. For a local
Charcode checkout that needs the patch, apply
`xmake/patches/charcode-cxx-export.patch` yourself. Charcode enables Boost.Asio
and Boost.Locale in managed mode. On Android, the managed Charcode build
selects GNU libiconv 1.18 explicitly: both the header and archive come from
the target package. This avoids mixing the NDK's API-28 iconv declarations
with an external archive when targeting older Android versions. Other managed
Boost builds retain the standard package recipe. In system mode, provide the
Asio headers and Boost.Locale for the same toolchain and architecture.

Use `--modular_plugins=y` instead of `--merged_plugins=y` for separate plugin
libraries on Unix. To prefetch without configuring or building, run
`xmake rime_plugin_sources --plugins=lua,predict`.

### JavaScript plugin

JS is included in the default plugin selection when merged or modular plugins
are enabled. For example:

    xmake f --merged_plugins=y -y

To build the previous plugin set without JS, specify
`--plugins=lua,octagram,predict` explicitly.

On Unix a shared-library build may instead use the modular plugin option.
The pinned plugin is WhiredPlanck/librime-js-plugin at b62c825 and the engine
is QuickJS-NG 0.19.0, statically linked with the std/os modules. In system
dependency mode supply the matching qjs library and public headers through
the external dependency prefix. No Node runtime is needed.

The plugin API is independent from Lua. Its scripts are trusted code, not
sandboxed: initialization can evaluate rime.js in the user/shared directory;
std/os expose host operations. Optional RIME_JS_TIMEOUT_MS and
RIME_JS_MEMORY_MB are resource limits, not a security boundary. No example
schemes or scripts are installed by this build integration.

The JS test target exercises the pinned upstream runtime and component tests.

## Registering an additional plugin

This fork does not carry forward the legacy CMake build's automatic
discovery of plugin sources under `plugins/`. A local checkout there
can override the source for a registered plugin, but it does not register
a new one.

1. Add `xmake/plugins/specs/<name>.lua`, using
   [the Predict spec](../xmake/plugins/specs/predict.lua) as an example.
   Set the repository, pinned commit, include directories and source
   patterns; add any plugin-specific build wiring if needed.
2. Add the name to the supported-name registry in
   [`xmake/plugins/selection.lua`](../xmake/plugins/selection.lua).
3. Include it in `--plugins=...` and enable merged or modular plugins.

This is a build-time policy for this fork only. It does not change upstream
librime, the installed CMake SDK, or runtime loading of already-built Unix
plugins when the external loader is enabled.

## Output and installation

To remove an SDK installed by Xmake, run
`xmake uninstall --installdir=PREFIX` from the same checkout and build
configuration. The installer records extra generated/copied SDK files
outside the installation prefix. Uninstall leaves unrelated or modified
extra files alone. An older Xmake installation made before the inventory
existed will not have those extra files recorded.

Build-tree products are under `build/`: the shared library is in
`build/<platform>/<arch>/<mode>/`, tools and their minimal data are in
`build/bin/`, and the test executable and test YAML files are in `build/test/`.
No generated configuration header is written below `src/`.

`xmake install -o PREFIX` installs public C headers, the import/static library,
Windows import libraries and PDBs in `lib/`, and the runtime DLL next to the
tools in `bin/` so they start without modifying PATH. The SDK also installs
preset data when present and enabled, `rime.pc` on non-MSVC toolchains, and
`Rime::Rime` and legacy variables under `share/cmake/rime/`.
`rime.pc` derives its prefix from `${pcfiledir}` so staged SDKs are relocatable.
Managed builds install OpenCC dictionaries under `share/rime-data/opencc`
(or the configured data directory), except macOS, which keeps `share/opencc`.
MinGW keeps `librime.dll` beside its tools and CI bundles the
UCRT64 runtime and third-party DLLs there as well. The MSVC/Clang CI bundles a
separate `rime-deps` archive with installed headers, libraries, tools and
OpenCC data. Tests and the extra console or benchmark executables are not
installed.

For a distributor-specific layout, choose directories at configure time so
the installed tools' relative loader paths and the SDK metadata agree:

```sh
xmake f -m release --install_libdir=lib64 --install_bindir=bin --install_datadir=share --install_includedir=include
xmake build
xmake install -o "$pkgdir/usr"
```

These directories are relative to the install prefix. The staging path passed
to `-o` is not embedded in the SDK. If `install_datadir` is outside CMake's
normal search paths, set `rime_DIR` to its installed `cmake/rime` directory.
Managed OpenCC dictionaries follow the selected data directory; on macOS the
Universal package keeps the established `share/opencc` location.

### Check an installed SDK

With managed dependencies, a static install includes its required archives
under `lib/rime-deps`. Both `Rime::Rime` and `pkg-config rime` supply the
static link order from that install prefix. In system dependency mode, the
SDK continues to refer to the configured system libraries instead of
bundling copies. On MSVC, the static imported target carries the runtime
selected for its archives.

The same small consumer checks both shared and static installs:

```sh
cmake -S test/installed-sdk -B build/sdk-smoke -DCMAKE_PREFIX_PATH=/path/to/rime-install
cmake --build build/sdk-smoke --config Release
ctest --test-dir build/sdk-smoke -C Release --output-on-failure
```

For a Windows shared SDK, put its installed binary directory (by default
`bin`) on PATH for the test process, or put `rime.dll` next to the consumer
executable. CMake finds the import library at configure time, but Windows
still needs to find the DLL at run time.

## Continuous integration and releases

Rabbit releases use signed tags in the form `<upstream-version>.YYYYMMDD`
(e.g. `1.19.2.20270102`, using the release date in Asia/Shanghai).
These tags publish normal GitHub releases, not prereleases. The engine's
`VERSION` and ABI version remain the corresponding upstream version. Existing
`-xbuild.N` release tags and their artifacts are retained for compatibility.

- [Commit CI](../.github/workflows/commit-ci.yml) runs one platform matrix
  for ordinary pushes, pull requests and manual runs: Linux x64/arm64 with
  GCC and Clang, macOS Universal, Windows x64/x86/arm64 with MSVC,
  Windows x64/arm64 with clang-cl, and Windows x64 with MinGW UCRT64.
  Linux x64 GCC Debug, Clang Debug with ASan/LSan/UBSan, GCC
  ReleaseWithDebInfo with TSan, and static/split
  SDK checks also run in this workflow. The MinGW lane verifies the system
  dependency build; it does not gate standalone OpenCC data packaging.
- The Xmake plugin list supports Lua, Octagram, Predict, JS and Charcode out of
  the box. The legacy top-level `RIME_PLUGINS` setting is not read by Xmake;
  [register additional plugins explicitly](#registering-an-additional-plugin).
  On Windows, use merged plugins; the runtime loader hasn't implemented DLL
  lookup and the private C++ interface is not fully exported.
- The Debian 13 Docker build (`docker build -t librime .`) uses Xmake 3.1.3
  with Debian system libraries. It builds all four merged plugins, runs the
  tests, and checks the installed SDK and plugin registration. This build
  image is not a release target.
- Stable drafts and upstream Nightly builds publish the Windows and macOS
  archives from the same Xmake Commit CI run, after the Linux tests and
  release archive inventory pass. Use Commit CI's manual
  `preview_release` input to validate the same archive set without
  publishing. Windows native builds include the separate dependency SDK;
  MinGW uses the `Windows-mingw-x64.tar.bz2` suffix. macOS ships a
  Universal `.tar.zst` with OpenCC runtime data; the old CMake-only
  macOS dependency archive is not published by Xmake.

## Retired build entry points

The old Makefile, top-level CMake project, Windows batch build and Git
submodule bootstrap are no longer part of this fork. Configure with
`xmake f`, then use `xmake build`, `xmake test`, `xmake install` or
`xmake uninstall`. Use `xmake lint` and `xmake tidy` for the old Make lint
targets. A normal Git checkout is sufficient.

This does not remove consumer-side CMake support. The Xmake install still
generates the CMake package and pkg-config files described above, and
`test/installed-sdk` remains a CMake consumer test. The standalone
`cmake/RimeConfig.cmake` is retained as a legacy lookup file; it is not
used to build librime itself. Third-party packages may still use CMake.
