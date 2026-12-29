-- Only the Android Charcode build needs a different Boost recipe. The
-- NDK exposes iconv declarations from API 28; use the managed GNU iconv
-- header and library together, even when targeting older Android releases.
package("rime-boost-android")
    set_homepage("https://www.boost.org/")
    set_description("Boost with explicit Android GNU iconv dependency")
    set_license("BSL-1.0")
    add_urls("https://github.com/boostorg/boost/releases/download/boost-$(version)/boost-$(version)-cmake.tar.gz")
    add_versions("1.92.0", "f51707c27359a0df0cac1beada86de31bb5eed5e8285592dadec384df99c2984")
    add_deps("cmake", {kind = "binary"})
    add_deps("libiconv 1.18", {system = false, configs = {shared = false}})

    on_install("android", function (package)
        local iconv = assert(package:dep("libiconv"), "missing managed target libiconv")
        local include = iconv:installdir("include")
        local library = iconv:installdir("lib", "libiconv.a")
        assert(os.isfile(path.join(include, "iconv.h")) and os.isfile(library),
            "Android Boost.Locale requires matching GNU libiconv headers and archive")

        -- Match xmake-repo's Boost 1.92.0 source-group workaround.
        local file = "libs/locale/CMakeLists.txt"
        local marker = "set(sources_inc ${sources})"
        assert(io.readfile(file):find(marker, 1, true), "Boost.Locale recipe no longer matches")
        io.replace(file, marker, marker .. '\nlist(REMOVE_ITEM sources_inc "${CMAKE_CURRENT_SOURCE_DIR}/include/boost/locale.hpp")',
            {plain = true})

        -- Leave all header-only modules available while building the same
        -- compiled libraries as the normal Boost + Charcode configuration.
        local excluded = {"wave", "url", "type_erasure", "timer", "test", "stacktrace",
            "program_options", "process", "nowide", "log", "json", "iostreams", "mpi",
            "python", "graph", "serialization", "random", "fiber", "coroutine", "contract",
            "cobalt", "context", "spirit"}
        import("package.tools.cmake").install(package, {
            "-DBOOST_INSTALL_LAYOUT=system",
            "-DBUILD_SHARED_LIBS=OFF",
            "-DBOOST_EXCLUDE_LIBRARIES=" .. table.concat(excluded, ";"),
            "-DBOOST_ENABLE_MPI=OFF",
            "-DBOOST_ENABLE_PYTHON=OFF",
            "-DCMAKE_CXX_STANDARD=17",
            "-DBOOST_LOCALE_ENABLE_ICU=OFF",
            "-DBOOST_LOCALE_ENABLE_ICONV=ON",
            "-DIconv_IS_BUILT_IN=FALSE",
            "-DIconv_INCLUDE_DIR=" .. path.unix(include),
            "-DIconv_LIBRARY=" .. path.unix(library),
        })

        -- Static archive ordering follows the Boost dependency graph.
        package:add("links", "boost_locale", "boost_filesystem", "boost_thread",
            "boost_date_time", "boost_container", "boost_chrono", "boost_charconv", "boost_atomic")
    end)

    on_test(function (package)
        assert(package:check_cxxsnippets({test = [[
            #include <boost/locale/encoding.hpp>
            void test() {
                auto converted = boost::locale::conv::between("abc", "UTF-8", "UTF-8");
            }
        ]]}, {configs = {languages = "c++17"}}),
            "Android Boost.Locale with GNU iconv must compile and link")
    end)
package_end()
