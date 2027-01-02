function rime_default_plugins()
    return "lua,octagram,predict,js"
end

function rime_parse_plugins(value)
    local registry = {lua = true, octagram = true, predict = true, charcode = true, js = true}
    local selected, seen = {}, {}
    if value ~= "none" then
        for name in (value .. ","):gmatch("([^,]*),") do
            name = name:match("^%s*(.-)%s*$")
            if not registry[name] then
                return {}, {}, "invalid plugin '" .. name ..
                               "'; use lua,octagram,predict,charcode,js or none"
            end
            if seen[name] then
                return {}, {}, "duplicate plugin '" .. name .. "'"
            end
            seen[name] = true
            table.insert(selected, name)
        end
    end
    return selected, seen
end
