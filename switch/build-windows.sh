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
# The MSYS2 shell can drop inherited environment variables here, so both paths go as arguments: $1 the
# checkout root, $2 the Windows rustup bin directory, then the build's own arguments.
ROOT_U=$(cygpath -u "$ROOT")
CARGO_BIN_U=$(cygpath -u "${USERPROFILE:-$HOME}")/.cargo/bin
exec "$BASH" -lc 'root=$1; cargo_bin=$2; shift 2; export PATH="$cargo_bin:$PATH"; cd "$root" && exec sh switch/build-benilla.sh "$@"' build-windows "$ROOT_U" "$CARGO_BIN_U" "$@"
