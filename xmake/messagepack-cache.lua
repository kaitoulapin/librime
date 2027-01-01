-- Internal Rust static library; consumers of the installed SDK do not need Cargo.
local rust_arches = {
    x64 = "x86_64", x86_64 = "x86_64", x86 = "i686", i386 = "i686", i686 = "i686",
    arm64 = "aarch64", aarch64 = "aarch64", ["arm64-v8a"] = "aarch64",
    ["armeabi-v7a"] = "armv7", riscv64 = "riscv64"
}

rule("rime.messagepack_cache")
    on_config(function (target)
        local arch = rust_arches[target:arch()]
        local triple, libraries, msvc
        if target:is_plat("windows") and target:has_tool("cc", "cl", "clang_cl") then
            msvc = true
            triple = arch and arch .. "-pc-windows-msvc"
            assert(not is_mode("debug"), "messagepack_cache: Windows MTd builds require --messagepack_cache=n")
            libraries = {"advapi32", "bcrypt", "userenv", "ntdll", "ws2_32", "kernel32", "synchronization", "dbghelp"}
        elseif target:is_plat("mingw") then
            triple = arch and arch .. "-pc-windows-gnu"
            libraries = {"advapi32", "bcrypt", "userenv", "ntdll", "ws2_32", "kernel32", "synchronization", "dbghelp"}
        elseif target:is_plat("linux") then
            triple = arch and arch .. "-unknown-linux-gnu"
            libraries = {"gcc_s", "util", "rt", "pthread", "m", "dl"}
        elseif target:is_plat("macosx") then
            triple = arch and arch .. "-apple-darwin"
            libraries = {"System", "m"}
        elseif target:is_plat("bsd") and is_host("bsd") then
            triple = arch and arch .. "-unknown-freebsd"
            libraries = {"execinfo", "pthread", "gcc_s", "m", "rt", "util", "kvm", "memstat", "procstat", "devstat"}
        elseif target:is_plat("android") then
            triple = arch and (arch == "armv7" and "armv7-linux-androideabi" or arch .. "-linux-android")
            libraries = {"dl", "log", "unwind", "m"}
        end
        assert(triple, "messagepack_cache: unsupported Rust target " .. target:plat() .. "/" .. target:arch())
        local dir = path.absolute(path.join(get_config("builddir"), "config-cache-rust"))
        local libdir = path.join(dir, triple, "release")
        local archive = path.join(libdir, msvc and "rime_config_cache.lib" or "librime_config_cache.a")
        target:data_set("rime.cache.triple", triple)
        target:data_set("rime.cache.dir", dir)
        target:data_set("rime.cache.archive", archive)
        target:add("includedirs", path.join(dir, triple, "include"))
        local static = target:kind() == "static"
        target:add("linkdirs", libdir, {public = static})
        target:add("links", "rime_config_cache", {public = static})
        target:add("syslinks", libraries, {public = static})
        if not static and target:is_plat("linux", "bsd", "android") then
            target:add("shflags", "-Wl,--exclude-libs,librime_config_cache.a", {force = true})
        end
    end)
    before_build(function (target)
        import("lib.detect.find_tool")
        local cargo = find_tool("cargo")
        assert(cargo, "Cargo is required to build the MessagePack cache; use --messagepack_cache=n to disable it")
        local triple = target:data("rime.cache.triple")
        local dir = target:data("rime.cache.dir")
        local key = triple:gsub("-", "_")
        local envs = {RIME_CACHE_INCLUDE_DIR = path.join(dir, triple, "include")}
        -- Xmake resolves the target compiler and VS SDK; let cc-rs compile the
        -- CXX bridge for that same architecture and C++ ABI.
        for _, tc in ipairs(target:toolchains()) do
            for name, value in pairs(tc:runenvs() or {}) do
                envs[name] = value
            end
        end
        if envs.PATH then
            envs.PATH = path.joinenv(table.join(path.splitenv(envs.PATH), path.splitenv(os.getenv("PATH") or "")))
        end
        envs["CC_" .. key] = target:tool("cc")
        envs["CXX_" .. key] = target:tool("cxx")
        if triple:endswith("-msvc") then
            envs.RUSTFLAGS = ((os.getenv("RUSTFLAGS") or "") .. " -C target-feature=+crt-static"):trim()
        elseif not target:is_plat("macosx") then
            envs["AR_" .. key] = target:tool("ar")
        end
        if target:is_plat("android") then
            local ndk = target:toolchain("ndk")
            local api = assert(ndk and ndk:config("ndk_sdkver"), "messagepack_cache: Android NDK API level is unknown")
            local clang_triple = triple:gsub("^armv7-", "armv7a-") .. tostring(api)
            -- cc-rs receives a concrete API-level target; Xmake's toolchain
            -- already chooses the NDK sysroot and runtime at the final link.
            local flags = "--target=" .. clang_triple
            envs["CFLAGS_" .. key] = flags
            envs["CXXFLAGS_" .. key] = flags
            envs["CXXSTDLIB_" .. key] = ""
        elseif has_config("asan") or has_config("ubsan") or has_config("tsan") then
            local checks = has_config("tsan") and "thread" or
                (has_config("asan") and (has_config("ubsan") and "address,undefined" or "address") or "undefined")
            local flags = "-fsanitize=" .. checks .. " -fno-omit-frame-pointer"
            envs["CFLAGS_" .. key] = flags
            envs["CXXFLAGS_" .. key] = flags
        end
        os.vrunv(cargo.program, {"build", "--locked", "--release", "--manifest-path",
            path.join(os.projectdir(), "src-rs/config-cache/Cargo.toml"),
            "--target", triple, "--target-dir", dir}, {envs = envs})
    end)
rule_end()
