#!/bin/sh
# Builds target/wow-nx.nro on Windows from Git Bash: runs switch/build-benilla.sh inside the MSYS2 shell that carries
# devkitPro's switch-dev and Python (docs/SWITCH-30FPS.md, "How to test"). Arguments pass through to the build
# script, e.g. `sh switch/build-windows.sh -j8`.
# Environment: WOWNX_MSYS (the MSYS2 root; default /c/msys64).
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
MSYS=${WOWNX_MSYS:-/c/msys64}
BASH="$MSYS/usr/bin/bash.exe"
[ -x "$BASH" ] || {
    echo "no MSYS2 bash at $MSYS (set WOWNX_MSYS)" >&2
    exit 1
}
# The MSYS2 shell can drop inherited environment variables here, so both paths and the build's switches go
# as arguments: $1 the checkout root, $2 the Windows rustup bin directory, $3..$6 WOWNX_SHIP,
# WOWNX_BUILD_NUMBER, CARGO_PROFILE_SWITCH_SHIP_LTO and CARGO_PROFILE_SWITCH_SHIP_CODEGEN_UNITS (empty when
# unset), then the build's own arguments.
ROOT_U=$(cygpath -u "$ROOT")
CARGO_BIN_U=$(cygpath -u "${USERPROFILE:-$HOME}")/.cargo/bin
exec "$BASH" -lc '
root=$1; cargo_bin=$2; ship=$3; build_number=$4; lto=$5; units=$6; shift 6
export PATH="$cargo_bin:$PATH"
if [ -n "$ship" ]; then export WOWNX_SHIP="$ship"; fi
if [ -n "$build_number" ]; then export WOWNX_BUILD_NUMBER="$build_number"; fi
if [ -n "$lto" ]; then export CARGO_PROFILE_SWITCH_SHIP_LTO="$lto"; fi
if [ -n "$units" ]; then export CARGO_PROFILE_SWITCH_SHIP_CODEGEN_UNITS="$units"; fi
cd "$root" && exec sh switch/build-benilla.sh "$@"
' build-windows "$ROOT_U" "$CARGO_BIN_U" "${WOWNX_SHIP:-}" "${WOWNX_BUILD_NUMBER:-}" "${CARGO_PROFILE_SWITCH_SHIP_LTO:-}" "${CARGO_PROFILE_SWITCH_SHIP_CODEGEN_UNITS:-}" "$@"
