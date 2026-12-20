function rime_define_sample()
    if not has_config("sample") then
        return
    end

    target("rime-sample")
        set_kind("shared")
        add_rules("rime.policy")
        add_deps("rime")
        add_files("sample/src/*.cc")
        add_includedirs("sample/src", {interface = true})
        add_rules("rime.component_library")
        add_values("rime.component_version", "1.0.0")
        add_defines("RIME_IMPORTS", "RIME_SAMPLE_EXPORTS")
        add_defines("RIME_SAMPLE_IMPORTS", {interface = true})
    target_end()

    target("sample_console")
        set_kind("binary")
        add_rules("rime.policy")
        set_targetdir("$(builddir)/sample")
        set_rundir("$(builddir)/sample")
        add_deps("rime-sample")
        rime_add_runtime_deps()
        add_files("sample/tools/sample_console.cc")
        add_defines("RIME_IMPORTS")
        after_build(function (target)
            local config_dir = path.join(os.projectdir(), "sample", "tools")
            os.cp(path.join(config_dir, "default.yaml"), target:targetdir())
            os.cp(path.join(config_dir, "sample.schema.yaml"), target:targetdir())
        end)
        on_install(function () end)
    target_end()

    if has_config("tests") then
        target("sample_test")
            set_kind("binary")
            add_rules("rime.policy")
            set_targetdir("$(builddir)/test")
            add_deps("rime-sample")
            rime_add_runtime_deps()
            add_files("sample/test/*.cc")
            add_defines("RIME_IMPORTS")
            if is_config("deps", "managed") then
                add_packages("gtest")
            else
                local prefix = get_config("dep_prefix")
                if prefix and prefix ~= "" then
                    add_includedirs(path.join(prefix, "include"))
                    add_linkdirs(path.join(prefix, "lib"))
                end
                add_links("gtest")
            end
            on_install(function () end)
            add_tests("sample", {rundir = "$(builddir)/test"})
        target_end()
    end
end
