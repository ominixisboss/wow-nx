#!/usr/bin/env bash
# The Vulkan loader check: fail when a 64-bit or 32-bit Vulkan app logs a loader error.
#
# A broken Vulkan implicit layer (a stale ReShade install, say) makes every Vulkan app fail to
# create an instance, and the client dies before its window. This runs `vulkaninfo --summary`
# for both bit widths with `VK_LOADER_DEBUG=error` and the shell's layer switches cleared, and
# fails on any ERROR line or a non-zero exit. A width whose vulkaninfo is not installed is
# skipped. `scripts/smoke.sh` runs it first.
#
#   scripts/vulkan-check.sh [tag]        # tag prefixes every line (smoke.sh passes "smoke")
#
# VULKANINFO_64 and VULKANINFO_32 name the binaries to run, for another install or a test.
set -uo pipefail

tag="${1:-vulkan-check}"

case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*)
        # Both ship with the Vulkan runtime in Windows: System32 is 64-bit, SysWOW64 is 32-bit.
        winroot="/c/Windows"
        if [ -n "${SystemRoot:-}" ] && command -v cygpath >/dev/null 2>&1; then
            winroot="$(cygpath -u "$SystemRoot")"
        fi
        bin64="${VULKANINFO_64:-$winroot/System32/vulkaninfo.exe}"
        bin32="${VULKANINFO_32:-$winroot/SysWOW64/vulkaninfo.exe}"
        hint="HKLM\\SOFTWARE\\Khronos\\Vulkan\\ImplicitLayers, HKLM\\SOFTWARE\\WOW6432Node\\Khronos\\Vulkan\\ImplicitLayers and HKCU\\SOFTWARE\\Khronos\\Vulkan\\ImplicitLayers"
        ;;
    *)
        bin64="${VULKANINFO_64:-$(command -v vulkaninfo 2>/dev/null || true)}"
        bin32="${VULKANINFO_32:-}"
        hint="the Vulkan implicit layers the loader reads (VK_LOADER_DEBUG=all vulkaninfo --summary names the failing one)"
        ;;
esac

tmp="$(mktemp "${TMPDIR:-/tmp}/benilla-vulkan-check.XXXXXX")" || exit 1
trap 'rm -f "$tmp"' EXIT

failed=0
checked=0

# check <width> <binary>: run vulkaninfo with the loader's error channel on and report.
check() {
    local width="$1" bin="$2" rc errors devices runner=()
    if [ -z "$bin" ] || [ ! -x "$bin" ]; then
        echo "$tag: $width-bit Vulkan: skipped (no vulkaninfo)"
        return 0
    fi
    checked=$((checked + 1))
    # Clear the loader's own layer switches so this is what a plain app sees, then ask for errors.
    # A layer that fails to load prints ERROR on stderr or stdout and vulkaninfo still exits 0.
    if command -v timeout >/dev/null 2>&1; then
        runner=(timeout 30 "$bin" --summary)
    else
        runner=("$bin" --summary)
    fi
    env -u VK_LOADER_LAYERS_DISABLE -u VK_LOADER_LAYERS_ENABLE -u VK_LOADER_LAYERS_ALLOW \
        -u VK_INSTANCE_LAYERS -u VK_LAYER_PATH -u VK_ADD_LAYER_PATH -u VK_LOADER_DEBUG \
        VK_LOADER_DEBUG=error "${runner[@]}" >"$tmp" 2>&1
    rc=$?
    errors="$(grep -c 'ERROR' "$tmp" || true)"
    devices="$(grep -c 'deviceName' "$tmp" || true)"
    if [ "$rc" -eq 0 ] && [ "$errors" -eq 0 ]; then
        echo "$tag: $width-bit Vulkan: clean ($devices device(s))"
        return 0
    fi
    failed=1
    if [ "$errors" -gt 0 ]; then
        echo "$tag: $width-bit Vulkan: FAILED — $errors loader ERROR line(s) (vulkaninfo exit $rc)"
        grep 'ERROR' "$tmp" | head -10 | awk -v p="$tag:   " '{ print p $0 }'
    else
        echo "$tag: $width-bit Vulkan: FAILED — vulkaninfo exited $rc with no ERROR line"
    fi
}

check 64 "$bin64"
check 32 "$bin32"

if [ "$failed" -ne 0 ]; then
    echo "$tag: Vulkan loader check FAILED — a Vulkan app logs loader errors or cannot start"
    echo "$tag: look in $hint"
    exit 1
elif [ "$checked" -eq 0 ]; then
    echo "$tag: Vulkan loader check skipped — no vulkaninfo found"
else
    echo "$tag: Vulkan loader check OK — no loader errors"
fi
