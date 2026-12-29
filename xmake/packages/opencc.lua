-- Match the OpenCC submodule used by the CMake build.
package("opencc")
    set_homepage("https://github.com/BYVoid/OpenCC")
    set_description("Conversion between Traditional and Simplified Chinese")
    set_license("Apache-2.0")
    add_urls("https://github.com/BYVoid/OpenCC/releases/download/ver.$(version)/opencc-$(version)-opencc-src.tar.gz")
    add_versions("1.4.2", "164c19dc25217c1da98a13384f0ace5fb9fc570e7c2703072ffb715ecbace3e5")
    add_deps("cmake", {kind = "binary"})
    add_deps("marisa v0.3.1", {configs = {shared = false}})
    on_load(function (package)
        -- The dictionaries only need a host interpreter, not a Python SDK.
        local find_program = import("lib.detect.find_program")
        local function check_python(program)
            if path.unix(program):lower():find("/microsoft/windowsapps/", 1, true) then
                raise("not a real Python executable")
            end
            os.vrunv(program, {"-c", "import argparse, csv, json, pathlib, re, sys; assert sys.version_info >= (3, 8)"})
        end
        local opt = {check = check_python, cachekey = "rime-opencc"}
        local python = find_program("python3", opt) or find_program("python", opt)
        package:data_set("rime.host_python", python)
        if not python then
            if is_host("linux", "macosx", "bsd") then
                package:add("deps", "rime-python 3.14.3", {kind = "binary", host = true})
            else
                -- The Windows recipe installs a prebuilt host interpreter.
                package:add("deps", "python 3.x", {kind = "binary", host = true})
            end
        end
        if not package:config("shared") then
            package:add("defines", "Opencc_BUILT_AS_STATIC")
        end
        if package:is_cross() then
            package:add("deps", "opencc~host 1.4.2", {kind = "binary", host = true})
        end
    end)
    on_install(function (package)
        -- Use the same Marisa installation and CRT as librime.
        io.replace("src/CMakeLists.txt", "target_link_libraries(libopencc marisa)", [[
if(USE_SYSTEM_MARISA)
  find_path(MARISA_INCLUDE_DIR NAMES marisa.h)
  if(NOT MARISA_INCLUDE_DIR)
    message(FATAL_ERROR "Could not find marisa.h")
  endif()
  target_include_directories(libopencc PRIVATE "${MARISA_INCLUDE_DIR}")
  target_link_libraries(libopencc "$<BUILD_INTERFACE:${LIBMARISA}>" "$<INSTALL_INTERFACE:marisa>")
  target_link_directories(libopencc INTERFACE "$<INSTALL_INTERFACE:${DIR_LIBRARY}>")
else()
  target_link_libraries(libopencc marisa)
endif()
]], {plain = true})
        if package:is_cross() then
            -- Dictionary generation needs both native OpenCC tools, not target binaries.
            local host = package:dep("opencc")
            local suffix = is_subhost("windows") and ".exe" or ""
            local host_dict = path.unix(host:installdir("bin", "opencc_dict" .. suffix))
            local host_opencc = path.unix(host:installdir("bin", "opencc" .. suffix))
            assert(os.isfile(host_dict) and os.isfile(host_opencc),
                "cross-compiling OpenCC requires host opencc_dict and opencc")
            local converter = [[--opencc $<TARGET_FILE:${OPENCC_BIN}>]]
            assert(io.readfile("data/CMakeLists.txt"):find(converter, 1, true),
                "OpenCC recipe no longer matches the generated phrase command")
            io.replace("data/CMakeLists.txt", converter,
                "--opencc \"" .. host_opencc .. "\"", {plain = true})
            for _, indent in ipairs({"      ", "        "}) do
                io.replace("data/CMakeLists.txt",
                    "COMMAND\n" .. indent .. "${OPENCC_DICT_BIN}",
                    "COMMAND\n" .. indent .. "\"" .. host_dict .. "\"", {plain = true})
            end
        end
        local configs = {
            "-DCMAKE_BUILD_TYPE=" .. (package:is_debug() and "Debug" or "Release"),
            "-DCMAKE_INSTALL_LIBDIR=lib",
            "-DCMAKE_POLICY_DEFAULT_CMP0091=NEW",
            "-DBUILD_SHARED_LIBS=" .. (package:config("shared") and "ON" or "OFF"),
            "-DOPENCC_ENABLE_INSTALL=ON",
            "-DOPENCC_DICT_FORMAT=ocd2",
            "-DBUILD_OPENCC_JIEBA_PLUGIN=OFF",
            "-DBUILD_PYTHON=OFF",
            "-DUSE_SYSTEM_MARISA=ON",
        }
        local python = package:data("rime.host_python")
        if not python then
            local fallback = package:dep("rime-python") or package:dep("python")
            local executable = is_host("windows") and "python3.exe" or "python3"
            python = fallback and fallback:installdir("bin", executable)
        end
        assert(python and os.isfile(python), "OpenCC needs a host Python 3 interpreter")
        table.insert(configs, "-DPython3_EXECUTABLE=" .. path.unix(python))
        import("package.tools.cmake").install(package, configs)
    end)
    on_test(function (package)
        local dir = package:installdir("share", "opencc")
        local fixtures = {
            {"s2hkp.json", "光标", "游標"},
            {"hk2sp.json", "游標", "光标"},
        }
        local exe = package:is_plat("windows", "mingw") and "opencc.exe" or "opencc"
        for _, fixture in ipairs(fixtures) do
            local cfg = path.join(dir, fixture[1])
            assert(os.isfile(cfg), "missing OpenCC config: " .. cfg)
            if not package:is_cross() then
                local input, output = os.tmpfile(), os.tmpfile()
                io.writefile(input, fixture[2])
                os.vrunv(package:installdir("bin", exe), {"-c", cfg, "-i", input, "-o", output})
                assert(io.readfile(output):trim() == fixture[3],
                    "unexpected conversion from " .. fixture[1])
                os.tryrm(input, output)
            end
        end
    end)
package_end()
