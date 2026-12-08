# Rewriting Gorai in Rust to Avoid GC

*As of 2026-11-22*

Don't rewrite. A Rust port would remove GC pauses that are already much shorter than Gorai's control periods. It would also cost the embedded NATS server, the single-binary build, and about 57,000 lines of working code.

This assumes control loops on the Linux host run at 10–100 Hz. If a vehicle needs much faster loops on the host, revisit this verdict.

See also: [messaging-tradeoffs.md](messaging-tradeoffs.md).

## How big is the GC problem?

Go's GC is concurrent. Its stop-the-world pauses are typically tens to hundreds of microseconds, and tail pauses on a loaded Raspberry Pi can approach 1 ms. A 100 Hz loop has a 10 ms period, so a worst-case pause uses roughly 10% of one cycle's budget. On a stock (non-PREEMPT_RT) Linux kernel, scheduler and interrupt jitter alone can exceed that, and Rust doesn't remove kernel jitter. The work that needs microseconds (PWM, encoders) already runs on the RP2040, which has no GC in the loop.

The code doesn't tune the GC yet: there is no `GOGC`, `GOMEMLIMIT` or `runtime.LockOSThread` anywhere outside `archive/`. Easy wins haven't been tried.

## What Rust would gain and cost

| | Rust rewrite | Stay on Go |
| --- | --- | --- |
| Worst-case pause | None from the runtime; latency is deterministic up to the OS | ~0.1–1 ms GC pauses, reducible with tuning |
| Memory | Lower and predictable; fits smaller boards | ~20–50 MB, fine on Pi-class hosts |
| Embedded NATS | **None.** `nats-server` is Go-only. Rust has the `async-nats` client, so the server becomes a separate process, or the bus moves to Zenoh (Rust-native, embeddable) and loses `$SRV`, KV and the Synadia Agent Protocol | `nats-server` runs in-process today |
| Single binary, Caddy-model components | Cargo features can approximate blank-import registration, but there is no `init()`; registries need `inventory`/`linkme` or explicit lists | Works today with `go get` + blank import |
| Rewrite scope | ~43k lines of core plus ~14k of tests, plus ~20 Go satellite repos in `gorai-all` | None |
| Contributor ramp-up for makers and students | Steep: ownership, lifetimes, async runtimes | Gentle; core to the target audience |
| Build and cross-compile | Slower builds; cross-compiling with C deps needs toolchains | `GOOS=linux GOARCH=arm64 go build` |
| Microcontroller story | Strong (embassy, rp2040-hal), but `gorai-gsp` and `rp2040-pwm` are TinyGo today and would need porting to share code | TinyGo shares GSP/2 code with the host |
| Memory safety | Compile-time, no data races | Memory-safe; data races caught only by `-race` |

## Do these first, and measure

1. **Measure.** Log loop-period jitter (p99, p99.9, max) on the target Pi under realistic load. Use `GODEBUG=gctrace=1` and the runtime/metrics `/gc/pauses:seconds` histogram to see how much of the jitter is GC.
2. **Allocate less in hot paths.** Preallocate buffers, reuse messages with `sync.Pool`, and avoid interface boxing and closures in control loops. Less garbage means fewer and shorter GC cycles.
3. **Tune the runtime.** Set `GOMEMLIMIT` to the memory budget and raise `GOGC`, or use `GOGC=off` with a memory limit, so collections run rarely.
4. **Isolate the control loop.** Pin the loop goroutine with `runtime.LockOSThread`, give that thread `SCHED_FIFO` priority and an isolated CPU core, and run a PREEMPT_RT kernel. This fixes kernel jitter, which Rust wouldn't touch.
5. **Push anything sub-millisecond to the RP2040.** That's the existing co-processor pattern.

## When Rust would make sense

Rust fits as a **satellite component** that talks over NATS, not as a core rewrite. Consider it when a measured component has a hard deadline below about 1 ms on the Linux host and can't be moved to the co-processor, or when it needs a Rust-native library (iceoryx2, a Rust SLAM or vision stack). This matches the existing satellite pattern (`gorai-driver-*`, `gorai-service-*`) and the plan for non-Go components as external services.
