# Two-peer USB4 networking on Linux

When two peers send through the same dock, one can get almost all the throughput. On the hardware tested, both peers received eight DMA credits at the dock. At the receiving computer, the first path got eight credits and the second got **one**.

This [Linux v7.4 RFC patch](patches/0001-thunderbolt-budget-for-two-dma-paths.patch) proposes a change to how the Thunderbolt core budgets those buffers. It includes two KUnit cases. **Experimental, unsent, and awaiting hardware validation on mainline.**

| Evidence | Result |
|---|---|
| Linux v7.4 in QEMU, x86-64 and arm64 | 47/47 Thunderbolt tests passed on each. The focused eight-credit test also passed on each. |
| Ubuntu prototype on three AMD hosts | The shared receive hop gave each peer eight credits in both attachment orders. |
| Concurrent TCP, one 10-second run per build | Aggregate receive rate rose from 14.672 to 22.726 Gb/s. Attachment order differed. |
| Six 30-second prototype repeats | Mean 22.965 Gb/s combined. Missed frames and retransmissions persisted. |

See the [measurements and reproduction steps](benchmarks/README.md) and [upstream review checklist](SUBMITTING.md). The performance numbers belong to an opt-in Ubuntu prototype. The RFC applies the policy automatically and has only been tested in QEMU.

## What changes

The allocator in [tunnel.c](https://github.com/torvalds/linux/blob/v7.4/drivers/thunderbolt/tunnel.c#L131) reserves a DMA request plus one extra credit before calculating the maximum number of DisplayPort streams. When the router reports one AUX credit and zero MAIN credits per stream, that calculation consumes every remaining credit. A second DMA path sharing the lane can then receive just one.

The RFC doubles the reserved request only on an XDomain-enabled host router with that AUX/MAIN combination. The request must exceed one credit. Both requests must fit the router's DMA preference, with room left for USB3, PCIe and one AUX credit per numbered adapter. Otherwise the original rule applies. The maximum port number is a conservative estimate of the number of DP IN adapters. Whether that estimate covers every relevant topology is a question for review.

For the measured configuration, 128 buffers minus 2 control, 24 USB3 and 32 PCIe leaves 70. At a request of eight, the calculated DP allowance falls from 61 to 54 and the DMA budget rises from 9 to 16. Those allowances describe potential streams. **The DP allowance changes even when the second peer is absent.** The policy does not rebalance existing tunnels or guarantee bandwidth for three peers. It does not address USB-C link training, D3hot warnings or receive-ring losses.

## Try the patch in QEMU

Start in this repository on Linux with Git, Python 3, Perl, a kernel build toolchain and QEMU for your target architecture. On Debian, typical packages include `build-essential bc bison flex libssl-dev libelf-dev python3 git perl` and either `qemu-system-x86` or `qemu-system-arm`. Configure Git's local identity for `git am`. Use a separate source checkout.

```sh
rfc=$(pwd -P)
patch="$rfc/patches/0001-thunderbolt-budget-for-two-dma-paths.patch"
git clone --depth=1 --branch v7.4 https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git ../linux-usb4-rfc
cd ../linux-usb4-rfc
git switch -c usb4-dma-rfc
test "$(git rev-parse HEAD)" = 87b69755cfd30f028f8f8822a7f1ea88036f7d88 || exit 1
git apply --check --whitespace=error-all "$patch"
git am --whitespace=error-all "$patch"
"$rfc/scripts/verify.sh" "$PWD"
```

The [verification script](scripts/verify.sh) checks the applied patch and its style, builds a test kernel and boots QEMU twice. It never installs modules or changes the boot loader. Set `JOBS` and `BUILD_DIR` to control build resources. For example, on arm64 with the x86-64 cross compiler and emulator installed, run `ARCH=x86_64 CROSS_COMPILE=x86_64-linux-gnu- "$rfc/scripts/verify.sh" "$PWD"`. Use a separate build directory per architecture.

### Regression check

The tests used Linux v7.4 from [kernel.org](https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.4.tar.xz) (SHA-256 `59e4a4492710120c2bbbb4308a230137d40e5c3addfda656ef443153f02c5db6`). The patch also passed `git apply --check --whitespace=error-all` against the two affected source files at [mainline ce2a5e4ba8a6](https://github.com/torvalds/linux/commit/ce2a5e4ba8a6190fa5fe45cf506f4a32c0dffeec). Both files were identical to v7.4 there. Only v7.4 was built and booted in QEMU.

| v7.4 source | Default request (14) | Focused request (8) |
|---|---|---|
| Unmodified, arm64 | 45/45 pass | New test absent |
| New tests only, arm64 | 46/47 pass, second path gets 1 instead of 14 | Fails, gets 1 instead of 8 |
| Full patch, arm64 | 47/47 pass | 1/1 pass |
| Full patch, x86-64 | 47/47 pass | 1/1 pass |

To see the failure, start from an unmodified v7.4 checkout and apply only the test file. These commands intentionally reproduce a failure before applying the allocator change. Run them individually.

```sh
git apply --include=drivers/thunderbolt/test.c "$patch"
python3 tools/testing/kunit/kunit.py run --arch=x86_64 --jobs=3 \
    --kunitconfig="$rfc/kunitconfig" thunderbolt
git apply --include=drivers/thunderbolt/tunnel.c "$patch"
"$rfc/scripts/verify.sh" "$PWD"
```

The shared-hop test checks two different downstream ports, release, reconnect and final credit accounting. The limits test covers insufficient AUX headroom, insufficient DMA preference and a nonzero MAIN requirement. Existing tests assume 14 credits, so the eight-credit run selects only the shared-hop test. QEMU exercises software allocation with synthetic routers.

## Try it on hardware

1. Use a test machine with local console access. Keep a bootable stock kernel and recovery media. Disconnect active storage from the test dock. Never unload a controller driver that serves live devices.
2. Build the patched kernel as a separate package using your distribution's [kernel build process](https://docs.kernel.org/admin-guide/quickly-build-trimmed-linux.html). Use the normal hardware configuration with `CONFIG_USB4` and `CONFIG_USB4_NET` enabled, a distinct local version and normal signing requirements. The minimal `kunitconfig` is for QEMU only.
3. Boot the receiver into that kernel and check `uname -r`. First try the default. For a comparison with the prototype, boot both control and patched kernels with `thunderbolt.dma_credits=8` on the receiver and verify `cat /sys/module/thunderbolt/parameters/dma_credits`. The RFC adds no `dual_dma` parameter.
4. Load `thunderbolt_net` if needed. Follow the [two-peer test](benchmarks/README.md) with a dedicated address pair per link. Keep normal network and storage traffic off the test paths.
5. For rollback, boot the original kernel with its original command line and verify the version and attached devices. Remove the test package only after confirming recovery.
