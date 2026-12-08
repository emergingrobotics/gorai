# Gorai Messaging Trade-offs

*As of 2026-11-22*

## Summary

Keep NATS. Fix latency by moving tight loops in-process, not by changing the bus.

- **MQTT instead of NATS** would keep plain pub/sub but lose request/reply, `$SRV` discovery, the Synadia Agent Protocol, the JetStream KV mesh, stream replay and easy multi-host meshing. Most of what makes NCP more than a topic convention would go. Better: enable NATS's built-in MQTT listener for edge devices.
- **The lowest-latency bus** is zero-copy: pass a pointer in-process (~0.1–1 µs) or a handle to shared memory across processes (~1–10 µs). Brokered TCP buses like NATS sit at ~50–200 µs.
- **ROS 2** gets low latency from intra-process composition, loaned messages and shared-memory transports (Fast DDS data sharing, Cyclone DDS + iceoryx, Zenoh SHM), not from DDS itself.

See also: [rust-vs-go-gc.md](rust-vs-go-gc.md).

## MQTT instead of NATS

MQTT would handle publishing sensor data on topics, but it lacks the NATS features NCP is built on. The "In Gorai today" column comes from a scan of non-test Go files, outside `archive/`.

| NATS feature | What Gorai uses it for | In Gorai today | MQTT equivalent | Impact |
| --- | --- | --- | --- | --- |
| Request/reply with inboxes, timeouts, no-responders | Actuators as callable tools in NCP | ~10 files | v3.1.1: none. v5: response topic + correlation data only; matching, timeouts and liveness are hand-built | Breaks the architecture |
| `$SRV` micro services (scatter-gather INFO/PING/STATS) | `pkg/agent` (Synadia Agent Protocol), mesh service discovery | 4 files | Retained announce messages + Last Will; no live stats, can be stale | Breaks agent protocol compatibility |
| JetStream KV + watches | `pkg/mesh` state, `gorai mesh watch/summary/robots` | 3 files | Retained messages: last value only, no history, CAS or TTL | Needs a separate store |
| JetStream streams | Event sourcing, replay, durable consumers | 3 files | Persistent sessions queue QoS 1/2 per client ID; no replay | Lost |
| Embeddable Go server | Single-binary `gorai run`, zero config | `pkg/embeddednats` | mochi-mqtt etc.: less mature, no persistence or KV | Weaker |
| Clusters, leaf nodes, gateways, accounts | Composite Robot across sub, buoy and shore | Not yet | Per-broker, per-topic bridging; fragile loop prevention | Hurts the VISION |
| Queue groups | Load-balanced consumers | Not yet | v5 shared subscriptions | Roughly equal |
| Headers | Metadata on messages | ~14 files | v5 user properties; none in v3.1.1 | Equal on v5 |

**What MQTT would add:** ESP32/Arduino clients, Home Assistant and cloud IoT (AWS, Azure) integration, industrial gateways, and QoS 2 (exactly-once delivery).

**Recommendation:** keep NATS at the core. Enable the NATS server's built-in MQTT listener (it requires JetStream) in `pkg/embeddednats`. MQTT devices then publish into the same subject space, and nothing above is lost.

## The lowest-latency message bus

The fastest bus never copies or serializes a message and never makes a syscall to deliver it. Zero-copy designs keep latency flat as messages grow. Socket and broker designs grow with message size, because every byte is serialized and copied.

| Approach | Typical same-host latency | Grows with message size? |
| --- | --- | --- |
| In-process pointer handoff (Go channel, lock-free ring) | ~0.1–1 µs | No |
| Zero-copy shared memory between processes | ~1–10 µs | No (only a handle moves) |
| Shared memory with a copy | ~5–20 µs | Yes (memcpy) |
| Loopback UDP/TCP, peer-to-peer | ~20–100 µs | Yes (serialize, copy, syscalls) |
| Brokered loopback TCP (NATS, MQTT) — **Gorai today** | ~50–200 µs | Yes, and the broker adds a second hop |
| Across a network | ~100 µs to ms | Dominated by the link |

These are order-of-magnitude estimates, not benchmarks. They vary with hardware and tuning. For scale, a 100 Hz control loop has a 10 ms period.

How zero-copy shared memory works:

1. The publisher borrows a slot from a shared-memory pool that subscribers have also mapped.
2. It writes the message directly into that slot.
3. It publishes only a small handle through a lock-free queue.
4. The subscriber reads in place and releases the slot.

The catch: message types must be fixed-size plain data, with no heap pointers, strings or variable-length vectors, unless the framework handles them specially.

For control loops, tail latency (jitter) matters more than the average. The hidden costs are allocation, garbage collection, scheduler wakeups and dispatch overhead. That's why hard real-time systems add PREEMPT_RT kernels, pinned threads and preallocated memory.

## How ROS 2 does it

ROS 2 picks a transport based on where two nodes live. It sits on a pluggable middleware layer (RMW), and its fast paths all avoid serialization.

| Where the nodes live | Mechanism | Zero-copy? |
| --- | --- | --- |
| Same process | Compose nodes in a component container with `use_intra_process_comms`. Publishing a `std::unique_ptr` hands the pointer straight to the subscriber | Yes |
| Same host, separate processes | Fast DDS (default) shared-memory transport; its data-sharing delivery mode for bounded plain types. Cyclone DDS with Eclipse iceoryx (iceoryx2 is the Rust rewrite). User code borrows buffers with `borrow_loaned_message()` | Yes, for fixed-size types only |
| Across hosts | DDS/RTPS over UDP: peer-to-peer, no broker, multicast discovery (SPDP/SEDP), CDR serialization, per-topic QoS | No |
| Any, via Zenoh | `rmw_zenoh`, now a Tier 1 RMW: peer-to-peer or routed, own shared-memory transport, much better than DDS discovery over Wi-Fi and WANs | Yes, on the same host |

In practice, ROS 2's latency problems rarely come from the transport. They come from:

- executor overhead, since the default executors poll and dispatch inefficiently (the "events executor" exists to fix this)
- DDS discovery storms on large or lossy networks
- serializing large unbounded types such as `sensor_msgs/Image`

Teams get low latency by composing nodes into one process, using loaned messages, and tuning or replacing the RMW.

## Implications for Gorai

NATS's broker hop is the latency cost, and discovery, request/reply, KV and meshing are what that cost buys. Every message crosses two hops (publisher to server to subscriber) and is always serialized. Options, in order of effort:

1. **Keep tight loops in-process.** When a controller and its actuator run in the same `gorai run` binary, call directly or use a Go channel. This is the Go equivalent of ROS 2's intra-process path. NATS carries observation and commands, not the loop itself.
2. **Use NATS's in-process connection.** nats.go can connect to the embedded server with no TCP socket (`nats.InProcessServer(...)`). That removes the loopback network stack from same-binary traffic. It is a cheap change in `pkg/embeddednats`.
3. **Keep hard real-time timing on the RP2040.** Gorai already does this: microsecond PWM and encoder timing stays on the co-processor over GSP/2, so the Pi-side bus only needs millisecond-level speed.
4. **Add a shared-memory side channel only when a workload needs one.** For camera frames or point clouds going to an external Python vision process, iceoryx2 or Zenoh SHM could carry the payload while NATS carries metadata and discovery. This is Phase 2 complexity.

For field robots running 10–100 Hz loops (10–100 ms periods), NATS's sub-millisecond latency is not the bottleneck. GC pauses and scheduler jitter inside the Go process are more likely to matter, so measure those first. [rust-vs-go-gc.md](rust-vs-go-gc.md) looks at whether Rust would fix them.
