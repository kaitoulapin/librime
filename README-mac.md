# Building librime on macOS

Install Git, Xmake 3.1 or newer, and the Xcode Command Line Tools. From the
root of a normal (non-recursive) checkout on an Apple Silicon Mac:

```sh
xmake f -p macosx -a arm64 --toolchain=clang -m release --modular_plugins=y -y
xmake build
xmake test
xmake install -o dist
```

On an Intel Mac, use `-a x86_64` for a native build. The managed build
fetches dependencies and the selected plugin sources. To build a Universal
package, follow the [macOS CI workflow](.github/workflows/xmake-macos-build.yml):
it builds two slices with separate caches and deployment targets, then merges
and tests the staged SDKs.

See [doc/build.md](doc/build.md) for dependencies, plugin options and the
installed SDK layout.
