-- Use only verified binary wheels; Xmake unpacks the wheel without pip.
package("rime-clang-format")
    set_homepage("https://pypi.org/project/clang-format/23.1.8/")
    set_kind("binary")

    on_source(function (package)
        local wheels = {
            {"windows", "x64", "8a/e1/810fcf95de967f8c47a9bdbc0f40193da8f18682d330a4f808f9e6d7c177",
             "win_amd64",
             "3d78c191de383c77c5e43d7405e15a2851220a1e2b99fb8626033612556d35f7"},
            {"windows", "arm64", "c5/51/c8c63f50744e9fab00d38a9bcbc542eab436004e6f138ddaa4b7054f4b27",
             "win_arm64",
             "ebd4830a8c4c635ba2393be94d0c2dfe0e37865244489ca3e6d358c49dd8c95d"},
            {"linux", "x86_64", "1f/59/7b2f54f5ea4a46f6b89d9d514070202b5b75a7f7ca4c3da29376c1545bc3",
             "manylinux_2_27_x86_64.manylinux_2_28_x86_64",
             "c19d177badee30701cdfc7d943102a806bf8455bd5061efda2082f68752ef843"},
            {"linux", "arm64", "d5/c0/7d76834f44f2fbad0f71be3a8e97ce18b6b21b98878397b064d167721658",
             "manylinux_2_26_aarch64.manylinux_2_28_aarch64",
             "295ee5bbfbf2b6f7746656a424d78fbe9131bcd66939c686b4c0fdf790d618f5"},
            {"macosx", "x86_64", "b3/47/8878417bdf899c2c857ae7c355b3a3c872f25dbf3dd736f54b5921d80e7c",
             "macosx_10_9_x86_64",
             "ada3873a68da6f65e04727427c3bf3e4f46f5f22954716f1cf3b15ebfd58a321"},
            {"macosx", "arm64", "0b/89/ccf3e3ae9069052af3e4a5e464d473b94900cf4b287d60489e485d4a73b5",
             "macosx_11_0_arm64",
             "d2cf4a9b154dbd47f7524b534e2886a1e4b51f098257aac90a6e859155f08e83"},
        }
        for _, wheel in ipairs(wheels) do
            local arch = wheel[2]
            if package:is_plat(wheel[1]) and
               (package:is_arch(arch) or (arch == "arm64" and package:is_arch("aarch64"))) then
                package:set("urls", "https://files.pythonhosted.org/packages/" .. wheel[3] ..
                            "/clang_format-23.1.8-py2.py3-none-" .. wheel[4] .. ".whl",
                            {filename = "clang_format-23.1.8.zip"})
                package:add("versions", "23.1.8", wheel[5])
                return
            end
        end
        raise("No managed clang-format for %s/%s; see doc/build.md for system tool overrides.",
              package:plat(), package:arch())
    end)

    on_install(function (package)
        local exe = is_host("windows") and "clang-format.exe" or "clang-format"
        local bin = package:installdir("bin")
        os.mkdir(bin)
        os.cp(path.join("clang_format", "data", "bin", exe), bin)
        if not is_host("windows") then
            os.vrunv("chmod", {"+x", path.join(bin, exe)})
        end
        local licenses = os.files("clang_format-23.1.8.dist-info/licenses/**")
        for _, file in ipairs(licenses) do
            os.cp(file, package:installdir("licenses"))
        end
    end)

    on_test(function (package)
        local exe = is_host("windows") and "clang-format.exe" or "clang-format"
        os.vrunv(package:installdir("bin", exe), {"--version"})
    end)
package_end()
