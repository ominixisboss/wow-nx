#!/bin/sh
# Runs target/wow-nx.nro on this PC in the Lichii emulator (the Eden/yuzu-family Switch emulator Harbour installs;
# it runs homebrew NROs without keys or firmware). It stages the SD layout the port expects under the emulator's user
# folder, then launches the emulator on the NRO:
#   sdmc/wow-nx/Data         a Windows junction to the WoW 1.12.1 Data folder (not a copy)
#   sdmc/wow-nx/wow-nx.nro   a copy of target/wow-nx.nro
#   sdmc/wow-nx/benilla.env  the login from the checkout's .probe-identity, WOW_UNATTENDED=1 (auto realm pick, skips the
#                            startup movie; WOW_CHAR's fast path enters the world), WOWNX_FPS=1, WOWNX_PROFILE=1, no updater
# The game logs to sdmc/wow-nx/benilla.txt (a panic to panic.txt, profiler samples to samples.txt every 30 s).
# Usage: sh switch/emulator.sh [--stage]   (--stage only writes the SD layout)
# Environment: WOW_DATA (the Data folder), WOWNX_EMULATOR (emulator exe), WOWNX_EMULATOR_HOME (its user folder;
# default %APPDATA%/Lichii, else %APPDATA%/Eden), WOW_HOST (default logon.microbot-wow.net), WOW_CHAR (default the
# identity's).
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
NRO="$ROOT/target/wow-nx.nro"
[ "${1:-}" = "--stage" ] || [ -f "$NRO" ] || {
    echo "no $NRO: build it first (sh switch/build-windows.sh)" >&2
    exit 1
}
EMULATOR=${WOWNX_EMULATOR:-}
if [ -z "$EMULATOR" ]; then
    for candidate in "$HOME/Desktop"/Harbour-*/Emulators/Lichii/lichii.exe \
        "$HOME/Desktop"/Harbour-*/Emulators/Lichii/eden-cli.exe; do
        [ -f "$candidate" ] && {
            EMULATOR=$candidate
            break
        }
    done
fi
[ -n "$EMULATOR" ] && [ -f "$EMULATOR" ] || {
    echo "no emulator found (set WOWNX_EMULATOR to lichii.exe or eden-cli.exe)" >&2
    exit 1
}
appdata=$(cygpath -u "${APPDATA:?}")
HOME_DIR=${WOWNX_EMULATOR_HOME:-}
if [ -z "$HOME_DIR" ]; then
    if [ -d "$appdata/Lichii" ]; then HOME_DIR="$appdata/Lichii"; else HOME_DIR="$appdata/Eden"; fi
fi
SD="$HOME_DIR/sdmc"
GAME="$SD/wow-nx"
mkdir -p "$GAME"

DATA=${WOW_DATA:-"$HOME/Desktop/wow3ds/SoloCraft 1.12.1/Data"}
[ -d "$DATA" ] || {
    echo "no Data folder at $DATA (set WOW_DATA)" >&2
    exit 1
}
if [ ! -e "$GAME/Data" ]; then
    # A junction, so the emulator reads the install in place and never copies 5 GB onto the SD folder.
    powershell.exe -NoProfile -Command "New-Item -ItemType Junction -Path '$(cygpath -w "$GAME/Data")' -Target '$(cygpath -w "$DATA")' | Out-Null"
fi

[ -f "$NRO" ] && cp -f "$NRO" "$GAME/wow-nx.nro"

if [ ! -f "$GAME/benilla.env" ]; then
    user= pass= char=
    if [ -f "$ROOT/.probe-identity" ]; then
        user=$(sed -n 's/^WOW_USER=//p' "$ROOT/.probe-identity")
        pass=$(sed -n 's/^WOW_PASS=//p' "$ROOT/.probe-identity")
        char=$(sed -n 's/^WOW_CHAR=//p' "$ROOT/.probe-identity")
    fi
    {
        printf 'WOW_HOST=%s\n' "${WOW_HOST:-logon.microbot-wow.net}"
        [ -n "$user" ] && printf 'WOW_USER=%s\n' "$user"
        [ -n "$pass" ] && printf 'WOW_PASS=%s\n' "$pass"
        [ -n "$char" ] && printf 'WOW_CHAR=%s\n' "$char"
        printf 'WOW_UNATTENDED=1\nWOWNX_FPS=1\nWOWNX_PROFILE=1\nWOWNX_UPDATE=0\n'
    } >"$GAME/benilla.env"
    chmod 600 "$GAME/benilla.env" 2>/dev/null || true
fi
# A staged env from before the unattended flag: without it the realm list never picks a realm.
if ! grep -q '^WOW_UNATTENDED=' "$GAME/benilla.env"; then
    printf 'WOW_UNATTENDED=1\n' >>"$GAME/benilla.env"
fi

echo "emulator: $EMULATOR"
echo "sd card:  $(cygpath -w "$SD")"
echo "game log: $(cygpath -w "$GAME/benilla.txt")"
[ "${1:-}" = "--stage" ] && exit 0
"$EMULATOR" -g "$(cygpath -w "$GAME/wow-nx.nro")"
status=$?
# Lichii's Airplane mode setting is on by default and refuses every socket, so the run stays at the login screen.
# Turn it off once in the emulator's own UI: Emulation -> Configure -> System -> Network -> Enable Airplane Mode.
if grep -q 'logon to .* failed' "$GAME/benilla.txt" 2>/dev/null; then
    echo "note: if benilla.txt says 'Socket is not connected' at logon, turn Airplane mode OFF in Lichii:"
    echo "      Emulation -> Configure -> System -> Network -> Enable Airplane Mode (then OK)"
fi
exit "$status"
