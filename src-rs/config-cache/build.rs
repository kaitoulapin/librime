fn main() {
    cxx_build::bridge("src/ffi.rs")
        .std("c++17")
        .compile("rime-config-cache-cxx");
    println!("cargo:rerun-if-changed=src/ffi.rs");
}
