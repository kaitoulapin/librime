//! Internal compiled configuration cache. The codec and storage layers are
//! independent of the C++ bridge.

mod codec;
mod ffi;
mod model;
mod storage;

pub(crate) type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
