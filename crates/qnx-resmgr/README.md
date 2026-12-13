# qnx-resmgr

QNX 8.0 resource managers in safe Rust: implement a trait, get a `/dev` path that
`cat` and C programs can open.

```rust
use qnx_resmgr::{Device, ResourceManager};

struct Hello;

impl Device for Hello {
    fn read(&self) -> qnx_ipc::Result<Vec<u8>> {
        Ok(b"hello from Rust\n".to_vec())
    }
}

fn main() -> qnx_ipc::Result<()> {
    ResourceManager::new("/dev/hello")?.run(Hello)
}
```

After this runs on QNX 8.0, `cat /dev/hello` prints `hello from Rust`. `Device` also
has `write` and `devctl`, each open file reads its own snapshot of the content, and a
panicking device gives its client `EIO` while the manager keeps serving.

Builds for `x86_64-pc-nto-qnx800` with QNX's Rust toolchain. The bindings in
[`qnx-ipc-sys`](https://crates.io/crates/qnx-ipc-sys) are generated at build time from
the QNX SDP 8.0 headers, so building needs an installed SDP (`QNX_TARGET` set by
`qnxsdp-env.sh`).

- Repository, demo and full build instructions: <https://github.com/jakethehoffer/qnx-ipc>
- API reference: <https://jakethehoffer.github.io/qnx-ipc/api/qnx_resmgr/>
- Step-by-step codelab: [Write a QNX resource manager in Rust](https://jakethehoffer.github.io/qnx-ipc/codelabs-site/write-qnx-resource-manager-rust/)

Licensed under Apache-2.0.
