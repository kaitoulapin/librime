use std::{env, fs, path::PathBuf};

fn main() {
    let mut bridge = cxx_build::bridge("src/ffi.rs");
    bridge.std("c++17");
    if env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("msvc") {
        bridge.flag("/EHsc");
    }
    bridge.compile("rime-config-cache-cxx");

    // cxx-build's target/cxxbridge convenience directory uses best-effort
    // symlinks. Export real headers from the canonical Cargo OUT_DIR instead.
    println!("cargo:rerun-if-env-changed=RIME_CACHE_INCLUDE_DIR");
    if let Some(include_dir) = env::var_os("RIME_CACHE_INCLUDE_DIR") {
        let generated = PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("cxxbridge/include");
        let include_dir = PathBuf::from(include_dir);
        for relative in ["rime-config-cache/src/ffi.rs.h", "rust/cxx.h"] {
            let destination = include_dir.join(relative);
            let contents = fs::read(generated.join(relative)).expect("read generated CXX header");
            fs::create_dir_all(destination.parent().unwrap())
                .expect("create CXX include directory");
            if fs::read(&destination).ok().as_deref() != Some(contents.as_slice()) {
                fs::write(&destination, contents).expect("export generated CXX header");
            }
            println!("cargo:rerun-if-changed={}", destination.display());
        }
    }
    println!("cargo:rerun-if-changed=src/ffi.rs");
}
