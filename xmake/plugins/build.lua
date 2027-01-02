local merged_plugins = has_config("merged_plugins")
local modular_plugins = has_config("modular_plugins")
local plugin_config_error
if merged_plugins and modular_plugins then
    plugin_config_error = "--merged_plugins and --modular_plugins are mutually exclusive"
end

local selected_plugins, seen_plugins, selection_error =
    rime_parse_plugins(get_config("plugins") or rime_default_plugins())
plugin_config_error = plugin_config_error or selection_error

local shared = is_config("library", "shared")
local supports_loader = shared and is_plat("linux", "macosx", "bsd")
local loader_mode = get_config("external_plugins") or "auto"
local external_plugins = supports_loader and
    (loader_mode == "on" or (loader_mode == "auto" and not merged_plugins))

if loader_mode == "on" and not supports_loader then
    plugin_config_error = "--external_plugins=on requires a Unix shared-library build"
elseif modular_plugins and #selected_plugins > 0 and not external_plugins then
    plugin_config_error = "--modular_plugins requires external plugin loading on a Unix shared-library build"
end

local function add_plugin_sources(name, merged)
    add_values("rime.plugin_names", name)
    if name == "lua" then
        add_defines("LUA_COMPAT_5_3")
    elseif name == "js" then
        if is_config("deps", "managed") then
            add_packages("quickjs-ng", {public = merged and is_config("library", "static")})
        else
            add_links("qjs", {public = merged and is_config("library", "static")})
            if is_plat("linux") then
                add_syslinks("m", "dl", "pthread")
            elseif is_plat("bsd") then
                add_syslinks("m", "pthread")
            end
        end
    elseif name == "charcode" then
        if is_plat("windows", "mingw") then
            add_defines("NOMINMAX")
        end
        if is_config("deps", "system") then
            add_links("boost_locale", {public = merged and is_config("library", "static")})
        end
    end
end
if seen_plugins.js and (merged_plugins or modular_plugins) and is_config("deps", "managed") then
    includes("../packages/quickjs-ng.lua")
    add_requires("quickjs-ng 0.19.0", {system = false, configs = {shared = false}})
end

if is_config("deps", "managed") then
    local boost_configs = {shared = false, cmake = true,
                           regex = true, uuid = true, filesystem = true}
    if seen_plugins.charcode and (merged_plugins or modular_plugins) then
        -- Charcode includes Boost.Asio and uses Boost.Locale for conversion.
        boost_configs.asio = true
        boost_configs.locale = true
    end
    if is_plat("android") and boost_configs.locale then
        includes("../packages/boost-android.lua")
        add_requires("rime-boost-android 1.92.0", {alias = "boost", system = false,
                                                   configs = {shared = false}})
    else
        add_requires("boost 1.92.0", {configs = boost_configs})
    end
end

rule("rime.plugin_sources")
    on_load(function(target)
        local config_error = target:values("rime.plugin_config_error")
        if config_error then
            raise("rime: " .. config_error)
        end
        local names = table.wrap(target:values("rime.plugin_names"))
        if #names == 0 then
            return
        end
        local projectdir = os.projectdir()
        local modules = path.join(projectdir, "xmake")
        local sources = import("plugins.checkout", {rootdir = modules})
        local opts, lua_opts = {}, {}
        if not target:is_plat("windows") then
            -- Keep third-party warnings without promoting them to first-party errors.
            opts.cxflags = "-Wno-error=return-type -Wno-error=implicit-fallthrough -Wno-error=format=2"
            opts.cxxflags = "-Wno-error=delete-non-virtual-dtor"
            lua_opts.cflags = "-Wno-format-nonliteral -Wno-implicit-fallthrough"
        end
        if target:is_plat("windows", "mingw") then
            lua_opts.defines = "LUA_BUILD_AS_DLL"
        end
        for _, name in ipairs(names) do
            local spec = sources.specification(projectdir, name)
            local root = sources.prepare(projectdir, name, spec)
            if name == "js" and is_config("deps", "system") then
                local prefix = get_config("dep_prefix")
                if prefix and prefix ~= "" then
                    target:add("includedirs", path.join(prefix, "include"))
                    target:add("linkdirs", path.join(prefix, "lib"))
                end
            end
            for _, dir in ipairs(spec.includes) do
                target:add("includedirs", path.join(root, dir))
            end
            for _, glob in ipairs(spec.sources) do
                target:add("files", path.join(root, glob), opts)
            end
            if spec.thirdparty then
                target:add("files", path.join(root, "thirdparty", "lua5.4", "*.c"), lua_opts)
            end
        end
    end)
    after_install(function (target)
        if target:kind() == "binary" or not table.contains(
            table.wrap(target:values("rime.plugin_names")), "js") then
            return
        end
        local projectdir = os.projectdir()
        local modules = path.join(projectdir, "xmake")
        local sources = import("plugins.checkout", {rootdir = modules})
        local root = sources.prepare(projectdir, "js", sources.specification(projectdir, "js"))
        local paths = import("install.paths", {rootdir = modules})
        local files = import("install.owned-files", {rootdir = modules})
        local owned = files.open(target)
        local dest = target:installdir(path.join(paths.layout().datadir, "rime-js"))
        os.mkdir(dest)
        for _, file in ipairs({"LICENSE", "THIRD_PARTY.md", "contrib/rime.d.ts", "contrib/jsconfig.json"}) do
            owned:copy(path.join(root, file), dest)
        end
        owned:save()
    end)
rule_end()

-- The project entry point uses the same validated selection for both build modes.
function rime_plugin_configuration()
    return merged_plugins, modular_plugins, selected_plugins, plugin_config_error, add_plugin_sources,
           external_plugins
end

task("rime_plugin_sources")
    set_category("plugin")
    set_menu {
        usage = "xmake rime_plugin_sources [options]",
        description = "Prepare the selected librime plugin sources without building",
        options = {
            {nil, "plugins", "kv", rime_default_plugins(), "Comma-separated names (or none)"},
            {nil, "version-info", "kv", nil, "Write the selected checkout versions to this file"},
        },
    }
    on_run(function()
        import("core.base.option")
        local projectdir = os.projectdir()
        local modules = path.join(projectdir, "xmake")
        local registry = import("plugins.selection", {rootdir = modules})
        local sources = import("plugins.checkout", {rootdir = modules})
        local selected, _, err = registry.rime_parse_plugins(option.get("plugins") or registry.rime_default_plugins())
        if err then
            raise("rime: " .. err)
        end
        local version_file = option.get("version-info")
        if version_file then
            sources.version_info(projectdir, version_file, selected)
        else
            for _, name in ipairs(selected) do
                sources.prepare(projectdir, name, sources.specification(projectdir, name))
            end
        end
    end)
