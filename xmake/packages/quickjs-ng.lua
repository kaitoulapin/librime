-- Same release as the pinned librime-js submodule (1be9d97).
package("quickjs-ng")
    set_homepage("https://github.com/quickjs-ng/quickjs")
    set_description("QuickJS-NG with its synchronous std/os modules")
    set_license("MIT")
    add_urls("https://github.com/quickjs-ng/quickjs/archive/refs/tags/v$(version).tar.gz")
    add_versions("0.19.0", "99e20b45dc75293abad3a795957de1a5302e16bdbc707c93550aaf20c9891baf")
    add_links("qjs")
    add_deps("cmake", {kind = "binary"})
    if is_plat("linux") then
        add_syslinks("m", "dl", "pthread")
    elseif is_plat("bsd") then
        add_syslinks("m", "pthread")
    elseif is_plat("android") then
        add_syslinks("m", "dl")
    end
    on_install(function (package)
        -- Build only the library, using upstream's compiler/platform checks.
        os.mkdir("rime-cmake")
        io.writefile("rime-cmake/CMakeLists.txt", [[
cmake_minimum_required(VERSION 3.25)
project(rime_quickjs LANGUAGES C)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(QJS_BUILD_LIBC ON CACHE BOOL "" FORCE)
set(QJS_ENABLE_INSTALL OFF CACHE BOOL "" FORCE)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
add_subdirectory(.. quickjs EXCLUDE_FROM_ALL)
add_custom_target(rime_qjs ALL DEPENDS qjs)
install(TARGETS qjs ARCHIVE DESTINATION lib)
install(FILES ../quickjs.h ../quickjs-libc.h DESTINATION include)
install(FILES ../LICENSE DESTINATION share/licenses/quickjs-ng)
]])
        os.cd("rime-cmake")
        import("package.tools.cmake").install(package, {
            "-DCMAKE_POLICY_DEFAULT_CMP0091=NEW",
            "-DCMAKE_BUILD_TYPE=" .. (package:is_debug() and "Debug" or "Release"),
        })
    end)
    on_test(function (package)
        assert(package:has_cfuncs({"JS_NewRuntime", "js_init_module_std", "js_init_module_os"},
                                  {includes = {"quickjs.h", "quickjs-libc.h"}}))
    end)
package_end()
