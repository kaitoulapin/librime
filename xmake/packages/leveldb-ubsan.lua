-- UBSan's vptr checks need RTTI from the LevelDB classes linked by librime.
-- Leave the standard package alone in non-UBSan builds.
package("leveldb")
    set_homepage("https://github.com/google/leveldb")
    set_description("LevelDB with RTTI for the UBSan build")
    set_license("BSD-3-Clause")
    add_urls("https://github.com/google/leveldb/archive/refs/tags/$(version).tar.gz")
    add_versions("1.23", "9a37f8a6174f09bd622bc723b55881dc541cd50747cbd08831c2a82d620f6d76")
    add_configs("rime_rtti", {description = "Generate LevelDB RTTI for UBSan", default = true, type = "boolean"})
    add_deps("cmake", {kind = "binary"})
    add_deps("snappy")

    on_load(function (package)
        if package:is_plat("linux", "bsd") then
            package:add("syslinks", "pthread")
        end
    end)
    on_install(function (package)
        local cmake_file = "CMakeLists.txt"
        local upstream = [[set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -fno-rtti")]]
        local with_rtti = [[set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -frtti")]]
        assert(package:config("rime_rtti") and io.readfile(cmake_file):find(upstream, 1, true),
            "LevelDB RTTI recipe needs to be checked against this source version")
        io.replace(cmake_file, upstream, with_rtti, {plain = true})
        import("package.tools.cmake").install(package, {
            "-DCMAKE_BUILD_TYPE=" .. (package:is_debug() and "Debug" or "Release"),
            "-DLEVELDB_BUILD_TESTS=OFF",
            "-DLEVELDB_BUILD_BENCHMARKS=OFF",
            "-DBUILD_SHARED_LIBS=OFF",
        })
    end)
    on_test(function (package)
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
    end)
package_end()
