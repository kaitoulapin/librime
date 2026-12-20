-- Python's run-clang-tidy uses native absolute paths. Allow either slash
-- spelling so its filter also works with databases generated on Windows.
local function _path_regex(file)
    return (path.unix(file):gsub(".", function(char)
        if char == "/" then
            return "[/\\\\]"
        elseif (".^$*+?()[]{}|"):find(char, 1, true) then
            return "\\" .. char
        end
        return char
    end))
end

task("tidy")
    set_category("plugin")
    set_menu {
        usage = "xmake tidy [options]",
        description = "Run clang-tidy with the active Xmake compilation database",
        options = {
            {nil, "prepare", "k", nil, "Generate the database and validate .clang-tidy only"},
            {nil, "fix", "k", nil, "Apply fixes and format; edits the checked files"},
            {nil, "database-dir", "kv", "build-tidy", "Directory for compile_commands.json"},
            {nil, "source", "kv", nil, "Check just this source file from the database"},
            {nil, "clang-tidy", "kv", nil, "Path to clang-tidy"},
            {nil, "run-clang-tidy", "kv", nil, "Path to run-clang-tidy or its Python script"},
        },
    }
    on_run(function()
        import("core.base.option")
        import("core.project.task")
        import("lib.detect.find_tool")
        import("lib.detect.find_file")
        local root = os.projectdir()
        local fix = option.get("fix")
        local prepare = option.get("prepare")
        if fix and prepare then
            raise("--prepare and --fix cannot be combined")
        end

        local clang = option.get("clang-tidy")
        if not clang then
            local tool = find_tool("clang-tidy")
            clang = tool and tool.program
        end
        if not clang then
            raise("clang-tidy not found; install the LLVM tools or pass --clang-tidy")
        end

        local output = path.absolute(option.get("database-dir") or "build-tidy", root)
        os.mkdir(output)
        task.run("project", {kind = "compile_commands", lsp = "clangd", outputdir = output})
        assert(os.isfile(path.join(output, "compile_commands.json")),
               "Xmake did not export compile_commands.json")
        os.execv(clang, {"--verify-config"}, {curdir = root})
        os.execv(clang, {"--version"}, {curdir = root})
        if prepare then
            return
        end

        local runner = option.get("run-clang-tidy")
        if not runner then
            local driver = find_tool("run-clang-tidy")
            runner = driver and driver.program or find_file("run-clang-tidy.py", {path.directory(clang)})
        end
        if not runner then
            raise("run-clang-tidy not found; install the LLVM tools or pass --run-clang-tidy")
        end

        local separator = "[/\\\\]"
        local filter = "^" .. _path_regex(root) .. separator ..
            "(?!(?:deps|\\.xmake)" .. separator ..
            "|plugins" .. separator .. "[^/\\\\]+" .. separator .. ")"
        local source = option.get("source")
        if source then
            local requested = path.unix(path.absolute(source, root))
            local function comparable(file)
                return is_host("windows") and file:lower() or file
            end
            local json = import("core.base.json")
            local entries = json.loadfile(path.join(output, "compile_commands.json"))
            local found = false
            for _, entry in ipairs(entries) do
                if comparable(path.unix(path.absolute(entry.file, entry.directory))) == comparable(requested) then
                    found = true
                    break
                end
            end
            if not found then
                raise("clang-tidy source is not in the Xmake compilation database: %s", source)
            end
            filter = "^" .. _path_regex(requested) .. "$"
        end
        if is_host("windows") then
            filter = "(?i)" .. filter
        end
        local args = {"-p", output, "-clang-tidy-binary", clang, "-source-filter=" .. filter}
        if fix then
            table.join2(args, {"-fix", "-format"})
        else
            table.join2(args, {"-quiet", "-warnings-as-errors=*"})
        end
        local program = runner
        if runner:endswith(".py") then
            local python = find_tool("python3") or find_tool("python")
            if not python then
                raise("Python is required to run " .. runner)
            end
            program = python.program
            table.insert(args, 1, runner)
        end
        os.execv(program, args, {curdir = root})
    end)
