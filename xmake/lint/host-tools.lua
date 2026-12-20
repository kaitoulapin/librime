import("private.action.require.impl.install_packages")

-- As in Xmake's own format task, install from the task, not add_requires().
-- This keeps lint tools out of configure/build and selects the host, not the
-- architecture currently configured for the librime target.
function install(name, version)
    local requirement = "rime-" .. name .. " " .. version
    local extra = {[requirement] = {host = true, system = false}}
    for _, instance in ipairs(install_packages({requirement}, {requires_extra = extra})) do
        if instance:name() == "rime-" .. name then
            return instance:installdir()
        end
    end
    raise("Could not install %s", requirement)
end

function executable(name, version)
    local exe = is_host("windows") and (name .. ".exe") or name
    local program = path.join(install(name, version), "bin", exe)
    assert(os.isfile(program), "Missing managed tool: " .. program)
    return program
end
