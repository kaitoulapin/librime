rule("rime.install_layout")
    on_load(function (target)
        local paths = import("install.paths", {rootdir = path.join(os.projectdir(), "xmake")})
        local layout = paths.layout()
        target:set("prefixdir", ".", {
            bindir = layout.bindir, libdir = layout.libdir, includedir = layout.includedir
        })
    end)
    before_install(function (target)
        local paths = import("install.paths", {rootdir = path.join(os.projectdir(), "xmake")})
        local layout = paths.layout()
        for _, name in ipairs({"bindir", "libdir", "includedir"}) do
            local actual = (name == "bindir" and target:bindir()) or
                (name == "libdir" and target:libdir()) or target:includedir()
            assert(path.absolute(actual) == path.absolute(target:installdir(layout[name])),
                "Install layout differs from the compiled layout; set --install_" .. name .. " with xmake f and rebuild")
        end
    end)
rule_end()

rule("rime.installed_tool_rpath")
    on_config(function (target)
        if target:is_plat("linux", "bsd") and is_config("library", "shared") then
            local paths = import("install.paths", {rootdir = path.join(os.projectdir(), "xmake")})
            local layout = paths.layout()
            target:add("rpathdirs", paths.rpath("$ORIGIN", layout.bindir, layout.libdir))
        end
    end)
rule_end()

rule("rime.install_manifest")
    after_uninstall(function (target)
        local install = import("install.owned-files", {rootdir = path.join(os.projectdir(), "xmake")})
        install.uninstall(target)
    end)
rule_end()
