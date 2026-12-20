-- OpenCC's build-time fallback: only an interpreter, without pip or PGO.
package("rime-python")
    set_kind("binary")
    set_homepage("https://www.python.org/")
    set_description("Host Python interpreter for generating OpenCC dictionaries")
    set_license("Python-2.0")
    add_urls("https://www.python.org/ftp/python/$(version)/Python-$(version).tgz")
    add_versions("3.14.3", "d7fe130d0501ae047ca318fa92aa642603ab6f217901015a1df6ce650d5470cd")

    on_install("@linux", "@macosx", "@bsd", function (package)
        import("package.tools.autoconf").install(package, {
            "--disable-optimizations",
            "--with-ensurepip=no",
        })
    end)

    on_test(function (package)
        os.vrunv(package:installdir("bin", "python3"), {
            "-c", "import argparse, csv, json, pathlib, re",
        })
    end)
package_end()
