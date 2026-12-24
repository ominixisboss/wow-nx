# wow-nx on the Switch Lite: the 30 fps target

Goal: **30 fps in the world on a Nintendo Switch Lite**. The Lite is the handheld Switch profile: 720p screen, Tegra X1
at handheld clocks (CPU 1020 MHz, GPU up to 460 MHz, 4 GB shared memory) and 3 cores for the app (main thread on core 0,
workers on 1–2). The first release build ran 17–22 fps in the world at 720p, with the main thread about 88 % busy and
the workers and render thread idle (`docs/SWITCH.md`). Everything below serves that number.

Every agent working on speed reads this file first and updates the checklist when it finishes, so the next agent
continues from the tree, not from memory.

## How to test

### On this PC (emulator: boot, crash, rendering and UI checks — never the fps number)

- **Build.** Windows toolchain: devkitPro `switch-dev` inside the MSYS2 at `C:/msys64`, plus rustup toolchain
  `nightly-2026-07-02` with `rust-src`. `switch/env.sh` handles the MSYS2 paths (Windows path for cargo/rustc, the
  8.3 short path for the unquoted `$BUILD_STD` because the checkout path has a space). From Git Bash:
  `sh switch/build-windows.sh -j8` → `target/wow-nx.nro` (profile `switch`; `WOWNX_SHIP=1` builds `switch-ship`).
  The wrapper passes `WOWNX_SHIP`, `WOWNX_BUILD_NUMBER`, `CARGO_PROFILE_SWITCH_SHIP_LTO` and
  `CARGO_PROFILE_SWITCH_SHIP_CODEGEN_UNITS` to the MSYS2 shell as arguments (inherited env vars are dropped there).
  A release for the console (the CI workflow's settings): `WOWNX_SHIP=1 CARGO_PROFILE_SWITCH_SHIP_LTO=thin
  CARGO_PROFILE_SWITCH_SHIP_CODEGEN_UNITS=4 sh switch/build-windows.sh -j3` → the `switch-ship` NRO (60 min cold on
  this 16 GB PC; `-j3` keeps the big `benilla-app` compile within RAM). Linux and CI keep `sh switch/build-benilla.sh`.
- **Run.** `sh switch/emulator.sh` stages the SD layout under the Lichii emulator's user folder (`%APPDATA%/Lichii`,
  Harbour's `Emulators/Lichii` build; it runs homebrew NROs without keys or firmware) and launches it on the NRO with
  `-g`. It makes `sdmc/wow-nx/Data` a junction to the WoW 1.12.1 install, copies the NRO to `sdmc/wow-nx/wow-nx.nro`
  and writes `benilla.env` from `.probe-identity` with `WOW_UNATTENDED=1` (auto realm pick, skips the startup movie;
  `WOW_PLAY_MOVIE=1` plays it), the `WOW_CHAR` fast path that enters the world as the identity's character, `WOWNX_FPS=1`
  and `WOWNX_PROFILE=1`. An existing staged `benilla.env` that lacks `WOW_UNATTENDED=1` gets the line appended.
  `--stage` writes the SD layout only. The emulator is far faster than the console: it proves the NRO boots, logs in
  and renders the world; it does not prove 30 fps.
- **Network.** Lichii ships with **Airplane mode ON**, which refuses every socket. Turn it off once in the emulator's
  own UI: **Emulation → Configure → System → Network → Enable Airplane Mode** (the left sidebar has no Network
  entry; Network is a sub-tab of System), then OK. `qt-config.ini` then keeps `airplane_mode=false` across restarts
  (editing the ini by hand did not stick). The per-game profile `custom/wow-nx.nro.ini` follows the global toggle
  (`airplane_mode\use_global=true`).
- **Logs** under `sdmc/wow-nx/`: `benilla.txt` (the app log, unbuffered), `panic.txt` (first panic), `samples.txt`
  (profiler, every 30 s with `WOWNX_PROFILE=1`), `kickoff.txt` (deko3d ring), `update.txt`. The emulator's own log is
  `%APPDATA%/Lichii/log/eden_log.txt`.

### On the console (the only fps evidence)

- Copy `target/wow-nx.nro` to `sdmc:/wow-nx/wow-nx.nro` and the user's Data to `sdmc:/wow-nx/Data`.
- `WOWNX_FPS=1` shows the overlay; `WOWNX_PROFILE=1` writes `samples.txt`, named by
  `python3 switch/profile.py samples.txt` (it defaults to the newest of
  `target/aarch64-nintendo-switch-newlib/{switch-ship,switch}/benilla.elf`; pass the ELF that matches the NRO you
  ran — `switch-ship/benilla.elf` for the release `target/wow-nx.nro`; it wants `/opt/devkitpro/.../aarch64-none-elf-nm`,
  found on Windows through `C:\opt\devkitpro`, a junction to the MSYS2 install); `WOWNX_GPU_PIPELINES=1` adds
  per-pipeline GPU spans to the 300-frame report in `benilla.txt`. Executors: `Update`, `PostUpdate` and
  `ExtractSchedule` run single-threaded by default; `WOW_MT_UPDATE=1`, `WOW_MT_POSTUPDATE=1`, `WOW_MT_EXTRACT=1`
  opt in to Bevy's multi-threaded executors (any value but `0`; `=0` or unset stays single-threaded, the default).
  The start's `executor:` lines
  in `benilla.txt` name the kind each schedule got.
- Record fps, frame ms (main thread CPU vs GPU) and the samples summary in the change's report.

## State in the tree

Done, PC checks and focused tests pass; each still needs a Switch/emulator run and a number:

- [x] Lock-free patch chain (`WorldAssets.chain: Arc<Chain>`, loaders take `&Chain`): start-up table loaders no
  longer serialize on one mutex; first frame spent ~10 s on them.
- [x] Call host: `Pair::p1_valid` validates the host once per run; members not lent skip apply/queue; all call sites
  switched. Upstream #3042/#3047.
- [x] GPU pipeline labels (`label_material_pipelines`): terrain, model, skybox, sky, celestial, star, wdl, liquid,
  clouds get their own labels in the deko3d report.
- [x] CI release profile: `switch-ship` gets thin LTO and 4 codegen units for our crates on CI only (workflow env).
- [x] Frame pacer: allocation-free cadence (stack array, in-place sort).
- [x] Ported upstream #3125 (UI material cache ages instead of wiping at 256 keys), #3127 (never-drawn doodad host
  parks its animation), #3123 (a parked model part stops counting hidden frames).
- [x] `docs/SWITCH.md` open-work notes synced; zone events are not a per-frame cost in this tree (10-tick poll).
- [x] Call host: `VmWith::turn` and `UiScript::hosted` skip validation/lend when nothing waits (`script.waiting()`,
  upstream #3048; 2 new tests pass). `with_hosted_vm` / `lent_by_world` build a fresh `SystemState`, but every
  production call site is a rare out-of-frame entry (queued world clicks, arrived bindings, console `run_repeat`,
  chat settings load) — not per frame; cache only after a profile shows it.
- [x] Upstream #3103: widget getters and OnUpdate fire with no per-call mlua rooting/handles (`benilla-mlua`,
  `benilla-ui`; `safety` 17 pass, `getter_prologue` 2 pass).
- [x] Upstream #3153 (FxHash frame/region maps; `rustc-hash` added to `benilla-ui`) and #3154 (extract borrows);
  #3138 already in the tree. `benilla-ui` 3580 tests pass; check of `benilla-ui` + `benilla-app` clean.
- [x] Upstream #3166: creature ground-clamp jobs run on the compute pool from 16 walkers (same sweeps, same
  clamp); `net::motion::spline` 45 tests pass, including the crowd-vs-groups regression test.
- [x] Upstream #3135: the `OnUpdate` walk reuses thread-local scratch buffers (no per-frame `BTreeMap`, `HashMap` or
  `HashSet` allocation), skips a frame with no `OnUpdate` when its kind has nothing to do (new `idle` checks in
  `editbox`, `scrollframe`, `tooltip`, `tick`, `messageframe`; `statusbar::update` runs under the model borrow), and
  caches `OnUpdate` presence on `Frame::has_on_update`, written by `SetScript`; the nameplate update runs only when
  the walk has plates. `rustc-hash` was already in `benilla-ui/Cargo.toml` and `Cargo.lock` from #3153, so those two
  needed no change; the other 9 files applied as-is and only the new nameplate test
  (`a_flash_runs_out_on_a_plate_moved_to_another_strata`) needed a hand add. `benilla-ui --lib` 3581 tests pass (1415
  in `script::tests::`), `cargo check -p benilla-ui -p benilla-app --lib --tests` exit 0 (only the pre-existing
  `ui_loot/net.rs` `unused_mut` warnings plus one `wgpu-hal` `unused_assignments` warning in
  `third_party/wgpu-hal/src/dx12/device.rs`). Switch NRO rebuilt at 14:39 (`BUILD_EXIT=0`, 11m03s) and booted in
  Lichii: login, char select, `net: in world as Kiaza (guid 871377)`, `loading screen: cleared (2028/2028 resident,
  66.8s)`, in-world 21–23 fps in the emulator (emulator speed, not the console), no `panic.txt`. Still needs the
  console run for an fps number.

### Open, in expected order of gain for the main thread

- [ ] Multi-threaded `Update`/`PostUpdate`/`ExtractSchedule` on Horizon: ready to measure on the console, but
  **not** defaulted. The switches are clean now (`multi_threaded_executor` in `crates/benilla-app/src/lib.rs`:
  `WOW_MT_UPDATE=1`, `WOW_MT_POSTUPDATE=1`, `WOW_MT_EXTRACT=1` opt in, any value but `0`; `=0` or unset is
  single-threaded, the default everywhere; before, any set value turned MT on, `=0` included). The start logs
  `executor: <schedule> -> <kind> (...)` into `benilla.txt` (through the logger; `println!` reaches no file on
  the Switch). Emulator A/B on one release NRO (2026-12-23 19:15 build): MT default gave 25.0–25.8 fps in the
  world with the main thread waiting 59 % of its samples and four `bevy_tasks` workers spinning ~19 % each on
  one heap mutex; the ST opt-out on the same NRO gave 32.6–36.4 fps with the main thread waiting 16 %; loading
  screen 52.3 s (MT) against 53.2 s (ST). Default them MT on `target_os = "horizon"` only after a console A/B
  (default against `WOW_MT_UPDATE=1 WOW_MT_POSTUPDATE=1 WOW_MT_EXTRACT=1` in `benilla.env`) shows a win;
  investigate the contended lock if it does not.
- [ ] Switch-only budget: 4 GB shared memory (textures, meshes, vm, Lua) and the start-up marks in `benilla.txt`.
- [ ] Console baseline: `samples.txt` in the world (standing in Stormwind and moving), fps in both, before/after.

## Test-loop status on this PC (2026-12-23)

- `sh switch/build-windows.sh -j8` builds `target/wow-nx.nro` (94.5 MB, `switch` profile, 23 min cold, 9 min
  incremental for the ports). The cold NRO booted in the emulator; the NRO with the ports above was built at 05:17
  (`BUILD_EXIT=0`) and booted in Lichii the same way.
- `sh switch/emulator.sh` boots it in Harbour's Lichii (`%APPDATA%/Lichii`): the log (of the cold NRO) shows the
  deko3d adapter `NVIDIA Tegra X1 (deko3d)`, the data load from `sdmc:/wow-nx/Data`, the boot marks, window
  1280×720, the opening movie and the login screen, and `login: env fast path — auto-submitting as oozi`.
  `WOWNX_PROFILE=1` writes `samples.txt`. So boot, rendering, logging, the env login and the profiler are testable
  here. The NRO with the ports booted the same way at 05:19 (deko3d adapter, boot marks, login screen, env fast
  path, no `panic.txt`). Combined PC check after all ports: `cargo check -p benilla-ui -p benilla-app --lib --tests`
  exit 0.
- **Emulator login and world entry verified (2026-12-23 13:20 local).** Airplane mode was turned off in Lichii's UI
  (Emulation → Configure → System → Network) and `airplane_mode=false` persisted; the emulator log shows
  `M- Network.airplane_mode: false`. `sh switch/emulator.sh` with `WOW_UNATTENDED=1` in `benilla.env` (now written
  by the script) then ran: `switch: sockets up`; `login: env fast path — auto-submitting as oozi`; `net: parked at
  the realm list — 1 realm(s) published`; `glue: the unattended pick selects "Microbot Vanilla"`; `net: realm
  "Microbot Vanilla" (51.83.79.39:39535 of 1)`; `net: parked at character select`; `char select: WOW_CHAR=Kiaza —
  fast path, by Enter World`; `net: in world as Kiaza (guid 871377)`; `loading screen: up (world entry, map Some(1))`;
  `loading screen: our player arrived - the world entry's snap`; `pipeline warm: 2279 rigs drained in 74.42s`;
  `loading screen: cleared (2028/2028 resident, 76.3s)`; then in-world `present_frames` at 24–26 fps in the emulator
  (this is the emulator's speed, not the Switch Lite's) until the 200 s timeout. No `panic.txt`; `samples.txt` was
  written. One `benilla_app::crash` WARN: `insert<SwimEvaluated>` on a despawned entity from
  `mark_swimming_creatures`; no #3166/#3138/#3103/#3153/#3154 change touches that pass, the PC smoke log has zero
  such warns, and it did not stop world entry. Without `WOW_UNATTENDED=1` (or `WOW_REALM=<name>`) the run parks at
  the realm list: the env fast path submits the login only and the realm pick needs one of those. `WOW_CHAR` then
  handles the character pick on its own at character select.
- **PC smoke after the ports: green (2026-12-23 13:41–13:42 local).** From `wow-nx`:
  `WOW_DATA="C:/Users/Roberto Jr/Desktop/wow3ds/SoloCraft 1.12.1/Data" WOW_HOST=logon.microbot-wow.net WOW_SMOKE_KEEP=1
  RUSTUP_TOOLCHAIN=1.98.1-x86_64-pc-windows-msvc CARGO_PROFILE_DEV_DEBUG=0 CARGO_PROFILE_DEV_INCREMENTAL=false
  bash scripts/smoke.sh` → `SMOKE GREEN — 2 logins + the realm walk, 0 errors, 0 panics, install untouched`, exit 0.
- **Upstream #3135 ported on PC, uncommitted on top of `6c7f9fd2` (2026-12-23 14:20 local).**
  `cargo check -p benilla-ui -p benilla-app --lib --tests` exit 0; `cargo test -p benilla-ui --lib` 3581 passed, 0
  failed, 1 ignored (the new nameplate test included). The Switch rebuild and emulator run are in the next bullet.
- **Upstream #3135 built and run on the Switch profile (2026-12-23 14:39–14:43 local).** `switch/build-windows.sh`
  now passes the checkout and rustup bin paths as arguments to the MSYS2 shell (inherited env vars were dropped there:
  `cd: null directory`); `sh switch/build-windows.sh -j8` then built `target/wow-nx.nro` (94,564,408 bytes,
  `BUILD_EXIT=0`, 11m03s). `sh switch/emulator.sh` ran the new NRO 190 s: `login: env fast path — auto-submitting as
  oozi`; `net: parked at the realm list — 1 realm(s) published`; `net: realm "Microbot Vanilla" (51.83.79.39:39535 of
  1)`; `char select: WOW_CHAR=Kiaza — fast path, by Enter World`; `net: in world as Kiaza (guid 871377)`;
  `loading screen: our player arrived - the world entry's snap`; `loading screen: cleared (2028/2028 resident, 66.8s)`;
  then in-world `present_frames` at 21–23 fps in the emulator; no `panic.txt`; `samples.txt` written; the emulator
  copy's SHA-256 equals `target/wow-nx.nro`'s. The same `SwimEvaluated` despawn warnings (`insert` and `remove`, from
  `mark_swimming_creatures`) appear; no `ERROR` lines. Not yet run on the console.
- **Release NRO for real hardware (2026-12-23 15:53 local).** The `switch-ship` profile with the CI release settings
  (`WOWNX_SHIP=1`, `CARGO_PROFILE_SWITCH_SHIP_LTO=thin`, `CARGO_PROFILE_SWITCH_SHIP_CODEGEN_UNITS=4`, `-j3`) built
  in 60m22s (`BUILD_EXIT=0`): `target/wow-nx.nro` is 96,690,232 bytes, SHA-256
  `2f1b7a8a995f2505f44c8534c4a4900ae94dbe014ef957017c4e7f803c4efe0a`, `target/wow-nx.build` = 0. It boots in Lichii:
  login, `net: realm "Microbot Vanilla" (51.83.79.39:39535 of 1)`, `char select: WOW_CHAR=Kiaza — fast path, by
  Enter World`, `net: in world as Kiaza (guid 871377)`, `loading screen: our player arrived - the world entry's
  snap`, `loading screen: cleared (2028/2028 resident, 56.3s)`, then in-world `present_frames` at 32–34 fps in the
  emulator (emulator speed, not console); no `panic.txt`, 0 `ERROR` lines, `samples.txt` written, emulator copy hash
  equals `target/wow-nx.nro`'s. The same `SwimEvaluated` despawn warnings remain. **This release NRO is the file to
  copy to the Switch: `sdmc:/wow-nx/wow-nx.nro`** with the Data folder at `sdmc:/wow-nx/Data`. It is unnumbered
  (`WOWNX_BUILD_NUMBER=0`, `dev` in the NACP), so the on-console updater stays silent (no prompt, no download). The
  same emulator run on the `switch` profile gave 21–23 fps, so the inlining profile shows even there; only the
  console run gives the 30 fps answer. Symbolize a release-run `samples.txt` with
  `target/aarch64-nintendo-switch-newlib/switch-ship/benilla.elf`.
- **Executor switches and log lines (2026-12-23 20:16 build, run 2026-12-24 02:34–02:37 UTC).**
  `crates/benilla-app/src/lib.rs` now reads the executors through `multi_threaded_executor` (any value but `0` is
  multi-threaded; `0` or unset is single-threaded) and logs each schedule's kind with `info!` after the plugins.
  PC: `cargo check -p benilla-app --lib` exit 0 (3m37s); `cargo test -p benilla-app --lib executor_default_tests`
  1 passed. The `switch-ship` NRO was rebuilt with the CI release settings (`BUILD_EXIT=0`, 27m16s):
  `target/wow-nx.nro` is 96,690,232 bytes, SHA-256
  `58770f442ad45e5fad1ab24b87199013dbabb3f9d2b2c37e65d9240ee2cfb1bb`, `target/wow-nx.build` = 0. Lichii run with
  no `WOW_MT_` lines in `benilla.env`, 200 s timeout: `benilla.txt` lines 6–8 read `executor: Update ->
  single-threaded (the default; WOW_MT_UPDATE=1 for multi-threaded)`, the same for `PostUpdate` and
  `ExtractSchedule`; `net: in world as Kiaza (guid 871377)`; `loading screen: cleared (2028/2028 resident, 53.1s)`;
  in-world `present_frames` at 31.9–35.9 fps, most reports 32–35 fps (emulator speed, not console); no `panic.txt`,
  0 `ERROR` lines, `samples.txt` written (202,410 bytes); the emulator copy's SHA-256 equals `target/wow-nx.nro`'s.
  The MT A/B numbers in the open item above were measured on the earlier 19:15 NRO, not on this one.

## Rules for agents on this goal

- One file family per agent; no two agents edit the same file in one wave.
- Verify on the PC: `cargo check -p benilla-app --lib` (MSVC, `CARGO_PROFILE_DEV_DEBUG=0`,
  `CARGO_PROFILE_DEV_INCREMENTAL=false`) and focused unit tests. A change that touches `target_os = "horizon"` code,
  the boot path or the renderer also gets a Switch build (`sh switch/build-windows.sh`) and an emulator run
  (`sh switch/emulator.sh`) before it is called done.
- No Switch build or fps claim without a run: say what was checked and what only the console can settle.
- Update this file: tick the item, note what was measured and what the next agent should pick up.
