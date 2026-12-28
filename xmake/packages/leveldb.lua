-- Keep Snappy mandatory for managed builds: LevelDB 1.23's C linker
-- probe cannot link a C++ static Snappy archive on Unix.
package("leveldb")
    set_homepage("https://github.com/google/leveldb")
    set_description("LevelDB with required Snappy support")
    set_license("BSD-3-Clause")
    add_urls("https://github.com/google/leveldb/archive/refs/tags/$(version).tar.gz")
    add_versions("1.23", "9a37f8a6174f09bd622bc723b55881dc541cd50747cbd08831c2a82d620f6d76")
    -- Include this in the package identity to invalidate previously cached
    -- archives that could silently have been built without compression.
    add_configs("rime_snappy_native_probe", {description = "Require Snappy with native target link validation", default = true, type = "boolean"})
    add_configs("rime_rtti", {description = "Generate LevelDB RTTI for UBSan", default = false, type = "boolean"})
    add_deps("cmake", {kind = "binary"})
    add_deps("snappy 1.2.2", {system = false, configs = {shared = false}})

    on_load(function (package)
        if package:is_plat("linux", "bsd") then
            package:add("syslinks", "pthread")
        end
        if package:config("shared") then
            package:add("defines", "LEVELDB_SHARED_LIBRARY")
        end
    end)

    on_install(function (package)
        assert(package:config("rime_snappy_native_probe"), "managed LevelDB requires Snappy")
        local function replace(file, from, to)
            assert(io.readfile(file):find(from, 1, true),
                "LevelDB 1.23 recipe no longer matches " .. file)
            io.replace(file, from, to, {plain = true})
        end
        local cmake_file = "CMakeLists.txt"
        -- The package is mandatory, not an optional system feature. Avoid
        -- try_compile: Visual Studio may probe a Debug configuration against
        -- a Release archive. An actual build target shares LevelDB's mode,
        -- architecture, toolchain and runtime and fails at build time if the
        -- compression symbols cannot link.
        io.writefile("rime_snappy_probe.cc", [[
#include <snappy.h>
#include <cstring>

int main() {
    const char input[] = "rime";
    char compressed[64];
    char restored[sizeof(input)];
    size_t size = sizeof(compressed);
    snappy::RawCompress(input, sizeof(input), compressed, &size);
    return !snappy::RawUncompress(compressed, size, restored) ||
           std::memcmp(input, restored, sizeof(input)) != 0;
}
]])
        replace(cmake_file, [[check_library_exists(snappy snappy_compress "" HAVE_SNAPPY)]], [[
find_package(Snappy CONFIG REQUIRED PATHS "${RIME_SNAPPY_ROOT}"
  NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH)
set(HAVE_SNAPPY ON)
add_executable(rime_snappy_probe rime_snappy_probe.cc)
target_link_libraries(rime_snappy_probe PRIVATE Snappy::snappy)
]])
        replace(cmake_file, "target_link_libraries(leveldb snappy)",
            "target_link_libraries(leveldb Snappy::snappy)")
        replace("cmake/leveldbConfig.cmake.in", "@PACKAGE_INIT@", [[@PACKAGE_INIT@
include(CMakeFindDependencyMacro)
find_dependency(Snappy CONFIG)]])
        -- Preserve the two MSVC/clang-msabi compatibility fixes from the
        -- xmake-repo LevelDB recipe.
        replace("db/c.cc", [[#include "leveldb/write_batch.h"]], [[#include "leveldb/write_batch.h"

#if defined(_MSC_VER)
#define strdup _strdup
#endif]])
        replace("util/env_windows.cc", "#ifndef NOMINMAX", "#define _CRT_SECURE_NO_WARNINGS\n\n#ifndef NOMINMAX")
        if package:config("rime_rtti") then
            replace(cmake_file, [[set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -fno-rtti")]],
                [[set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -frtti")]])
        end

        local snappy = assert(package:dep("snappy"), "missing managed Snappy package")
        import("package.tools.cmake").install(package, {
            "-DCMAKE_BUILD_TYPE=" .. (package:is_debug() and "Debug" or "Release"),
            "-DCMAKE_TRY_COMPILE_CONFIGURATION=" .. (package:is_debug() and "Debug" or "Release"),
            "-DCMAKE_POLICY_DEFAULT_CMP0091=NEW",
            "-DLEVELDB_BUILD_TESTS=OFF",
            "-DLEVELDB_BUILD_BENCHMARKS=OFF",
            "-DBUILD_SHARED_LIBS=" .. (package:config("shared") and "ON" or "OFF"),
            "-DRIME_SNAPPY_ROOT=" .. path.unix(snappy:installdir()),
        })
    end)

    on_test(function (package)
        assert(package:check_cxxsnippets({test = [[
            #include <leveldb/db.h>
            void test() {
                leveldb::DB* db = nullptr;
                leveldb::Options options;
                leveldb::Status status = leveldb::DB::Open(options, "./test", &db);
                delete db;
            }
        ]]}, {configs = {languages = "c++17"}}))
        if package:config("rime_rtti") then
            assert(package:check_cxxsnippets({test = [[
                #include <leveldb/db.h>
                #include <leveldb/env.h>
                #include <leveldb/iterator.h>
                #include <typeinfo>
                void test() {
                    const std::type_info* volatile symbol = &typeid(leveldb::DB);
                    symbol = &typeid(leveldb::Env);
                    symbol = &typeid(leveldb::Iterator);
                    (void)symbol;
                }
            ]]}, {configs = {languages = "c++17"}}))
        end
    end)
package_end()
