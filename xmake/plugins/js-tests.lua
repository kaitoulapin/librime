local merged, modular, selected, _, add_plugin_sources = rime_plugin_configuration()
if is_config("library", "shared") and has_config("tests") and (merged or modular)
    and table.contains(selected, "js") then
    target("rime-js-test")
        set_kind("binary")
        add_rules("rime.policy", "rime.plugin_sources")
        rime_add_runtime_deps()
        add_plugin_sources("js", false)
        if modular then
            -- Match the installed loader layout when testing the build tree.
            add_deps("rime-js", {inherit = false})
            after_build(function (target)
                local directory = path.join(target:dep("rime"):targetdir(),
                                            get_config("rime_plugins_dir"))
                os.mkdir(directory)
                os.cp(target:dep("rime-js"):targetfile(), directory)
            end)
        end
        add_defines("RIME_IMPORTS")
        set_targetdir("$(builddir)/test")
        if is_config("deps", "managed") then
            add_packages("gtest", "opencc")
        else
            add_links("gtest")
        end
        if is_plat("windows") then
            add_cxflags("/utf-8", {tools = {"cl", "clang_cl"}})
            add_ldflags("/STACK:8388608", {tools = {"link", "lld-link"}})
        elseif is_plat("mingw") then
            add_ldflags("-Wl,--stack,8388608")
        end
        on_load(function (target)
            local projectdir = os.projectdir()
            local sources = import("plugins.checkout", {rootdir = path.join(projectdir, "xmake")})
            local root = sources.prepare(projectdir, "js", sources.specification(projectdir, "js"))
            target:add("files", path.join(root, "test/*_test.cc"), path.join(root, "test/gear_test_main.cc"))
            target:add("defines", 'RIME_JS_SAMPLE_DIR="' .. path.unix(path.join(root, "sample")) .. '"')
        end)
        on_config(function (target)
            local dict_dir = get_config("opencc_dict_dir")
            if not dict_dir or dict_dir == "" then
                local pkg = target:pkg("opencc")
                if pkg then
                    dict_dir = path.join(pkg:installdir(), "share/opencc")
                end
            end
            if dict_dir and dict_dir ~= "" then
                target:add("defines", 'RIME_JS_OPENCC_DICT_DIR="' .. path.unix(dict_dir) .. '"')
            end
        end)
        after_install(function (target)
            os.tryrm(path.join(target:bindir(), target:filename()))
            os.tryrm(path.join(target:bindir(), "rime-js-test.pdb"))
        end)
        add_tests("rime-js", {rundir = "$(builddir)/test"})
    target_end()
end
