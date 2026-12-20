local plugin_registry = {
    lua = {
        includes = {"thirdparty/lua5.4", "src", "src/lib"},
        sources = {"src/*.cc", "src/lib/*.cc", "src/lib/*.c"},
    },
    octagram = {includes = {"src"}, sources = {"src/*.cc"}},
    predict = {includes = {"src"}, sources = {"src/*.cc"}},
    charcode = {
        includes = {"src"},
        sources = {"src/*.cc"},
    },
}
local merged_plugins = has_config("merged_plugins")
local modular_plugins = has_config("modular_plugins")
local plugin_config_error
if merged_plugins and modular_plugins then
    plugin_config_error = "--merged_plugins and --modular_plugins are mutually exclusive"
end

local selected_plugins, seen_plugins = {}, {}
local plugin_list = get_config("plugins") or "lua,octagram,predict"
if plugin_list ~= "none" then
    for name in (plugin_list .. ","):gmatch("([^,]*),") do
        name = name:match("^%s*(.-)%s*$")
        if not plugin_registry[name] then
            plugin_config_error = "invalid plugin '" .. name ..
                                  "'; use lua,octagram,predict,charcode or none"
            break
        end
        if seen_plugins[name] then
            plugin_config_error = "duplicate plugin '" .. name .. "'"
            break
        end
        seen_plugins[name] = true
        table.insert(selected_plugins, name)
    end
end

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
    local spec = plugin_registry[name]
    local root = "plugins/" .. name .. "/"
    local opts = {}
    if not is_plat("windows") then
        -- Keep third-party warnings, without imposing first-party -Werror.
        opts.cxflags = "-Wno-error=return-type -Wno-error=implicit-fallthrough -Wno-error=format=2 -Wno-error=delete-non-virtual-dtor"
    end
    for _, dir in ipairs(spec.includes) do
        add_includedirs(root .. dir)
    end
    for _, glob in ipairs(spec.sources) do
        add_files(root .. glob, opts)
    end
    if name == "lua" then
        add_defines("LUA_COMPAT_5_3")
        local c_opts = {}
        if merged or is_plat("windows", "mingw") then
            c_opts.defines = "LUA_BUILD_AS_DLL"
        end
        if not is_plat("windows") then
            c_opts.cflags = "-Wno-format-nonliteral -Wno-implicit-fallthrough"
        end
        add_files(root .. "thirdparty/lua5.4/*.c", c_opts)
    elseif name == "charcode" then
        if is_plat("windows", "mingw") then
            add_defines("NOMINMAX")
        end
        if is_config("deps", "system") then
            add_links("boost_locale", {public = merged and is_config("library", "static")})
        end
    end
end
if is_config("deps", "managed") then
    local boost_configs = {shared = false, cmake = true,
                           regex = true, uuid = true, filesystem = true}
    if seen_plugins.charcode and (merged_plugins or modular_plugins) then
        -- Charcode includes Boost.Asio and uses Boost.Locale for conversion.
        boost_configs.asio = true
        boost_configs.locale = true
    end
    add_requires("boost 1.92.0", {configs = boost_configs})
end

rule("rime.plugin_sources")
    on_load(function(target)
        local config_error = target:values("rime.plugin_config_error")
        if config_error then
            raise("rime: " .. config_error)
        end
        for _, name in ipairs(table.wrap(target:values("rime.plugin_names"))) do
            local root = path.join(os.projectdir(), "plugins", name)
            if #os.files(path.join(root, "src/*.cc")) == 0 or
               (name == "lua" and not os.isfile(path.join(root, "thirdparty/lua5.4/lapi.c"))) then
                raise("rime: missing sources for plugin '" .. name .. "' in plugins/" .. name ..
                      "; see doc/build.md")
            end
        end
    end)
rule_end()

-- The project entry point uses the same validated selection for both build modes.
function rime_plugin_configuration()
    return merged_plugins, modular_plugins, selected_plugins, plugin_config_error, add_plugin_sources,
           external_plugins
end
