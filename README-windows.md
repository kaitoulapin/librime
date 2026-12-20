# Building librime on Windows

Install Git, Xmake 3.1 or newer, and the Visual Studio 2022 C++ build
tools with the Windows SDK. From the root of a normal (non-recursive)
checkout, run in PowerShell:

```powershell
xmake f -p windows -a x64 --toolchain=msvc -m release --merged_plugins=y -y
xmake build
xmake test
xmake install -o dist
```

This selects the native MSVC x64 build with the default managed dependencies
and the Lua, Octagram and Predict plugins. Xmake fetches missing dependencies
and plugin sources; you do not need to run a separate dependency installer.
Use `-a x86` or `-a arm64` with the corresponding Visual Studio toolchain
installed. Cross-built ARM64 binaries need a suitable machine to run tests.

For a debug build, reconfigure with `-m debug` instead of `-m release`.
Xmake selects the matching static MSVC runtime automatically.
See [doc/build.md](doc/build.md) for system dependencies, plugin selection,
and the installed SDK layout.
