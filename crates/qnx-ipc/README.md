# qnx-native-ipc

Safe Rust for QNX 8.0 native message passing: channels, typed messages, pulses,
pulse timers, named channels, and send and receive timeouts.

Add it as `qnx-native-ipc = "0.1"` and import it as `qnx_ipc` (the library is part of the
[qnx-ipc](https://github.com/jakethehoffer/qnx-ipc) project).

```rust
#[repr(C)]
#[derive(Debug, Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct Ping { n: u32 }
impl Message for Ping { const KIND: u16 = 0x201; }

// server: Channel::new(..)?.serve(&mut buf, &mut handler), where the handler does
let ping: Ping = req.decode()?;
req.reply(&Pong { n: ping.n + 1 })?;

// client
let pong: Pong = conn.send(&Ping { n: 41 })?;
```

Every kernel object is released in its owner's `Drop`. A received `Request` can be
answered at most once. If it is dropped unanswered the client gets `ENOSYS`, and if
the handler panics inside `Channel::serve` the client gets `EIO` while the server
keeps serving. Messages are plain data behind a 4-byte header, so C programs speak
the same protocol.

Builds for `x86_64-pc-nto-qnx800` with QNX's Rust toolchain. The bindings in
[`qnx-ipc-sys`](https://crates.io/crates/qnx-ipc-sys) are generated at build time from
the QNX SDP 8.0 headers, so building needs an installed SDP (`QNX_TARGET` set by
`qnxsdp-env.sh`).

- Repository, demo and full build instructions: <https://github.com/jakethehoffer/qnx-ipc>
- API reference: <https://jakethehoffer.github.io/qnx-ipc/api/qnx_ipc/>
- Resource managers in safe Rust: [`qnx-resmgr`](https://crates.io/crates/qnx-resmgr)

Licensed under Apache-2.0.
