local function _git(root, ...)
    return os.iorunv("git", {"-C", root, ...}):trim()
end

local function _checkout(root, repository, revision)
    os.mkdir(root)
    os.vrunv("git", {"-C", root, "-c", "init.defaultBranch=main", "init", "--quiet"})
    os.vrunv("git", {"-C", root, "fetch", "--quiet", "--depth=1", "--no-tags",
                     "https://github.com/" .. repository .. ".git", revision})
    os.vrunv("git", {"-C", root, "checkout", "--quiet", "--detach", revision})
    assert(_git(root, "rev-parse", "HEAD") == revision, "unexpected plugin revision")
end

local function _has_sources(root, spec)
    return #os.files(path.join(root, "src/*.cc")) > 0 and
           (not spec.thirdparty or os.isfile(path.join(root, "thirdparty/lua5.4/lapi.c")))
end

function specification(projectdir, name)
    local recipe = import("plugins.specs." .. name, {rootdir = path.join(projectdir, "xmake")})
    return recipe.specification()
end

function prepare(projectdir, name, spec)
    local localroot = path.join(projectdir, "plugins", name)
    if os.exists(localroot) then
        if not _has_sources(localroot, spec) then
            raise("rime: local plugin '%s' in %s is incomplete; finish that checkout or move it aside to use managed sources",
                  name, localroot)
        end
        return localroot
    end

    local patch = spec.patch and path.join(projectdir, spec.patch)
    local identity = table.concat({spec.repository, spec.revision, spec.thirdparty or "",
                                  patch and hash.sha256(patch) or ""}, "|")
    local cache = path.join(projectdir, ".xmake", "rime-plugins", hash.strhash64(identity), "plugins")
    local root = path.join(cache, name)
    local function usable()
        local stamp = path.join(root, ".rime-ready")
        return os.isfile(stamp) and io.readfile(stamp):trim() == identity and _has_sources(root, spec)
    end
    if usable() then
        return root
    end

    os.mkdir(cache)
    local lock = io.openlock(path.join(cache, name .. ".lock"))
    lock:lock()
    local stage
    try {
        function()
            if usable() then
                return
            end
            if os.exists(root) then
                raise("rime: incomplete managed plugin cache; remove %s and retry", root)
            end
            stage = path.join(cache, ".stage-" .. path.filename(os.tmpfile()))
            print("rime: fetching plugin %s at %s", name, spec.revision)
            _checkout(stage, spec.repository, spec.revision)
            if spec.thirdparty then
                _checkout(path.join(stage, "thirdparty"), spec.repository, spec.thirdparty)
            end
            if patch then
                os.vrunv("git", {"-C", stage, "apply", patch})
            end
            if not _has_sources(stage, spec) then
                raise("rime: missing sources in pinned plugin '%s'", name)
            end
            io.writefile(path.join(stage, ".rime-ready"), identity .. "\n")
            os.mv(stage, root)
        end,
        catch {
            function(errors)
                if stage then
                    os.tryrm(stage)
                end
                lock:unlock()
                lock:close()
                raise("rime: could not prepare plugin '%s': %s", name, errors)
            end
        }
    }
    lock:unlock()
    lock:close()
    return root
end

function version_info(projectdir, outfile, selected)
    local names = {}
    local lines = {"", "librime " .. _git(projectdir, "describe", "--always")}
    for _, name in ipairs(selected) do
        local spec = specification(projectdir, name)
        local root = prepare(projectdir, name, spec)
        table.insert(names, spec.repository)
        table.insert(lines, spec.repository)
        if os.exists(path.join(root, ".git")) then
            table.insert(lines, _git(root, "describe", "--always"))
            if spec.thirdparty and os.exists(path.join(root, "thirdparty", ".git")) then
                table.insert(lines, "thirdparty " .. _git(path.join(root, "thirdparty"), "describe", "--always"))
            end
        else
            table.insert(lines, "local checkout (revision unavailable)")
        end
    end
    lines[1] = "RIME_PLUGINS=" .. table.concat(names, " ")
    io.writefile(path.absolute(outfile, projectdir), table.concat(lines, "\n") .. "\n")
end
