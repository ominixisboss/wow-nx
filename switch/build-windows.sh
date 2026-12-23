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
# Both paths are read by the MSYS2 shell: its own root for the checkout, and the Windows rustup binaries.
WOWNX_ROOT=$(cygpath -u "$ROOT")
WOWNX_CARGO_BIN=$(cygpath -u "${USERPROFILE:-$HOME}")/.cargo/bin
export WOWNX_ROOT WOWNX_CARGO_BIN
exec "$BASH" -lc 'export PATH="$WOWNX_CARGO_BIN:$PATH"; cd "$WOWNX_ROOT" && exec sh switch/build-benilla.sh "$@"' build-windows "$@"
