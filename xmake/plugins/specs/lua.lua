function specification()
    return {
        repository = "hchunhui/librime-lua",
        revision = "e4f42df4b6fe12c448926cf6d0a46fe594d92d9f",
        thirdparty = "9e5bb71db1544913f8005dadc3df8439c00d08b7",
        includes = {"thirdparty/lua5.4", "src", "src/lib"},
        sources = {"src/*.cc", "src/lib/*.cc", "src/lib/*.c"},
    }
end
