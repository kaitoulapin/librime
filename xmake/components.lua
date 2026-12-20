-- Runtime companions are separate only when explicitly requested.
function rime_split_libraries()
    local libraries = {}
    if has_config("separate_libs") then
        libraries = {"rime-dict", "rime-gears", "rime-levers"}
        local merged, _, selected, _, _, external = rime_plugin_configuration()
        if external or (merged and #selected > 0) then
            table.insert(libraries, "rime-plugins")
        end
    end
    return libraries
end

function rime_add_runtime_deps()
    add_deps("rime")
    local libraries = rime_split_libraries()
    if is_config("library", "shared") and is_plat("linux", "bsd") then
        -- Alongside the build-tree rpath, keep installed tools relocatable.
        add_rpathdirs("$ORIGIN/../lib")
    end
    for _, library in ipairs(libraries) do
        add_deps(library)
        if is_plat("linux", "bsd") then
            -- Keep registration constructors for C API-only consumers.
            -- Xmake appends ldflags after -l; a link group scopes this to the DSO.
            add_linkgroups(library, {as_needed = false})
        end
    end
end

rule("rime.component_library")
    on_load(function (target)
        local version = target:values("rime.component_version")
        if not version then
            version = (io.readfile(path.join(os.projectdir(), "VERSION")):gsub("%s+", ""))
        end
        target:set("version", version, {soname = "1"})
        if target:is_plat("macosx") then
            target:add("shflags", "-install_name", "@rpath/lib" .. target:name() .. ".1.dylib",
                        "-Wl,-compatibility_version,1.0.0",
                        "-Wl,-current_version," .. version, {force = true})
        elseif target:is_plat("linux", "bsd") then
            target:add("rpathdirs", "$ORIGIN")
        end
    end)
rule_end()

function rime_define_split_libraries(add_plugin_sources)
    local definitions = {
        {name = "rime-dict", files = {"src/rime/algo/*.cc", "src/rime/dict/*.cc"},
         packages = {"leveldb", "marisa"}},
        {name = "rime-gears", files = {"src/rime/gear/*.cc"}, deps = {"rime-dict"},
         packages = {"opencc"}},
        {name = "rime-levers", files = {"src/rime/lever/*.cc"}, deps = {"rime-dict"}},
    }
    for _, component in ipairs(definitions) do
        target(component.name)
            set_kind("shared")
            add_rules("rime.policy", "rime.component_library")
            add_deps("rime")
            for _, dep in ipairs(component.deps or {}) do
                add_deps(dep)
            end
            for _, file in ipairs(component.files) do
                add_files(file)
            end
            for _, package in ipairs(component.packages or {}) do
                if is_config("deps", "managed") then
                    add_packages(package, {public = true})
                else
                    add_links(package, {public = true})
                end
            end
            if component.name == "rime-gears" and is_config("deps", "managed") then
                after_install(function (target)
                    local dictdir = path.join(target:pkg("opencc"):installdir(), "share", "opencc")
                    assert(os.isfile(path.join(dictdir, "t2s.json")),
                        "Managed OpenCC has no installed dictionaries")
                    local datadir = target:is_plat("macosx") and "share" or
                        path.join("share", get_config("rime_data_dir"))
                    local dest = path.join(target:installdir(), datadir, "opencc")
                    os.mkdir(dest)
                    os.cp(path.join(dictdir, "*"), dest)
                end)
            end
            if not has_config("logging") then
                add_defines("RIME_NO_LOGGING")
            end
            if not has_config("threading") then
                add_defines("RIME_NO_THREADING")
            end
            if not has_config("timestamp") then
                add_defines("RIME_NO_TIMESTAMP")
            end
        target_end()
    end

    local merged, _, selected, _, _, external = rime_plugin_configuration()
    if external or (merged and #selected > 0) then
        target("rime-plugins")
            set_kind("shared")
            add_rules("rime.policy", "rime.component_library", "rime.plugin_sources")
            add_deps("rime", "rime-dict", "rime-gears")
            if merged then
                for _, name in ipairs(selected) do
                    add_values("rime.plugin_names", name)
                    add_plugin_sources(name, true)
                end
            end
            if external then
                add_files("plugins/plugins_module.cc")
                if is_plat("linux") then
                    add_syslinks("dl")
                end
            end
        target_end()
    end

    -- pkg-config consumers must keep the constructor-only shared modules,
    -- including when CMake separates link options from libraries.
    target("rime-split-link")
        set_kind("static")
        set_languages("cxx17")
        add_files("xmake/split-link.cc")
        add_cxflags("-fPIC")
        if external then
            add_defines("RIME_SPLIT_PLUGIN=plugins")
        elseif merged and #selected > 0 then
            add_defines("RIME_SPLIT_PLUGIN=" .. selected[1])
        end
    target_end()
end
