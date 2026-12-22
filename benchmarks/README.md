# Two simultaneous senders through a USB4 dock

**Hardware evidence for the opt-in prototype, 22 December 2026 UTC.** The experimental module removed the one-credit allocation on the second path. Neither sender sustained 12 Gb/s across the six standard 30-second trials. The remaining loss needs separate investigation.

```text
A  ---- downstream 7 -----+
                          Wavlink WS-UTD49T ---- upstream ---- R
B  ---- downstream 5 -----+
```

Three AMD Ryzen 5 7640HS machines used 40 Gb/s USB4 links. Receiver R had a distinct Thunderbolt network interface and IPv4 /30 for each peer. MTU was 65520. Two separate iperf3 3.20 server processes received concurrent TCP traffic, four streams per sender, BBR, no explicit pacing limit. Both receiver builds used `dma_credits=8`. The trial changed the receiver's core `thunderbolt` module.

## What the receiver saw

| R running Ubuntu 7.0.0-48-generic | First attached | Shared hop A / B | A Gb/s | B Gb/s | Sum Gb/s | RX missed A / B | TCP retransmits A / B |
|---|---|---|---:|---:|---:|---|---|
| Packaged, 10 s | B | 1 / 8 | 2.804 | 11.868 | 14.672 | 0 / 242 | 6 / 295 |
| Prototype, 10 s | A | 8 / 8 | 10.971 | 11.755 | 22.726 | 653 / 719 | 314 / 405 |
| Prototype, six 30 s runs | A then B, three each | 8 / 8 | 11.368 | 11.597 | 22.965 | 16,694 / 19,957 | 5,611 / 6,108 |

The last row gives arithmetic mean rates and **total** counts. The 10-second aggregate difference was +54.9% with one stock sample and a different attachment order. Treat this as an observation. It cannot establish the typical performance gain or isolate the effect on loss. The two clients overlapped, with server start times within 22 ms. Aggregate rates sum the two receiver averages.

[Anonymized CSV](inbound.csv) includes all standard four-stream inbound 10- and 30-second runs in this trial. It excludes reverse traffic, other stream counts, pacing, custom buffer sizes and zero-copy experiments. Rates use each server's `end.sum_received.bits_per_second` rounded to the nearest bit/s. Divide by 1,000,000,000 for decimal Gb/s. Retransmissions come from each client's `end.sum_sent.retransmits`. Missed counts are per-interface deltas of `rx_missed_errors` on R. These two counters measure different events. No cause for the residual losses is established.

### Code provenance

[Archived prototype diff](ubuntu-prototype.diff) against [Ubuntu-7.0.0-48.48 tunnel.c](https://git.launchpad.net/~ubuntu-kernel/ubuntu/+source/linux/+git/resolute/tree/drivers/thunderbolt/tunnel.c?h=Ubuntu-7.0.0-48.48) used `dual_dma=1`. The temporary module was external and unsigned. The [mainline draft](../patches/0001-thunderbolt-budget-for-two-dma-paths.patch) drops that parameter, reuses the usable-credit calculation, and includes tests. **Apply only one patch.** The archived diff is provided to identify the measured source.

| Prototype source file | SHA-256 |
|---|---|
| Original `tunnel.c` | `6d40b2ca815ebc54bdd8963905e71a1c421c88f03a0a035afae7bb056255ded5` |
| After archived diff | `e691fc1a7d5fc8135c8525821d3c9ebc4d275ca699cae7dfc74a298cfe9bb6f5` |

## Repeat the comparison

Use an isolated dock and test hosts. Match kernel configuration, USB4 routing, MTU, CPU policy, congestion control, iperf3 version, stream count and duration between runs. Record the kernel commit, port assignments, negotiated link speed and actual attachment order. Verify the shared host hop using read-only router diagnostics where available. A TCP result alone cannot establish a credit allocation.

Give each peer a distinct subnet with no default route. Set `RX_A` and `RX_B` to the two local addresses on R, and `IF_A` and `IF_B` to their corresponding interface names. Use a fresh results directory per run. Device binding can require elevated privileges. First ensure MTU 65520 works end to end, or record the common MTU you use.

On R, start both servers and leave them running while you launch the clients.

```sh
snapshot() {
    for iface in "$IF_A" "$IF_B"; do
        printf '%s ' "$iface"
        cat "/sys/class/net/$iface/statistics/rx_missed_errors"
    done
}
snapshot > before.txt
nice -n 10 iperf3 -4 -s -1 -B "$RX_A" --bind-dev "$IF_A" -p 5231 -J > a-server.json &
pid_a=$!
nice -n 10 iperf3 -4 -s -1 -B "$RX_B" --bind-dev "$IF_B" -p 5232 -J > b-server.json &
pid_b=$!
wait "$pid_a" && wait "$pid_b" && snapshot > after.txt
```

Launch the following on A and B together. Set `LOCAL` to that sender's address, `IFACE` to its Thunderbolt interface and `REMOTE` to the matching R address. Use `PORT=5231` on A and `PORT=5232` on B. Check the reported route and source before starting.

```sh
ip -4 route get "$REMOTE" from "$LOCAL"
nice -n 10 iperf3 -4 -B "$LOCAL" --bind-dev "$IFACE" -c "$REMOTE" \
    -p "$PORT" --connect-timeout 2000 -t 30 -P 4 -J > client.json
```

For stronger evidence, alternate stock and patched kernels with both attachment orders, repeat each combination at least three times and include a single-peer control. Compare per-peer rates and counter deltas. Also test reconnects, an active display, USB3 and PCIe traffic, and a router with tighter credits before recommending the change for general use.
