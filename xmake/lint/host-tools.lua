import("private.action.require.impl.install_packages")
import("lib.detect.find_tool")

-- Install from the task, not add_requires(), to keep lint tools out of
-- the target graph. Packages run on the host even when cross-compiling.
local function _install(package_name, version)
    local requirement = package_name .. " " .. version
    local extra = {[requirement] = {host = true, system = false}}
    for _, instance in ipairs(install_packages({requirement}, {requires_extra = extra})) do
        if instance:name() == package_name then
            return instance:installdir()
        end
    end
    raise("Could not install %s", requirement)
end

function executable(name, version)
    local exe = is_host("windows") and (name .. ".exe") or name
    local program = path.join(_install("rime-" .. name, version), "bin", exe)
    assert(os.isfile(program), "Missing managed tool: " .. program)
    return program
end

function python()
    for _, name in ipairs({"python3", "python"}) do
        local tool = find_tool(name, {check = function(program)
            os.vrunv(program, {"-c", "import sys; sys.exit(sys.version_info < (3, 10))"})
        end})
        if tool then
            return tool.program
        end
    end
    local package_name = is_host("windows") and "python" or "rime-python"
    local prefix = _install(package_name, "3.14.3")
    for _, relative in ipairs({"bin/python.exe", "python.exe", "bin/python3"}) do
        local program = path.join(prefix, relative)
        if os.isfile(program) then
            return program
        end
    end
    raise("Could not find the managed Python interpreter")
end
