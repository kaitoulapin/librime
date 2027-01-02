function specification()
    return {
        repository = "WhiredPlanck/librime-js-plugin",
        revision = "b62c8252af5bd59c3345ca1f62436cc26cbad468",
        includes = {"src"},
        sources = {"src/*.cc", "src/lib/js/*.cc", "src/bindings/*.cc",
                   "src/compat/*.cc", "src/gear/*.cc"},
    }
end
