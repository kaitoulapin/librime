-- Select prefix-relative directories at configure time: linker paths and SDK
-- metadata must describe the same layout that Xmake's installer uses.
function layout()
    local function dir(option)
        local value = get_config(option)
        assert(type(value) == "string" and value ~= "" and
            not value:find("\\", 1, true) and not value:match('[:;"$%c]') and not path.is_absolute(value),
            "--" .. option .. " must be a relative directory under the prefix")
        for component in value:gmatch("[^/]+") do
            assert(component ~= "..", "--" .. option .. " must stay inside the install prefix")
        end
        return path.unix(path.normalize(value))
    end
    local bin, lib, include, data =
        dir("install_bindir"), dir("install_libdir"), dir("install_includedir"), dir("install_datadir")
    local rimedata = path.unix(path.join(data, dir("rime_data_dir")))
    return {
        bindir = bin, libdir = lib, includedir = include, datadir = data,
        rimedata = rimedata,
        openccdir = path.unix(path.join(is_plat("macosx") and data or rimedata, "opencc")),
        plugindir = path.unix(path.join(lib, dir("rime_plugins_dir"))),
    }
end

function relative(from, to)
    local root = os.projectdir()
    local relative = path.unix(path.relative(path.join(root, to), path.join(root, from)))
    return relative == "" and "." or relative
end

function rpath(origin, from, to)
    local relative = relative(from, to)
    return relative == "." and origin or origin .. "/" .. relative
end

function opencc(target, owned)
    local opencc = target:pkg("opencc")
    if not opencc or not is_config("deps", "managed") then
        return
    end
    local dictdir = path.join(opencc:installdir(), "share", "opencc")
    assert(os.isfile(path.join(dictdir, "t2s.json")), "Managed OpenCC has no installed dictionaries")
    local dest = target:installdir(layout().openccdir)
    os.mkdir(dest)
    for _, file in ipairs(os.match(path.join(dictdir, "*"), "a")) do
        owned:copy(file, dest)
    end
end
