includes("opencc-package.lua")

if is_config("deps", "managed") then
    -- Keep these versions aligned with the revisions documented in doc/build.md.
    -- Packages are built from source for the active toolchain, runtime and mode;
    -- a precompiled library from another ABI is never substituted.
    if is_host("macosx") then
        -- OpenCC only needs Python to compile dictionary data. The upstream
        -- source package currently fails to build its ssl module on macOS
        -- runners, where a usable system Python is already available.
        add_requires("python 3.12.10", {system = true, kind = "binary"})
    end
    add_requires("boost 1.92.0", {
        configs = {shared = false, cmake = true,
                   regex = true, uuid = true, filesystem = true},
    })
    add_requires("leveldb 1.23", {configs = {shared = false}})
    add_requires("yaml-cpp 0.9.0", {configs = {shared = false}})
    add_requires("marisa v0.3.1", {configs = {shared = false}})
    add_requires("opencc 1.4.2", {system = false, configs = {shared = false}})
    add_requires("utfcpp v4.0.9", {configs = {shared = false}})

    if has_config("tests") then
        add_requires("gtest v1.18.0", {configs = {shared = false, gmock = false, main = false}})
    end
end
