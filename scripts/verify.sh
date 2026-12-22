#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Run from any directory with a patched kernel tree. Never installs a kernel.
set -euo pipefail
if [[ $# != 1 ]]; then
    echo "Usage: $0 /path/to/patched-linux" >&2
    exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd -P)
patch="$root/patches/0001-thunderbolt-budget-for-two-dma-paths.patch"
cd "$1"
test -f tools/testing/kunit/kunit.py || { echo 'Expected a Linux source tree' >&2; exit 2; }
git apply --reverse --check "$patch"
scripts/checkpatch.pl --strict --no-signoff "$patch"

arch=${ARCH:-$(uname -m)}
case "$arch" in
    aarch64) arch=arm64 ;;
    arm64|x86_64) ;;
    *) echo 'Set ARCH=arm64 or ARCH=x86_64 and CROSS_COMPILE as needed' >&2; exit 2 ;;
esac
args=(--arch="$arch" --jobs="${JOBS:-3}" --build_dir="${BUILD_DIR:-.kunit-$arch}"
      --kunitconfig="$root/kunitconfig")
if [[ -n ${CROSS_COMPILE:-} ]]; then
    args+=(--cross_compile="$CROSS_COMPILE")
fi
python3 tools/testing/kunit/kunit.py run "${args[@]}" thunderbolt
# Several existing tests assume the default 14 credits. Isolate the override.
python3 tools/testing/kunit/kunit.py run "${args[@]}" \
    --kernel_args=thunderbolt.dma_credits=8 thunderbolt.tb_test_credit_alloc_dma_peers
