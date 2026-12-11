//! The library of this package, which the binaries in src/bin/ can use as `src::...`. Cargo builds src/lib.rs as the library with no entry in Cargo.toml.

pub mod cgreet;
pub mod greeting;
pub mod rpc;
pub mod rpcgreet;
