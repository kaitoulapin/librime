function specification()
    return {
        repository = "rime/librime-charcode",
        revision = "55e7f563e999802d41a13ba02657c1be4b2011b4",
        patch = "xmake/patches/charcode-cxx-export.patch",
        includes = {"src"},
        sources = {"src/*.cc"},
    }
end
