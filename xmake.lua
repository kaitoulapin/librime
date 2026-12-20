set_project("librime")
set_xmakever("3.1.0")

add_rules("mode.debug", "mode.release", "mode.releasedbg", "mode.minsizerel")

includes("xmake/options.lua", "xmake/install-layout.lua")
add_rules("rime.install_layout")

includes("xmake/packages.lua", "xmake/plugins.lua", "xmake/components.lua", "xmake/sample.lua")

local merged_plugins, modular_plugins, selected_plugins, plugin_config_error, add_plugin_sources,
      external_plugins = rime_plugin_configuration()

if is_config("deps", "managed") then
    -- Precompiled archives are built for one CRT; managed mode must compile
    -- dependencies for this manifest's toolchain, runtime and debug mode.
    set_policy("package.precompiled", false)
end

if is_plat("windows") then
    -- Every native Windows target, including local system-dependency builds,
    -- must embed the matching static CRT in its binaries and managed packages.
    set_runtimes(is_mode("debug") and "MTd" or "MT")
end

rule("rime.policy")
    on_config(function(target)
        local version = (io.readfile(path.join(os.projectdir(), "VERSION")):gsub("%s+", ""))
        target:set("languages", "c++17")
        if target:name() == "rime" then
            target:set("version", version, {soname = "1"})
        end
        target:add("defines", string.format('RIME_VERSION="%s"', version))
        target:add("defines", "BOOST_DLL_USE_STD_FS")
        target:add("includedirs", "src", {public = true})
        target:add("includedirs", "xmake/compat", {public = false})
        target:add("includedirs", "$(builddir)", {public = false})

        if target:is_plat("windows", "mingw") then
            target:add("defines", "_CRT_SECURE_NO_WARNINGS")
        end
        if target:is_plat("windows") and target:has_tool("cc", "cl", "clang_cl") then
            target:add("cxflags", "/Zc:__cplusplus", "/wd4244", "/wd4996")
            if is_mode("release") then
                local debug_link = "/DEBUG"
                if target:is_arch("x86") and target:has_tool("cc", "cl") then
                    -- Keep x86 debug records with their objects so a shared
                    -- compiler PDB cannot leave release symbols without lines.
                    target:add("cxflags", "/Z7")
                    debug_link = "/DEBUG:FULL"
                else
                    target:add("cxflags", "/Zi", "/FS")
                end
                target:add("ldflags", debug_link, "/OPT:REF", "/OPT:ICF")
                target:add("shflags", debug_link, "/OPT:REF", "/OPT:ICF")
            end
            if target:kind() == "shared" or target:kind() == "binary" then
                target:add("ldflags", "/LARGEADDRESSAWARE")
                target:add("shflags", "/LARGEADDRESSAWARE")
            end
        elseif not target:is_plat("windows") then
            target:add("cxflags",
                "-Wall", "-Wextra", "-Wundef", "-Wnon-virtual-dtor",
                "-Woverloaded-virtual", "-Werror=return-type",
                "-Werror=implicit-fallthrough", "-Werror=format=2",
                "-Werror=delete-non-virtual-dtor")
        end
        local asan = has_config("asan")
        local ubsan = has_config("ubsan")
        if asan or ubsan then
            if target:is_plat("windows") or not target:has_tool("cc", "gcc", "clang") then
                raise("rime: --asan and --ubsan require GCC or Clang targets on Unix")
            end
            local checks = asan and (ubsan and "address,undefined" or "address") or "undefined"
            local flag = "-fsanitize=" .. checks
            target:add("cxflags", flag, "-fno-omit-frame-pointer")
            target:add("ldflags", flag)
            target:add("shflags", flag)
            if ubsan then
                target:add("cxflags", "-fno-sanitize-recover=undefined")
            end
        end
        if target:is_plat("macosx") then
            local min_version = target:is_arch("arm64") and "11.0" or "10.15"
            target:add("cxflags", "-mmacosx-version-min=" .. min_version)
            target:add("shflags", "-mmacosx-version-min=" .. min_version)
            target:add("ldflags", "-mmacosx-version-min=" .. min_version)
            local paths = import("install-paths", {rootdir = path.join(os.projectdir(), "xmake")})
            local layout = paths.layout()
            local from = layout.libdir
            if target:kind() == "binary" then
                from = layout.bindir
            elseif not target:rule("rime.component_library") and target:name():match("^rime%-") then
                from = layout.plugindir
            end
            target:add("rpathdirs", paths.rpath("@loader_path", from, layout.libdir))
        end
            end)
rule_end()

local function config_vars()
    local logging = has_config("logging")
    return {
        RIME_ENABLE_LOGGING_DEFINE = logging and "#define RIME_ENABLE_LOGGING" or "",
        RIME_ALSO_LOG_TO_STDERR_DEFINE =
            (logging and has_config("log_stderr")) and "#define RIME_ALSO_LOG_TO_STDERR" or "",
        RIME_DATA_DIR = get_config("rime_data_dir"),
        RIME_PLUGINS_DIR = get_config("rime_plugins_dir"),
    }
end

add_configfiles("xmake/build_config.h.in", {
    filename = "rime/build_config.h",
    variables = config_vars(),
})

local shared = is_config("library", "shared")
local separate_libs = has_config("separate_libs")
local components = rime_split_libraries()
if separate_libs and not shared then
    plugin_config_error = "--separate_libs requires --library=shared"
elseif separate_libs and not is_plat("linux", "macosx", "bsd") then
    plugin_config_error = "--separate_libs requires a Unix shared-library build"
elseif has_config("sample") and not shared then
    plugin_config_error = "--sample requires --library=shared"
end

target("rime")
    add_rules("rime.plugin_sources")
    if plugin_config_error then
        add_values("rime.plugin_config_error", plugin_config_error)
    end
    set_kind(shared and "shared" or "static")
    if shared and is_plat("linux", "bsd") then
        -- Set the ELF SONAME before Xmake computes the versioned links.
        add_rules("rime.component_library")
    end
    if shared and is_plat("macosx") then
        on_load(function (target)
            -- Load callbacks can read files and run before linker.soname config.
            local version = (io.readfile(path.join(os.projectdir(), "VERSION")):gsub("%s+", ""))
            target:set("version", version, {soname = "1"})
            -- Use separate flags so the Clang helper does not append its default.
            target:add("shflags", "-install_name", "@rpath/librime.1.dylib",
                        "-Wl,-compatibility_version,1.0.0",
                        "-Wl,-current_version," .. version, {force = true})
        end)
    end
    add_rules("rime.policy")
    if shared then
        add_defines("RIME_EXPORTS")
        add_defines("RIME_BUILD_SHARED_LIBS")
    end
    local modules = {}
    if merged_plugins then
        for _, name in ipairs(selected_plugins) do
            table.insert(modules, "(" .. name .. ")")
            if not separate_libs then
                add_values("rime.plugin_names", name)
                add_plugin_sources(name, true)
            end
        end
    end
    if external_plugins then
        table.insert(modules, "(plugins)")
        if not separate_libs then
            add_files("plugins/plugins_module.cc")
        end
    end
    add_defines("RIME_EXTRA_MODULES=" .. table.concat(modules))
    add_files(
        "src/rime_api.cc",
        "src/rime_api_stdbool.cc",
        "src/rime/*.cc",
        "src/rime/config/*.cc")
    if not separate_libs then
        add_files("src/rime/algo/*.cc", "src/rime/dict/*.cc",
                  "src/rime/gear/*.cc", "src/rime/lever/*.cc")
    end
    if is_config("deps", "managed") then
        -- Tools include librime's private headers, which expose these packages.
        -- Their usage requirements must therefore propagate through add_deps.
        if separate_libs then
            add_packages("boost", "yaml-cpp", "utfcpp", {public = true})
        else
            add_packages("boost", "leveldb", "yaml-cpp", "marisa", "opencc", "utfcpp",
                {public = true})
        end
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
    on_config(function (target)
        if target:is_plat("windows", "mingw") then
            local version = (io.readfile(path.join(os.projectdir(), "VERSION")):gsub("%s+", ""))
            local msvc_abi = target:has_tool("cc", "cl", "clang_cl")
            local rc = io.readfile(path.join(os.projectdir(), "src/rime.rc"))
            rc = rc:gsub("@rime_version_comma_separated@", (version:gsub("%.", ",")))
            rc = rc:gsub("@original_filename@", msvc_abi and "rime.dll" or "librime.dll")
            local suffix = ".0"
            local gitpath = path.join(os.projectdir(), ".git")
            if os.isdir(gitpath) or os.isfile(gitpath) then
                local branch = os.iorunv("git", {"rev-parse", "--abbrev-ref", "HEAD"})
                if branch and branch:trim() == "master" then
                    local commit = os.iorunv("git", {"rev-parse", "--short", "HEAD"})
                    local arch = target:is_arch("x86") and "Win32" or target:arch()
                    local label = target:has_tool("cc", "gcc", "gxx") and " mingw" or
                        (target:has_tool("cc", "clang", "clang_cl") and " clang" or "")
                    suffix = string.format("-%s Nightly build %s%s",
                        commit and commit:trim() or "unknown", arch, label)
                end
            end
            rc = rc:gsub("@rime_version@", version):gsub("@tag_suffix@", suffix)
            local rcfile = path.join(target:autogendir(), "rime.rc")
            os.mkdir(target:autogendir())
            io.writefile(rcfile, rc)
            target:add("files", rcfile)
            if target:has_tool("cc", "cl", "clang_cl") then
                target:add("defines", "LOCALIZE_VERSION_INFO")
            end
        end
        if is_config("deps", "system") then
            local prefix = get_config("dep_prefix")
            if prefix and prefix ~= "" then
                target:add("includedirs", path.join(prefix, "include"), {public = true})
                target:add("linkdirs", path.join(prefix, "lib"), {public = true})
                target:add("defines", "Opencc_BUILT_AS_STATIC", "YAML_CPP_STATIC_DEFINE", {public = true})
            end
            if has_config("separate_libs") then
                target:add("links", "yaml-cpp", {public = true})
            else
                target:add("links", "leveldb", "marisa", "opencc", "yaml-cpp", {public = true})
            end
            local boost = os.getenv("BOOST_ROOT")
            if boost then
                local inc = path.join(boost, "include")
                if not os.isdir(inc) then inc = boost end
                target:add("includedirs", inc, {public = true})
                target:add("linkdirs", path.join(boost, "lib"), {public = true})
            end
        end
        if target:is_plat("windows") and target:has_tool("cc", "cl", "clang_cl") then
            target:add("defines", "_CRT_SECURE_NO_WARNINGS")
        end
        if target:is_plat("linux") then
            target:add("syslinks", "pthread", "dl")
        elseif target:is_plat("android") and has_config("logging") then
            target:add("syslinks", "log")
        elseif target:is_plat("macosx", "bsd") then
            target:add("syslinks", "pthread")
        elseif target:is_plat("windows") and target:has_tool("cc", "gcc", "gxx") then
            target:add("syslinks", "wsock32", "ws2_32", "bcrypt")
        end
    end)
    after_install(function (target)
        local installdir = target:installdir()
        local projectdir = os.projectdir()
        local paths = import("install-paths", {rootdir = path.join(os.projectdir(), "xmake")})
        local layout = paths.layout()
        local includedir = target:includedir()
        os.mkdir(includedir)
        for _, file in ipairs(os.files(path.join(projectdir, "src/*.h"))) do
            if not file:match("_impl%.h$") then
                os.cp(file, includedir)
            end
        end
        if is_plat("windows", "mingw") and target:kind() == "shared" and layout.libdir ~= layout.bindir then
            local libdir = target:libdir()
            local bindir = target:bindir()
            os.mkdir(libdir, bindir)
            local dll = path.join(libdir, target:filename())
            if os.isfile(dll) then
                os.cp(dll, bindir)
                os.rm(dll)
            end
            local pdb = path.join(bindir, "rime.pdb")
            if os.isfile(pdb) then
                os.cp(pdb, libdir)
                os.rm(pdb)
            end
        end
        if not has_config("separate_libs") then
            paths.opencc(target)
        end
        local cmake_rel = path.unix(path.join(layout.datadir, "cmake", "rime"))
        local cmake_dir = path.join(installdir, cmake_rel)
        os.mkdir(cmake_dir)
        local cmake_lib = "${_rime_prefix}/" .. layout.libdir
        local cmake_include = "${_rime_prefix}/" .. layout.includedir
        local static_sdk
        if target:kind() == "static" then
            local sdk = import("static-sdk", {rootdir = path.join(projectdir, "xmake")})
            static_sdk = sdk.install(target)
        end
        local cmake = {
            "# Generated by the Xmake build. Do not edit the installed copy.",
            "get_filename_component(_rime_prefix \"${CMAKE_CURRENT_LIST_DIR}/" ..
                paths.relative(cmake_rel, ".") .. "\" ABSOLUTE)",
            "if(NOT TARGET Rime::Rime)",
        }
        if target:kind() == "shared" then
            local library = target:filename()
            table.insert(cmake, "  add_library(Rime::Rime SHARED IMPORTED)")
            table.insert(cmake, "  set_target_properties(Rime::Rime PROPERTIES")
            local runtime_dir = is_plat("windows", "mingw") and layout.bindir or layout.libdir
            table.insert(cmake, "    IMPORTED_LOCATION \"${_rime_prefix}/" .. runtime_dir .. "/" .. library .. "\"")
            if #components > 0 then
                local links = {cmake_lib .. "/librime-split-link.a"}
                local suffix = is_plat("macosx") and ".dylib" or ".so"
                for _, name in ipairs(components) do
                    table.insert(links, cmake_lib .. "/lib" .. name .. suffix)
                end
                table.insert(cmake, "    INTERFACE_LINK_LIBRARIES \"" .. table.concat(links, ";") .. "\"")
                local anchor = is_plat("macosx") and "_rime_split_link_anchor" or "rime_split_link_anchor"
                table.insert(cmake, "    INTERFACE_LINK_OPTIONS \"LINKER:-u," .. anchor .. "\"")
            end
            if is_plat("windows") then
                table.insert(cmake, "    IMPORTED_IMPLIB \"" .. cmake_lib .. "/rime.lib\"")
            elseif is_plat("mingw") then
                table.insert(cmake, "    IMPORTED_IMPLIB \"" .. cmake_lib .. "/librime.dll.a\"")
            end
        else
            local archive = is_plat("windows") and "rime.lib" or "librime.a"
            table.insert(cmake, "  add_library(Rime::Rime STATIC IMPORTED)")
            table.insert(cmake, "  set_target_properties(Rime::Rime PROPERTIES")
            table.insert(cmake, "    IMPORTED_LOCATION \"" .. cmake_lib .. "/" .. archive .. "\"")
            if target:is_plat("windows") and #static_sdk.archives > 0 then
                -- Some MSVC dependencies also carry default-library directives.
                table.insert(cmake, "    INTERFACE_LINK_DIRECTORIES \"" .. cmake_lib .. "/rime-deps\"")
            elseif static_sdk.system_dir then
                table.insert(cmake, "    INTERFACE_LINK_DIRECTORIES \"" .. static_sdk.system_dir .. "\"")
            end
            local cmake_entries = {}
            for _, file in ipairs(static_sdk.archives) do
                table.insert(cmake_entries, cmake_lib .. "/rime-deps/" .. file)
            end
            table.join2(cmake_entries, static_sdk.system)
            table.insert(cmake, "    INTERFACE_LINK_LIBRARIES \""
                .. table.concat(cmake_entries, ";") .. "\"")
            table.insert(cmake, "  )")
            for _, framework in ipairs(static_sdk.frameworks) do
                table.insert(cmake, "  target_link_options(Rime::Rime INTERFACE \"SHELL:-framework " .. framework .. "\")")
            end
            if static_sdk.msvc_runtime then
                table.insert(cmake, "  if(MSVC)")
                table.insert(cmake, "    target_compile_options(Rime::Rime INTERFACE \"$<$<COMPILE_LANGUAGE:C,CXX>:/"
                    .. static_sdk.msvc_runtime .. ">\")")
                table.insert(cmake, "  endif()")
            end
        end
        if target:kind() == "shared" then
            table.insert(cmake, "  )")
        end
        table.insert(cmake, "  set_target_properties(Rime::Rime PROPERTIES")
        table.insert(cmake, "    INTERFACE_INCLUDE_DIRECTORIES \"" .. cmake_include .. "\"")
        table.insert(cmake, "    INTERFACE_COMPILE_FEATURES cxx_std_17")
        table.insert(cmake, "    IMPORTED_LINK_INTERFACE_LANGUAGES \"CXX\"")
        table.insert(cmake, "  )")
        table.insert(cmake, "endif()")
        table.insert(cmake, "set(Rime_FOUND TRUE)")
        table.insert(cmake, "set(Rime_LIBRARIES Rime::Rime)")
        table.insert(cmake, "set(Rime_INCLUDE_DIR \"" .. cmake_include .. "\")")
        table.insert(cmake, "set(rime_FOUND TRUE)")
        local config_text = table.concat(cmake, "\n") .. "\n"
        io.writefile(path.join(cmake_dir, "RimeConfig.cmake"), config_text)
        io.writefile(path.join(cmake_dir, "rime-config.cmake"), config_text)
        local version = (io.readfile(path.join(projectdir, "VERSION")):gsub("%s+", ""))
        local version_text = string.format([[
set(PACKAGE_VERSION "%s")
if(PACKAGE_VERSION VERSION_LESS PACKAGE_FIND_VERSION)
  set(PACKAGE_VERSION_COMPATIBLE FALSE)
else()
  set(PACKAGE_VERSION_COMPATIBLE TRUE)
  if(PACKAGE_FIND_VERSION STREQUAL PACKAGE_VERSION)
    set(PACKAGE_VERSION_EXACT TRUE)
  endif()
endif()
]], version)
        io.writefile(path.join(cmake_dir, "RimeConfigVersion.cmake"), version_text)
        io.writefile(path.join(cmake_dir, "rime-config-version.cmake"), version_text)
        local pc = [[
prefix=${pcfiledir}/%s
exec_prefix=${prefix}
bindir=${prefix}/%s
libdir=${prefix}/%s
includedir=${prefix}/%s
pkgdatadir=${prefix}/%s
openccdir=${prefix}/%s
pluginsdir=${prefix}/%s

Name: Rime
Description: Rime Input Method Engine
Version: %s
Cflags: -I"${includedir}"
Libs: -L"${libdir}" %s
Libs.private: %s
]]
        if not is_plat("windows") then
            local private_flags = {}
            local seen = {}
            local function add_library(name)
                if type(name) == "string" and name ~= "" and not seen[name] then
                    seen[name] = true
                    table.insert(private_flags, "-l" .. name)
                end
            end
            -- Static archives must follow their dependents on link command lines.
            local links = table.wrap(target:get("links"))
            for _, name in ipairs({"leveldb", "snappy", "marisa", "opencc", "darts", "yaml-cpp"}) do
                if table.contains(links, name) then
                    add_library(name)
                end
            end
            for _, name in ipairs(links) do
                if type(name) == "string" and not name:match("[/\\]") then
                    add_library(name)
                end
            end
            for _, name in ipairs(table.wrap(target:get("syslinks"))) do
                add_library(name)
            end
            local runtime_flags = "-lrime"
            if static_sdk then
                -- Only a static librime is installed here: these libraries
                -- are required even for regular pkg-config --libs consumers.
                local flags = {"-lrime"}
                if #static_sdk.archives > 0 then
                    table.insert(flags, 1, '-L"${libdir}/rime-deps"')
                elseif static_sdk.system_dir then
                    table.insert(flags, 1, '-L"' .. static_sdk.system_dir .. '"')
                end
                for _, file in ipairs(static_sdk.archives) do
                    local name = file:match("^lib(.+)%.a$")
                    assert(name, "rime: nonstandard static dependency archive: " .. file)
                    table.insert(flags, "-l" .. name)
                end
                for _, name in ipairs(static_sdk.system) do
                    table.insert(flags, "-l" .. name)
                end
                for _, framework in ipairs(static_sdk.frameworks) do
                    table.insert(flags, "-framework " .. framework)
                end
                runtime_flags = table.concat(flags, " ")
                private_flags = {}
            elseif #components > 0 then
                local anchor = is_plat("macosx") and "_rime_split_link_anchor" or "rime_split_link_anchor"
                runtime_flags = "-Wl,-u," .. anchor .. " -lrime-split-link " ..
                    runtime_flags .. " -l" .. table.concat(components, " -l")
            end
            local pc_dir = path.join(target:libdir(), "pkgconfig")
            local pc_rel = path.unix(path.join(layout.libdir, "pkgconfig"))
            os.mkdir(pc_dir)
            io.writefile(path.join(pc_dir, "rime.pc"),
                string.format(pc, paths.relative(pc_rel, "."),
                    layout.bindir, layout.libdir, layout.includedir, layout.rimedata,
                    layout.openccdir, layout.plugindir, version,
                    runtime_flags, table.concat(private_flags, " ")))
        end
        if has_config("data") then
            local datadir = path.join(installdir, layout.rimedata)
            os.mkdir(datadir)
            for _, file in ipairs(os.files(path.join(projectdir, "data/preset/*.yaml"))) do
                os.cp(file, datadir)
            end
        end
        if has_config("private_headers") then
            local privatedir = path.join(includedir, "rime")
            os.mkdir(privatedir)
            os.cp(path.join(projectdir, "src/rime/*.h"), privatedir)
            for _, subdir in ipairs({"algo", "config", "dict", "gear", "lever"}) do
                local dst = path.join(installdir, "include/rime", subdir)
                os.mkdir(dst)
                os.cp(path.join(projectdir, "src/rime", subdir, "*.h"), dst)
            end
            local config = {
                "#ifndef RIME_BUILD_CONFIG_H_",
                "#define RIME_BUILD_CONFIG_H_",
                has_config("logging") and "#define RIME_ENABLE_LOGGING" or "",
                (has_config("logging") and has_config("log_stderr")) and "#define RIME_ALSO_LOG_TO_STDERR" or "",
                string.format('#define RIME_DATA_DIR "%s"', get_config("rime_data_dir")),
                string.format('#define RIME_PLUGINS_DIR "%s"', get_config("rime_plugins_dir")),
                "#endif  // RIME_BUILD_CONFIG_H_",
                "",
            }
            io.writefile(path.join(privatedir, "build_config.h"), table.concat(config, "\n"))
        end
    end)
target_end()

if separate_libs then
    rime_define_split_libraries(add_plugin_sources)
end

if shared and modular_plugins then
    for _, name in ipairs(selected_plugins) do
        target("rime-" .. name)
            set_kind("shared")
            add_rules("rime.policy", "rime.plugin_sources")
            add_deps("rime")
            if separate_libs then
                add_deps("rime-dict", "rime-gears")
            end
            if is_plat("linux", "bsd") then
                on_config(function (target)
                    local paths = import("install-paths", {rootdir = path.join(os.projectdir(), "xmake")})
                    local layout = paths.layout()
                    target:add("rpathdirs", paths.rpath("$ORIGIN", layout.plugindir, layout.libdir))
                end)
            end
            add_values("rime.plugin_names", name)
            add_plugin_sources(name, false)
            after_install(function (target)
                local paths = import("install-paths", {rootdir = path.join(os.projectdir(), "xmake")})
                local layout = paths.layout()
                local plugindir = target:installdir(layout.plugindir)
                os.mkdir(plugindir)
                for _, file in ipairs(os.files(path.join(target:libdir(), "*" .. target:name() .. "*"))) do
                    os.cp(file, plugindir)
                    os.tryrm(file)
                end
            end)
        target_end()
    end
end

if shared and has_config("tools") then
    local tools = {
        {name = "rime_api_console", files = {"tools/rime_api_console.cc", "tools/completion_catalog.cc", "tools/line_editor.cc"}},
        {name = "rime_console", files = {"tools/rime_console.cc"}, imports = true},
        {name = "rime_deployer", files = {"tools/rime_deployer.cc"}, imports = true, public = true},
        {name = "rime_dict_manager", files = {"tools/rime_dict_manager.cc"}, public = true},
        {name = "rime_patch", files = {"tools/rime_patch.cc"}, public = true},
        {name = "rime_bench", files = {"tools/rime_bench.cc"}},
    }
    if not is_plat("windows", "mingw") then
        table.insert(tools, {name = "rime_table_decompiler", files = {"tools/rime_table_decompiler.cc"}, public = true})
    end
    local minimal_data = {
        "default.yaml", "symbols.yaml", "essay.txt",
        "luna_pinyin.dict.yaml", "luna_pinyin.schema.yaml",
        "cangjie5.dict.yaml", "cangjie5.schema.yaml",
    }
    for _, tool in ipairs(tools) do
        target(tool.name)
            set_kind("binary")
            add_rules("rime.policy")
            set_targetdir("$(builddir)/bin")
            rime_add_runtime_deps()
            for _, file in ipairs(tool.files) do
                add_files(file)
            end
            if tool.imports then
                add_defines("RIME_IMPORTS")
            end
            if tool.name == "rime_bench" and is_plat("windows") then
                add_syslinks("psapi")
            end
            after_build(function (target)
                local dir = target:targetdir()
                os.mkdir(dir)
                for _, name in ipairs(minimal_data) do
                    os.cp(path.join(os.projectdir(), "data/minimal", name), dir)
                end
            end)
            on_config(function (target)
                if is_config("deps", "system") then
                    local boost = os.getenv("BOOST_ROOT")
                    if boost then
                        target:add("runenvs", "PATH", path.join(boost, "lib"), {readonly = false})
                    end
                end
            end)
            after_install(function (target)
                local exe = path.join(target:bindir(), target:filename())
                local pdb = path.join(target:bindir(), target:name() .. ".pdb")
                os.tryrm(pdb)
                if not tool.public then
                    os.tryrm(exe)
                end
            end)
        target_end()
    end
end

if shared and has_config("tests") then
    target("rime_test")
        set_kind("binary")
        add_rules("rime.policy")
        set_targetdir("$(builddir)/test")
        rime_add_runtime_deps()
        add_files("test/*.cc")
        add_defines("RIME_IMPORTS")
        if is_plat("bsd") then
            -- The tests create threads directly; librime's private link is not enough.
            add_syslinks("pthread")
            -- libcxxrt matches RTTI by address across the executable and DSO.
            -- Export-dynamic cannot export types hidden by Xmake's release rule.
            if is_mode("release", "minsizerel") then
                set_symbols("none")
            end
            add_ldflags("-Wl,--export-dynamic", {force = true})
        end
        if is_config("deps", "managed") then
            add_packages("gtest", "opencc")
        else
            local prefix = get_config("dep_prefix")
            if prefix and prefix ~= "" then
                add_includedirs(path.join(prefix, "include"))
                add_linkdirs(path.join(prefix, "lib"))
            end
            add_links("gtest")
        end
        on_config(function (target)
            local dict_dir = get_config("opencc_dict_dir")
            if (not dict_dir or dict_dir == "") and is_config("deps", "managed") then
                local pkg = target:pkg("opencc")
                if pkg then
                    dict_dir = path.join(pkg:installdir(), "share/opencc")
                end
            end
            if not dict_dir or dict_dir == "" then
                dict_dir = path.join(os.projectdir(), get_config("rime_data_dir"))
            end
            target:add("defines", string.format('RIME_OPENCC_DICT_DIR="%s"', (dict_dir:gsub("\\", "/"))))
            if is_config("deps", "system") then
                local boost = os.getenv("BOOST_ROOT")
                if boost then
                    target:add("runenvs", "PATH", path.join(boost, "lib"), {readonly = false})
                end
            end
        end)
        after_build(function (target)
            local dir = target:targetdir()
            os.mkdir(dir)
            for _, file in ipairs(os.files(path.join(os.projectdir(), "data/test/*.yaml"))) do
                os.cp(file, dir)
            end
        end)
        after_install(function (target)
            os.tryrm(path.join(target:bindir(), target:filename()))
            os.tryrm(path.join(target:bindir(), "rime_test.pdb"))
        end)
        add_tests("rime", {rundir = "$(builddir)/test"})
    target_end()
end

rime_define_sample()
