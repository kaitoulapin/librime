task("lint")
    set_category("plugin")
    set_menu {
        usage = "xmake lint [options]",
        description = "Check first-party C++ formatting (or apply it with --fix)",
        options = {
            {nil, "fix", "k", nil, "Apply formatting; edits the checked files"},
            {nil, "list-files", "k", nil, "Print the files that would be checked"},
            {nil, "clang-format", "kv", nil, "Path to the clang-format executable"},
        },
    }
    on_run(function()
        import("core.base.option")
        import("lib.detect.find_tool")
        local projectdir = os.projectdir()
        local extensions = {[".cc"] = true, [".cpp"] = true, [".cxx"] = true,
                            [".h"] = true, [".hpp"] = true}
        local files = {}
        for _, dir in ipairs({"plugins", "sample", "src", "test", "tools"}) do
            -- First-party files in plugins/ are at its root. Do not walk third-party trees.
            local pattern = dir == "plugins" and "*" or "**"
            for _, file in ipairs(os.files(path.join(projectdir, dir, pattern))) do
                if extensions[path.extension(file)] then
                    table.insert(files, path.unix(path.relative(file, projectdir)))
                end
            end
        end
        table.sort(files)
        if option.get("list-files") then
            for _, file in ipairs(files) do
                print(file)
            end
            return
        end

        local program = option.get("clang-format")
        if not program then
            local tool = find_tool("clang-format")
            if not tool then
                local major = io.readfile(path.join(projectdir, "xmake/lint/llvm-major.txt")):trim()
                raise("clang-format not found; install clang-format %s (the CI version) or pass --clang-format", major)
            end
            program = tool.program
        end
        os.execv(program, {"--version"})
        local function run_batch(arguments)
            local code, err = os.execv(program, arguments, {curdir = projectdir, try = true})
            if code == nil then
                raise("could not launch clang-format: %s", err or "unknown reason")
            elseif code ~= 0 then
                raise("clang-format check failed (exit %d)", code)
            end
        end
        local flags = option.get("fix") and {"--verbose", "-i"} or {"--verbose", "-Werror", "--dry-run"}
        local args = table.copy(flags)
        local length = 0
        for _, file in ipairs(files) do
            -- Keep batches below the Windows process command-line limit.
            if length + #file + 3 > 12000 and #args > #flags then
                run_batch(args)
                args = table.copy(flags)
                length = 0
            end
            table.insert(args, file)
            length = length + #file + 3
        end
        if #args > #flags then
            run_batch(args)
        end
    end)
