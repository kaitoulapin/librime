# A sample Rime plugin module

This directory provides `rime-sample`, a shared library that registers the
`sample` module. The module adds `trivial_translator`, which converts pinyin
to Chinese numbers. The console loads the module and uses the sample schema.

From the librime root:

```sh
xmake f --sample=y
xmake build sample_console
xmake run sample_console
xmake test "sample_test/*"
```

Try entering `yibaiershisanwansiqianlingwushiliu` in the console. The last
command assumes `--tests=y` (the default). The sample needs a shared librime
build but does not require split libraries.

This example is a built-in build target, not an auto-discovered directory
under `plugins/`. To add other source plugins to this fork, see
[registering an additional plugin](../doc/build.md#registering-an-additional-plugin).
