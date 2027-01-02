-- Installation metadata for the static target. Never refer to the build cache.
function install(target, owned)
    local result = {
        archives = {},
        system = {},
        frameworks = {},
    }
    local sys_seen, framework_seen = {}, {}
    local function add_unique(out, seen, values)
        for _, name in ipairs(table.wrap(values)) do
            if not seen[name] then
                assert(type(name) == "string" and not name:find("[/\\]"),
                    "rime: unexpected system library or framework: " .. tostring(name))
                table.insert(out, name)
                seen[name] = true
            end
        end
    end

    local cache = target:data("rime.cache.archive")
    if cache then
        assert(os.isfile(cache), "rime: missing compiled Rust cache archive: " .. cache)
        local destination = path.join(target:libdir(), "rime-deps")
        os.mkdir(destination)
        owned:copy(cache, destination)
        table.insert(result.archives, path.filename(cache))
    end

    if is_config("deps", "managed") then
        local files = {}
        for _, pkg in ipairs(target:orderpkgs()) do
            -- Xmake supplies the dependent before its transitive archives
            -- (e.g. opencc before marisa, leveldb before snappy).
            table.join2(files, table.wrap(pkg:libraryfiles()))
            add_unique(result.system, sys_seen, pkg:get("syslinks"))
            add_unique(result.frameworks, framework_seen, pkg:get("frameworks"))
        end
        local selected, used_names = {}, {}
        for i = #files, 1, -1 do
            local file = files[i]
            local name = path.filename(file)
            local key = name:lower()
            assert(os.isfile(file) and (key:endswith(".lib") or
                (key:endswith(".a") and not key:endswith(".dll.a"))),
                "rime: expected a static dependency archive: " .. file)
            if used_names[key] then
                assert(used_names[key] == file, "rime: conflicting static dependency archive: " .. name)
            else
                -- Keep the last occurrence: marisa is also a direct package,
                -- but still has to appear after its dependent opencc.
                used_names[key] = file
                table.insert(selected, 1, file)
            end
        end
        assert(#selected > 0, "rime: the managed static SDK resolved no dependency archives")
        local destination = path.join(target:libdir(), "rime-deps")
        os.mkdir(destination)
        for _, file in ipairs(selected) do
            owned:copy(file, destination)
            table.insert(result.archives, path.filename(file))
        end
    else
        -- Unlike the SDK, an explicitly selected external prefix is not relocated.
        local prefix = get_config("dep_prefix")
        if prefix and prefix ~= "" then
            result.system_dir = path.unix(path.absolute(path.join(prefix, "lib"), os.projectdir()))
        end
        local links = table.wrap(target:get("links"))
        for _, name in ipairs({"leveldb", "opencc", "marisa", "yaml-cpp"}) do
            if table.contains(links, name) then
                add_unique(result.system, sys_seen, name)
            end
        end
        for _, name in ipairs(links) do
            if not cache or name ~= "rime_config_cache" then
                add_unique(result.system, sys_seen, name)
            end
        end
    end
    add_unique(result.system, sys_seen, target:get("syslinks"))
    add_unique(result.frameworks, framework_seen, target:get("frameworks"))
    if target:is_plat("windows") and target:has_tool("cc", "cl", "clang_cl") then
        for _, runtime in ipairs(table.wrap(target:get("runtimes"))) do
            if runtime == "MT" or runtime == "MTd" or runtime == "MD" or runtime == "MDd" then
                result.msvc_runtime = runtime
                break
            end
        end
    end
    return result
end
