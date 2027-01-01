-- Optional internal Rust static library; no consumer-side Cargo dependency.
rule("rime.messagepack_cache")
    on_config(function (target)
        if not target:is_plat("windows") or not target:has_tool("cc", "cl") or
           not target:is_arch("x64") or target:kind() ~= "shared" or
           has_config("separate_libs") or not is_mode("release") then
            raise("messagepack_cache experiment currently supports Windows x64 MSVC shared release builds")
        end
        local dir = path.absolute(path.join(get_config("builddir"), "config-cache-rust"))
        local triple = "x86_64-pc-windows-msvc"
        target:add("includedirs", path.join(dir, triple, "cxxbridge"))
        target:add("linkdirs", path.join(dir, triple, "release"))
        target:add("links", "rime_config_cache")
        target:add("syslinks", "advapi32", "bcrypt", "userenv", "ntdll", "ws2_32", "kernel32", "synchronization")
    end)
    before_build(function (target)
        import("lib.detect.find_tool")
        local cargo = find_tool("cargo")
        assert(cargo, "Cargo is required to build the MessagePack cache")
        local dir = path.absolute(path.join(get_config("builddir"), "config-cache-rust"))
        os.vrunv(cargo.program, {"build", "--locked", "--release", "--manifest-path",
            path.join(os.projectdir(), "src-rs/config-cache/Cargo.toml"),
            "--target", "x86_64-pc-windows-msvc", "--target-dir", dir},
            {envs = {RUSTFLAGS = "-C target-feature=+crt-static"}})
    end)
rule_end()
