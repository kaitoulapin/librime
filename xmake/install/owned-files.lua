-- Xmake knows its declarative install files, not files written by our
-- after_install hooks. Keep the latter inventory outside the packaged SDK.
local function _state(target)
    local prefix = path.unix(path.absolute(target:installdir()))
    local filename = path.join(os.projectdir(), ".xmake", "rime-install",
                               hash.strhash64(prefix), target:name() .. ".txt")
    for _, item in ipairs({prefix, filename}) do
        assert(not item:find("*", 1, true) and not item:find("$(", 1, true),
               "rime: install inventory needs a literal prefix and checkout path")
    end
    return prefix, filename
end

local function _relative_file(relative)
    if relative == "" or path.is_absolute(relative) or relative:find(":", 1, true) or relative:find("$", 1, true) or
       relative:find("\\", 1, true) or relative:find("[%c%*%?%[%]|]") then
        return false
    end
    for item in relative:gmatch("[^/]+") do
        if item == "." or item == ".." then
            return false
        end
    end
    return true
end

local function _signature(file)
    if os.islink(file) and not os.isdir(file) then
        return "link:" .. os.readlink(file)
    elseif os.isfile(file) then
        return "file:" .. hash.sha256(file)
    end
end

local function _load(prefix, filename)
    local entries = {}
    if os.isfile(filename) then
        local lines = io.readfile(filename):split("\n", {plain = true})
        assert(lines[1] == prefix, "rime: install inventory does not match the requested prefix")
        for i = 2, #lines do
            local signature, relative = lines[i]:match("^([^\t]+)\t(.+)$")
            assert(signature and _relative_file(relative), "rime: invalid install inventory entry")
            entries[relative] = signature
        end
    end
    return entries
end

function open(target)
    local prefix, filename = _state(target)
    local entries = _load(prefix, filename)
    local owned = {}

    function owned:record(file)
        local relative = path.unix(path.relative(path.absolute(file), prefix))
        assert(_relative_file(relative), "rime: install path outside inventory scope: " .. file)
        local signature = _signature(file)
        if signature then
            assert(not signature:find("[%c]"), "rime: invalid installed link target: " .. file)
            entries[relative] = signature
        end
    end

    function owned:copy(source, directory)
        os.cp(source, directory)
        local installed = path.join(directory, path.filename(source))
        if os.isdir(source) and not os.islink(source) then
            for _, file in ipairs(os.files(path.join(source, "**"))) do
                self:record(path.join(installed, path.relative(file, source)))
            end
        else
            self:record(installed)
        end
    end

    function owned:write(file, contents)
        io.writefile(file, contents)
        self:record(file)
    end

    function owned:save()
        local lines = {prefix}
        local names = table.keys(entries)
        table.sort(names)
        for _, name in ipairs(names) do
            table.insert(lines, entries[name] .. "\t" .. name)
        end
        os.mkdir(path.directory(filename))
        io.writefile(filename, table.concat(lines, "\n") .. "\n")
    end

    return owned
end

local function _safe_destination(prefix, relative)
    -- Do not follow an install subdirectory replaced by a symlink.
    if os.islink(prefix) then
        return
    end
    local dir = prefix
    for component in (relative:match("^(.*)/") or ""):gmatch("[^/]+") do
        dir = path.join(dir, component)
        if os.islink(dir) then
            return
        end
    end
    return path.join(prefix, relative)
end

function uninstall(target)
    local prefix, filename = _state(target)
    if not os.isfile(filename) then
        return
    end
    for relative, signature in pairs(_load(prefix, filename)) do
        local file = _safe_destination(prefix, relative)
        local current = file and _signature(file)
        if current == signature then
            os.rm(file)
        elseif current or not file then
            wprint("rime: keeping modified or redirected install file %s", relative)
        end
    end
    os.rm(filename)
end
