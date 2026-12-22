-- Keep fork-only source fixes outside the tracked upstream tree.
rule("rime.restore_cleanup_patch")
    on_load(function(target)
        local root = os.projectdir()
        local source = "src/rime/lever/user_dict_manager.cc"
        local patch = path.join(root, "xmake/patches/user-dict-restore-cleanup.patch")
        local identity = hash.sha256(path.join(root, source)) .. "|" .. hash.sha256(patch)
        local cache = path.join(root, ".xmake", "rime-patched-sources", hash.strhash64(identity))
        local patched = path.join(cache, source)
        local stamp = path.join(cache, ".rime-ready")

        os.mkdir(cache)
        local lock = io.openlock(path.join(cache, ".lock"))
        lock:lock()
        try {
            function()
                if os.isfile(stamp) and os.isfile(patched) and
                   io.readfile(stamp):trim() == hash.sha256(patched) then
                    return
                end
                os.mkdir(path.directory(patched))
                -- Normalize checkout line endings for Git patch context.
                io.writefile(patched, (io.readfile(path.join(root, source)):gsub("\r\n", "\n")))
                local normalized = path.join(cache, ".source.patch")
                io.writefile(normalized, (io.readfile(patch):gsub("\r\n", "\n")))
                local relative = path.unix(path.relative(cache, root))
                os.vrunv("git", {"apply", "--no-index", "--directory=" .. relative, normalized},
                         {curdir = root})
                io.writefile(stamp, hash.sha256(patched) .. "\n")
            end,
            finally {
                function(ok, errors)
                    lock:unlock()
                    lock:close()
                    if not ok then
                        raise("rime: restore cleanup patch could not be applied: %s", errors)
                    end
                end
            }
        }
        target:add("files", patched)
    end)
rule_end()
