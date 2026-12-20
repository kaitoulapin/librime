-- Verified binary-only wheels, installed by Xmake without pip.
function rime_define_clang_wheel(tool, version, wheels)
    local module = tool:gsub("-", "_")
    local stem = module .. "-" .. version
    package("rime-" .. tool)
        set_homepage("https://pypi.org/project/" .. tool .. "/" .. version .. "/")
        set_kind("binary")

        on_source(function (package)
            for _, wheel in ipairs(wheels) do
                local arch = wheel[2]
                if package:is_plat(wheel[1]) and
                   (package:is_arch(arch) or (arch == "arm64" and package:is_arch("aarch64"))) then
                    package:set("urls", "https://files.pythonhosted.org/packages/" .. wheel[3] ..
                                "/" .. stem .. "-py2.py3-none-" .. wheel[4] .. ".whl",
                                {filename = stem .. ".zip"})
                    package:add("versions", version, wheel[5])
                    return
                end
            end
            raise("No managed %s for %s/%s; see doc/build.md for system tool overrides.",
                  tool, package:plat(), package:arch())
        end)

        on_install(function (package)
            local data = path.join(module, "data")
            for _, dir in ipairs({"bin", "lib"}) do
                local source = path.join(data, dir)
                if os.isdir(source) then
                    os.cp(source, package:installdir())
                end
            end
            if not is_host("windows") then
                for _, exe in ipairs(os.files(package:installdir("bin", "*"))) do
                    os.vrunv("chmod", {"+x", exe})
                end
            end
            local licenses = path.join(stem .. ".dist-info", "licenses")
            if os.isdir(licenses) then
                os.cp(licenses, package:installdir())
            end
        end)

        on_test(function (package)
            local suffix = is_host("windows") and ".exe" or ""
            os.vrunv(package:installdir("bin", tool .. suffix), {"--version"})
            if tool == "clang-tidy" then
                assert(os.isfile(package:installdir("bin", "run-clang-tidy.py")))
                assert(os.isdir(package:installdir("lib", "clang")))
                os.vrunv(package:installdir("bin", "clang-apply-replacements" .. suffix), {"--version"})
            end
        end)
    package_end()
end
