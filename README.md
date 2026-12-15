# qnx-ipc

Safe Rust for QNX 8.0 native message passing, pulses and resource managers.

Three crates: `qnx-ipc` (channels, typed messages, pulses, pulse timers, named
channels, send and receive timeouts), `qnx-resmgr` (implement a trait, get a `/dev` path that `cat` and C
programs can use) and `qnx-ipc-sys` (bindings generated from the QNX SDP 8.0
headers at build time). A vehicle-signals demo shows QNX priority inheritance,
signals served as files, and a pulse-driven watchdog, with Rust and C programs
talking over the same native messages. Built for the QNX Global Hackathon 2026.

## Why it matters

QNX's core strength is synchronous message passing: a client sends a message,
the kernel copies it to the server and blocks the client until the server
replies. Services are built as resource managers, processes that answer the
same messages `open`, `read` and `write` use, so a driver or a vehicle service
looks like a file to every program on the system. On top of that, the kernel
runs the server's thread at the priority of the client it is serving. A
safety-critical request is handled at safety-critical priority, and a
low-priority client's request is handled at low priority, so it cannot hold off
more important work elsewhere in the system. That is what a
real-time system needs: the priority of the work follows the request through
every process it touches, without the server having to manage it.

Rust is spreading in automotive and industrial software, the markets QNX
serves, because it rules out whole classes of memory bugs. QNX is bringing Rust
to QNX 8.0 now: its Software Center ships a Rust compiler with the standard
library prebuilt for QNX (this project uses it), and its `qnx-ports` project
is porting crates such as `libc`, `mio`, `nix` and `rustix`. The QNX-native
layer is the part still missing. When we checked on 2026-11-16, crates.io had
no crate for QNX's native message passing or resource managers. On GitHub we
found two earlier efforts, neither published as a crate: Ferrous Systems'
[qnx-message-passing](https://github.com/ferrocene/qnx-message-passing), an
example library for `name_attach` and `MsgSend` servers and clients built with
the Ferrocene toolchain, and
[qnx650-crates](https://github.com/korhojoa/qnx650-crates), which targets ARM
QNX 6.5. We found no Rust resource-manager library for QNX 8.0 at all. So a
Rust team on QNX 8.0 that wants a service other programs can open as a file
still has two choices: avoid QNX's core strengths, or hand-write `unsafe` FFI
against the raw C API, where one missed reply leaves a client blocked forever.

`qnx-ipc` gives Rust programs that API safely. Kernel objects are owned and
released on drop; a request is answered at most once, cannot outlive its
channel, and still answers its client when it is dropped or its handler panics
(the limits are listed under
[Known limits](docs/architecture.md#known-limits)); message layouts are plain
data that C code shares. The safety argument is written out in
[docs/architecture.md](docs/architecture.md), every `unsafe` block included.

## 30-second example

A resource manager in safe Rust. After this runs, `cat /dev/hello` on the QNX
target prints `hello from Rust`:

<!-- begin: crates/qnx-resmgr/examples/hello_device.rs (checked by tools/test-all.sh) -->
```rust
//! Serves `/dev/hello` until killed: `cat /dev/hello` prints `hello from Rust`.
//!
//! Run as root (attaching under `/dev` needs it).

use qnx_resmgr::{Device, ResourceManager};

struct Hello;

impl Device for Hello {
    fn read(&self) -> qnx_ipc::Result<Vec<u8>> {
        Ok(b"hello from Rust\n".to_vec())
    }
}

fn main() -> qnx_ipc::Result<()> {
    eprintln!("serving /dev/hello");
    ResourceManager::new("/dev/hello")?.run(Hello)
}
```
<!-- end -->

This is [`crates/qnx-resmgr/examples/hello_device.rs`](crates/qnx-resmgr/examples/hello_device.rs)
as it is; `tools/test-all.sh` fails if the two differ. `Device` also has
`write` and `devctl`, each open file reads its own snapshot of the content,
and a panicking device gives its client `EIO` while the manager keeps serving.

Message passing looks like this
([`crates/qnx-ipc/examples/ping_pong.rs`](crates/qnx-ipc/examples/ping_pong.rs)):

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

The crates are on crates.io ([qnx-native-ipc](https://crates.io/crates/qnx-native-ipc) (imported as `qnx_ipc`), [qnx-resmgr](https://crates.io/crates/qnx-resmgr), [qnx-ipc-sys](https://crates.io/crates/qnx-ipc-sys)), and the API reference is online at <https://jakethehoffer.github.io/qnx-ipc/api/qnx_ipc/> (built by `tools/api-docs.sh`; `cargo doc` also works, see Quick start).

## Demo

The vehicle-signals demo ([demo/README.md](demo/README.md)) runs on the QEMU
QNX 8.0 target from one script. `vsigd` (Rust) answers a safety client (Rust,
priority 40) and an infotainment client (C, priority 10) over native messages
and serves the same signals as `/dev/vehicle/speed` and `/dev/vehicle/brake`.
A watchdog (Rust) gets a heartbeat pulse from each client and restarts one that
stops. The signals are simulated; there is no vehicle bus.

Steps 3 to 9 of a checked run of `tools/demo.sh --headless`, copied from
[docs/demo-log.txt](docs/demo-log.txt) (the signal values change from run to
run; `tools/test-all.sh` fails if a line is added, dropped or changed):

<!-- begin: docs/demo-log.txt from step 3 (checked by tools/test-all.sh) -->
```text
== 3. start vsigd: named channel "vehicle" plus two /dev files
vsigd: serving channel "vehicle", /dev/vehicle/speed and /dev/vehicle/brake (own priority 20)

== 4. start the watchdog; it starts both clients
watchdog: started safety-client
watchdog: started infotainment-client
vsigd: hello from safety-client
safety-client: running at priority 40 (SCHED_FIFO), reading brake pressure
vsigd: hello from infotainment-client
infotainment-client: running at priority 10 (SCHED_FIFO), reading speed

== 5. priority inheritance: vsigd (own priority 20) runs each request at its client's priority
vsigd: served safety-client at priority 40
vsigd: served infotainment-client at priority 10

== 6. any program can read the signals as files
# cat /dev/vehicle/speed
speed_kmh=101.2
# cat /dev/vehicle/brake
brake_kpa=666.8

== 7. freeze the infotainment client
# kill -STOP <infotainment_client pid>

== 8. its heartbeats stop; the watchdog restarts it
watchdog: infotainment-client missed 3 heartbeat checks
watchdog: restarting infotainment-client
vsigd: hello from infotainment-client
infotainment-client: running at priority 10 (SCHED_FIFO), reading speed
vsigd: served infotainment-client at priority 10

== 9. stop everything
all demo programs stopped, /dev/vehicle is gone
# every request of this run, as vsigd logged it (distinct lines):
vsigd: served safety-client at priority 40
vsigd: served infotainment-client at priority 10
```
<!-- end -->

The priorities in the `served` lines are not copied from the request: `vsigd`
asks the kernel (`SchedGet`, `sched_curpriority`) what priority its own thread
runs at while it handles each request. It starts at 20, runs at 40 for the
safety client and at 10 for the infotainment client, and sets no priority
itself. `vsigd` logs a `served` line for every signal request it serves; after everything has
stopped, the demo prints each distinct one from the whole run, and
`tools/demo-check.sh` fails if any of them shows a priority other than the
client's.

## Quick start

You need a Linux x86_64 host (WSL2 works) with:

- **QNX SDP 8.0** in `~/qnx800` (or set `QNX_SDP`), installed with QNX Software
  Center under the free QNX Everywhere non-commercial license, plus QNX's host
  Rust package `com.qnx.qnx800.host.linux.x86_64.rust` (version 0.0.1.00014,
  `rustc 1.85.1-dev`).
- **rustup's cargo of the same version**, since QNX's package has no cargo:
  `rustup toolchain install 1.85.1 --profile minimal` and, for lint,
  `rustup component add rustfmt clippy --toolchain 1.85.1`.
- **QEMU with KVM** (`sudo apt install qemu-system-x86 qemu-utils`, then
  `sudo usermod -aG kvm $USER` and log in again, or run `wsl --shutdown` on
  WSL2, so the group applies) and **clang** for bindgen
  (`sudo apt install clang libclang-dev`). The target gets 1.5 GB of memory;
  `QNX_QEMU_RAM=1024 tools/qemu-up.sh` gives it less on a busy host.

[docs/toolchain.md](docs/toolchain.md) has the details and the exact versions
used. Then:

```sh
git clone https://github.com/jakethehoffer/qnx-ipc.git
cd qnx-ipc
source tools/env.sh       # SDP environment, QNX's rustc, target x86_64-pc-nto-qnx800, cargo runner
tools/qemu-up.sh          # builds a QNX 8.0 x86_64 QEMU image once, boots it headless, waits for SSH

cargo run -p qnx-native-ipc --example ping_pong --target $QNX_RUST_TARGET   # runs on QNX
tools/demo.sh             # the vehicle-signals demo, narrated
tools/test-all.sh         # lint, docs, every test on QNX, demo check; writes docs/test-log.txt

env -u RUSTC cargo doc --no-deps --workspace --target x86_64-unknown-linux-gnu    # API docs in $CARGO_TARGET_DIR/x86_64-unknown-linux-gnu/doc (add --open if you have a browser)
tools/qemu-down.sh        # stop the target
```

`cargo run` and `cargo test` for the QNX target copy the binary to the target
over SSH (`root@127.0.0.1`, port 2222) and run it there. To try the 30-second
example, run `cargo run -p qnx-resmgr --example hello_device --target $QNX_RUST_TARGET`
in one terminal and, in another (after `source tools/env.sh`),
`ssh -i "$QNX_SSH_KEY" -p 2222 root@127.0.0.1 cat /dev/hello`. Ctrl-C stops
`cargo run` but not the program on the target, which keeps serving
`/dev/hello`; stop it with
`ssh -i "$QNX_SSH_KEY" -p 2222 root@127.0.0.1 slay hello_device`, which also
removes `/dev/hello`.

## Codelab

[Write a QNX resource manager in Rust](https://jakethehoffer.github.io/qnx-ipc/codelabs-site/write-qnx-resource-manager-rust/) walks from a fresh QNX 8.0 setup to your own `/dev/counter` device, used from the QNX shell and from C. Its source is [docs/codelab/](docs/codelab/write-qnx-resource-manager-rust/write-qnx-resource-manager-rust.md), and the finished device is [`counter_device`](crates/qnx-resmgr/examples/counter_device.rs). Every step was run on QNX 8.0 under QEMU on 2026-11-15.

## Evidence of QNX use

Everything here calls the QNX 8.0 kernel and libraries directly, and every
runtime test runs on QNX (lint, the docs build and the `compile_fail` checks
run on the host compiler):

| QNX feature | Where |
| --- | --- |
| Bindings generated from the QNX SDP 8.0 headers (`sys/neutrino.h`, `sys/dispatch.h`, `sys/iofunc.h`, `sys/resmgr.h`, ...) | [`qnx-ipc-sys/wrapper.h`](crates/qnx-ipc-sys/wrapper.h), allowlist in [`build.rs`](crates/qnx-ipc-sys/build.rs), hand-written macros (`SIGEV_PULSE_INIT`, `SETIOV`, `_RESMGR_PTR`, ...) in [`src/lib.rs`](crates/qnx-ipc-sys/src/lib.rs) |
| Channels and native messages: `ChannelCreate`, `ConnectAttach`, `MsgSendv`, `MsgReceive` | [`channel.rs`](crates/qnx-ipc/src/channel.rs) (`receive_on`), [`connection.rs`](crates/qnx-ipc/src/connection.rs) (`send`, `send_bytes`) |
| Replies and error replies: `MsgReply`, `MsgError`, `MsgRead` | [`request.rs`](crates/qnx-ipc/src/request.rs) (`Request::reply`, `reply_bytes`, `reply_error`, `read_into`, and `Drop`, which answers an unanswered request) |
| Named channels: `name_attach`, `name_open`, `name_detach`, `name_close` | [`name.rs`](crates/qnx-ipc/src/name.rs), [`connection.rs`](crates/qnx-ipc/src/connection.rs) (`Connection::open`) |
| Pulses and disconnect pulses: `MsgSendPulse`, `_PULSE_CODE_DISCONNECT` | [`pulse.rs`](crates/qnx-ipc/src/pulse.rs), [`connection.rs`](crates/qnx-ipc/src/connection.rs) (`send_pulse`), [`channel.rs`](crates/qnx-ipc/src/channel.rs) (`take_pulse`), [`clients.rs`](crates/qnx-ipc/src/clients.rs) (the scoid is detached only after the departed client's last held request), tests in [`held.rs`](crates/qnx-ipc/tests/held.rs) |
| Timers delivering pulses: `SIGEV_PULSE`, `timer_create` | [`timer.rs`](crates/qnx-ipc/src/timer.rs) (`PulseTimer::periodic`) |
| Kernel timeouts on sends and receives: `TimerTimeout` (`_NTO_TIMEOUT_SEND`, `_REPLY`, `_RECEIVE`), and the `_NTO_CHF_UNBLOCK` case where QNX keeps a timed-out client waiting for its answer and tells the server which held request it is (`Pulse::rcvid`, `Request::rcvid`) | [`timeout.rs`](crates/qnx-ipc/src/timeout.rs), `send_timeout` and `receive_timeout` in [`connection.rs`](crates/qnx-ipc/src/connection.rs), [`channel.rs`](crates/qnx-ipc/src/channel.rs) and [`name.rs`](crates/qnx-ipc/src/name.rs), tests in [`timeouts.rs`](crates/qnx-ipc/tests/timeouts.rs) and [`held.rs`](crates/qnx-ipc/tests/held.rs) |
| Resource managers: `dispatch_create`, `resmgr_attach`, `iofunc_*`, `dispatch_block`/`dispatch_handler`, extended OCB and attribute | [`manager.rs`](crates/qnx-resmgr/src/manager.rs) (`Attached::new`, `serve`, `Drop`), C callbacks `io_read`, `io_write`, `io_devctl`, `ocb_calloc`, `ocb_free` in [`trampoline.rs`](crates/qnx-resmgr/src/trampoline.rs) |
| Priority inheritance through message passing (`SchedGet`, `sched_curpriority`; clients at `SCHED_FIFO` 40 and 10) | [`demo/vsigd/src/main.rs`](demo/vsigd/src/main.rs) (`current_priority`), shown in [docs/demo-log.txt](docs/demo-log.txt) |
| C and Rust over the same native messages (built with `qcc`) | [`c/`](c) (`ping_server.c`, `ping_client.c`, `infotainment_client.c`), tests in [`interop.rs`](crates/qnx-ipc/tests/interop.rs) |
| Running on QNX 8.0 under QEMU, tests through a cargo runner over SSH | [`tools/qemu-up.sh`](tools/qemu-up.sh), [`tools/qnx-run`](tools/qnx-run), [docs/toolchain.md](docs/toolchain.md) |
| Test results from the QNX target, with QNX and toolchain versions | [docs/test-log.txt](docs/test-log.txt) |

## How it was built

Jake Hoffman, a fourth-year Computer Engineering student at Queen's University,
directed Claude Code, an AI coding agent. Jake chose to enter the hackathon and
approved the design and the plan; the agent wrote the code. Each task was built
test-first against the QEMU QNX target and checked by a separate AI reviewer
before the next one began. [docs/how-it-was-built.md](docs/how-it-was-built.md)
tells the whole story, including the mistakes the agent made and how the
reviewer and the tests on QNX caught them.

## License

[Apache-2.0](LICENSE).

The QNX SDP is not part of this repository and is not redistributed: no QNX
headers, libraries, images or generated bindings are committed. Building needs
your own QNX SDP 8.0 installation (the free non-commercial license is enough).
