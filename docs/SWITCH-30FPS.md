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
  in `benilla.txt` name the kind each schedule got. `WOWNX_FPS60=1` (or `WOW_FPS60=1`) in `benilla.env`
  turns on the opt-in 60 fps mode below; every lever logs one `fps60:` line, so `benilla.txt` shows what
  the mode changed.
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
- [x] Switch-only budget: 4 GB shared memory (textures, meshes, vm, Lua) and the start-up marks in `benilla.txt`.
  Measured on the emulator: `switch: memory: process U / T MiB; heap H MiB; deko3d G MiB (textures X, buffers Y);
  lua L MiB` every 10 s (`crates/benilla-app/src/switch.rs::log_memory`). Process use comes from
  `svcGetInfo(TotalMemorySize/UsedMemorySize)` (`benilla-horizon/memory.c`), the heap from an atomic counter in the
  horizon allocator (newlib `mallinfo()` cost ~80 ms a call), deko3d from byte counters in the deko3d backend,
  Lua from `UiScript`. In-world steady state at 720p: process 3282/3285 MiB, heap ~922 MiB, deko3d 618 MiB
  (textures 282, buffers 270), Lua ~13 MiB. The console numbers are still to be read from its own `benilla.txt`.
- [ ] Console baseline: `samples.txt` in the world (standing in Stormwind and moving), fps in both, before/after.

## The 60 fps option (opt-in, `WOWNX_FPS60=1`)

`benilla_world::fps60::enabled()` reads `WOWNX_FPS60` or `WOW_FPS60` once (any value but empty or `0`). Off, every
lever is a no-op and behaviour is unchanged. On, it trims per-frame cost on the Switch:

- **Render scale 0.5** of the 720p world target (UI stays native), `WOW_RENDER_SCALE` overrides.
- **FFX glow off**: the quarter-res blur passes and the glow add are skipped; the combine/decode pass stays
  because `Skip` cameras depend on it.
- **farclip 200** (was 350) and **clutter density 0.5**, `WOW_FARCLIP` / `WOW_CLUTTER_DENSITY` override.
- **Cloud kernel** regen 8 rows per tick (was 32): quarter the per-frame work, field evolves 4× slower.
- **Particles** emission density ×0.5 (birth rate, pool size, instance count).
- **Creature ground clamp and swim marks** every 2nd frame; walkers keep their last grounded Y on the frame between.
- **Schedules** `First`, `PreUpdate`, `Last`, `FixedMain` and `RunFixedMainLoop` run single-threaded, like the
  default `Update`/`PostUpdate`/`ExtractSchedule`.
- **Blob shadows off** (`shadowLOD` 0 gate in `blob_shadow.rs`): the unit-shadow records stay empty and no
  shadow decals are projected or drawn; the CVar itself is untouched.
- **Weather spawn rate 0**: rain, snow and mist spawn nothing new (`WeatherState::density_gain` returns 0);
  particles already out drain by their lifetime.
- **UI `OnUpdate` walk every 2nd frame** (`ui_script/extract/mod.rs`): the skipped frame still advances the
  UI clock and queued events (`tick_covered`), and its time joins the next tick, so `elapsed` and `GetTime()`
  stay on real time. The `OnUpdate` handlers and kind updates therefore run at 30 Hz in the 60 fps mode.
- **Multisampling off**: `gxMultisample` is session-owned as `1`, so a saved 4x cannot stay on in the mode
  (the default is already 1; `WOW_MSAA` still wins).
- **Session-owned CVars**: `renderScale`, `farclip`, `WorldDetail`, `frillDensity`, `gxMultisample` are not
  written to `config.toml` while the mode is on, so turning it off does not keep the 60 fps values.

Not promised: whether these reach 60 fps on a console. The PC profile put the main thread at ~25 ms of work per
frame at ~34 fps on the emulator host; the levers cut a part of it (and most of the GPU fill), and the console run
with `WOWNX_FPS60=1` gives the real number.

## Test-loop status on this PC (2026-12-23)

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
  copy to the Switch: `sdmc:/wow-nx/wow-nx.nro`** (it predates the 60 fps option; superseded by the release NRO
  `a334aa9b…` with the 60 fps option at the end of this list) with the Data folder at `sdmc:/wow-nx/Data`. It is unnumbered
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
- **Memory report (2026-12-24 early).** `benilla-horizon` counts heap bytes in its allocator and reads process
  memory with `svcGetInfo`; the deko3d backend counts texture and buffer bytes; `switch.rs` logs the one-line
  `switch: memory:` report every 10 s. PC: `cargo test -p benilla-horizon` 2 passed. Debug `switch` profile
  (`BUILD_EXIT=0`, 21m56s) and release `switch-ship` profile (`BUILD_EXIT=0`, 27m44s, SHA-256
  `e8089b12856afb3f7c9a4b812a1d7455e5e97c22a4d34479918cc7c549571a0a`, 89,665,592 bytes) built and ran in Lichii
  (200 s): `net: in world as Kiaza (guid 871377)`, `loading screen: cleared (2028/2028 resident, 47.6s)`, in-world
  `present_frames` at 41.5–46.9 fps (the emulator host was faster that evening; an older NRO re-run the same day also
  gave 43–44 fps, so this is host variance, not the binary), no `panic.txt`, 0 `ERROR` lines, `samples.txt` written.
  The memory lines read start 3282/3285 MiB process, heap 383 MiB, deko3d 81 MiB; in world heap ~922 MiB, deko3d
  618 MiB (textures 282, buffers 270), Lua 12.8→13.3 MiB.
- **60 fps option, first build (2026-12-24 05:46 UTC).** Ten agents built the opt-in mode (see the section
  above), plus the lead's session-owned CVar fix in `cvars/mod.rs` and the remaining schedules single-threaded
  in `lib.rs`. PC: `cargo check -p benilla-app --lib` exit 0; `cargo test -p benilla-world --features bevy/bevy_gilrs
  --lib` 650 passed, 0 failed (the new `fps60`, cloud, farclip and clutter tests included; plain `cargo test -p
  benilla-world` alone does not compile its test binary because `boot.rs` names `bevy::gilrs` and only the app crate
  turns that bevy feature on). Debug `switch` profile NRO (`BUILD_EXIT=0`, 13m26s,
  94,597,176 bytes, SHA-256 `3710cd48b56acd59185a626e53fbb8a8d7ac16c48576c541e41755fde7257d9d`). Lichii run with
  `WOWNX_FPS60=1` in `benilla.env` (210 s): all ten `fps60:` lines in `benilla.txt` (mode on, farclip 200, cloud
  regen 8 rows, clutter 0.5, particle x0.5, render scale 0.5, five schedules single-threaded, glow off, creature
  clamp every 2nd frame, present Fifo 60 Hz), `net: in world as Kiaza (guid 871377)`, `loading screen: cleared
  (1521/1521 resident, 53.9s)`, then in-world `present_frames` at 28–31 fps in the emulator, no `panic.txt`,
  0 `ERROR` lines. Emulator fps is host-bound and varies (other NROs gave 32–47 fps on this PC), so this run only
  proves the mode boots and renders; the console run gives the number. After that run the lead moved the
  five-schedule single-threaded block in `lib.rs` out of the render-app branch (an audit fix) and made the farclip/
  clutter `fps60:` lines log once; `cargo check -p benilla-app --lib` exit 0. The `switch` profile NRO was rebuilt
  with those fixes (`BUILD_EXIT=0`, 14m03s, 94,580,792 bytes, SHA-256
  `fb2c67b8b967647df59a7d5f47e5ab6e9632ae62c054a8b42ef753bd0d312ea5`) and ran in Lichii with `WOWNX_FPS60=1`
  (185 s): all ten `fps60:` lines, `net: in world as Kiaza (guid 871377)`, `loading screen: cleared (1521/1521
  resident, 56.1s)`, in-world 27–29 fps in the emulator, no `panic.txt`, 0 `ERROR` lines. No clean emulator A/B
  against the mode off exists yet (the earlier mode-off attempt was starved by two stray `cargo test` processes).
- **60 fps option, clean emulator A/B on one NRO (2026-12-24 08:46–08:53 UTC).** Same debug `switch` NRO
  (`fb2c67b8…`), Lichii on a quiet PC (no `cargo`/`rustc` running), 200 s timeout each, `WOWNX_FPS60=1` in
  `benilla.env` then removed. Mode ON: all ten `fps60:` lines, loading cleared at 70.1 s (1521/1521 resident),
  in-world `present_frames` 24.0, 25.1, 26.4, 27.2, 25.2, 26.6, 27.9 fps (median ~26.4). Mode OFF: no `fps60:`
  lines, loading cleared at 66.8 s (2028/2028 resident), in-world 23.2, 23.8, 23.6, 20.9, 21.2, 23.3 fps
  (median ~23.3). No `panic.txt`, 0 `ERROR` lines. So the mode is about 13 % faster on the emulator host, and
  the emulator stays host-bound well short of 60; the console run is still the only real 60 fps evidence.
  A PC profile of the mode-off `samples.txt` (`switch/profile.py`, debug ELF) shows the main thread spread thin,
  not one hotspot: 17 % waiting (`condvarWaitTimeout`, render thread), 4 % `svcArbitrateLock` (malloc lock),
  1.9 % `memmove`, 1.4 % `mark_dirty_trees`, 1.3 % cloud regen, 1.1 % collision `cast_move`, ~0.6–0.9 % each
  for visibility, UI extract/traversal and particles.
- **60 fps option, next CPU cuts (2026-12-24 ~09:40 UTC).** Added behind the same switch: blob shadows off
  (`blob_shadow.rs` gate), weather spawn rate 0 (`weather/mod.rs::density_gain`), UI `OnUpdate` walk every 2nd
  frame (`ui_script/extract/mod.rs`, skipped frame uses `tick_covered`, time joins the next tick) and
  `gxMultisample` session-owned as 1 (`cvars/mod.rs`). PC: `cargo check -p benilla-app --lib` exit 0 (4m49s).
  Debug `switch` profile NRO (`BUILD_EXIT=0`, 15m33s, 94,601,272 bytes, SHA-256
  `0f3b4f71078f967c9394b0dd8155bb55fd92f2ec1bf3f022da8c217a8ac1a831`, `target/wow-nx.build` = 0). Lichii run with
  `WOWNX_FPS60=1` (200 s): all fourteen `fps60:` lines (mode, farclip 200, cloud regen 8 rows, clutter 0.5,
  particles x0.5, blob shadows off, render scale 0.5, five schedules single-threaded, gxMultisample 1, glow off,
  creature clamp every 2nd frame, UI walk every 2nd frame, present Fifo 60 Hz, weather spawn rate 0),
  `net: in world as Kiaza (guid 871377)`, `loading screen: cleared (1521/1521 resident, 65.1s)`, in-world
  `present_frames` at 25.3–27.2 fps in the emulator (median ~26.2, the same host-bound range as before), no
  `panic.txt`, 0 `ERROR` lines. No unit tests were run for these cuts (`benilla-world` weather test and
  `blob_shadow` shadowLOD test still assert the mode-off values); the console run with `WOWNX_FPS60=1` is
  still the open item. The 13 % A/B figure belongs to the v1 NRO (`fb2c67b8…`); the v2 NRO has only a mode-on arm.
  The release `switch-ship` NRO on disk (`e8089b12…` below) predates the 60 fps option, so it carries no mode: rebuild
  `switch-ship` (`WOWNX_SHIP=1 CARGO_PROFILE_SWITCH_SHIP_LTO=thin CARGO_PROFILE_SWITCH_SHIP_CODEGEN_UNITS=4
  sh switch/build-windows.sh -j3`) before the console run with `WOWNX_FPS60=1`.
- **60 fps option, test seam and unit tests (2026-12-24 ~11:45 UTC).** `benilla_world::fps60::forced(on, f)` is
  the test seam: it forces `enabled()` to `on` on the calling thread for the scope of `f`, restores the outer
  value after (nested scopes too), and does not touch the env. `due_at` stays private. Each lever keeps its rule
  in a plain function of the switch that the test calls: `WeatherState::density_gain` (weather rate 0),
  `shadow_lod_at(lod, sixty)` (blob-shadow gate), `ui_walk_skips(sixty, frame)` (UI walk skips the odd frames)
  and `session_values` (`gxMultisample` owned as 1 unless `WOW_MSAA`). Unit tests added:
  `weather::tests::fps60_mode_zeroes_weather_density_gain`,
  `blob_shadow::tests::fps60_mode_closes_the_shadow_gate`,
  `ui_script::extract::ui_walk_stride_tests::the_ui_walk_skips_every_other_frame_only_in_the_60_fps_mode`,
  `cvars::tests::fps60_mode_pins_gxmultisample_to_one_for_the_session`, and
  `fps60::tests::forced_sets_the_switch_only_inside_its_scope`. PC:
  `cargo test -p benilla-world --features bevy/bevy_gilrs --lib -- fps60` 4 passed, exit 0;
  `cargo test -p benilla-app --lib -- fps60 ui_walk_stride` 3 passed, exit 0;
  `cargo check -p benilla-app --lib` exit 0. The wall test passes (4 passed: 220 items, 110 leaks under the
  ceiling 111, 110 published); it was red at HEAD because `fps60::enabled` and `fps60::due` were unpublished
  leaks, and the three `fps60` items the app names (`enabled`, `due`, `frame`) are now published rows in
  `world_api_wall.rs`. Mode off is unchanged; no Switch build or emulator run was made for this test-only change
  (no `target_os = "horizon"` code, boot path or renderer touched).
- **60 fps option, release `switch-ship` NRO (2026-12-24 ~10:22 UTC).** `WOWNX_SHIP=1
  CARGO_PROFILE_SWITCH_SHIP_LTO=thin CARGO_PROFILE_SWITCH_SHIP_CODEGEN_UNITS=4 sh switch/build-windows.sh -j3`
  built in 35m43s (`BUILD_EXIT=0`): `target/wow-nx.nro` is 89,608,248 bytes, SHA-256
  `a334aa9b61a76799fb817b03d47706e5fc8d9cda0ae82427514a8c2f9f62e87d`, `target/wow-nx.build` = 0. It has the
  60 fps option (still off without `WOWNX_FPS60=1`); superseded by the release NRO `0e776580…` at the end of this
  list. Lichii runs with `WOWNX_FPS60=1` in `benilla.env`: 240 s run with all fourteen `fps60:` lines,
  `net: in world as Kiaza (guid 871377)`, `loading screen: cleared (1521/1521 resident, 54.8s)`, in-world
  `present_frames` at 34.5–37.4 fps in the emulator (median ~36; the host varies between runs, so this is no speed
  claim), `samples.txt` written (222,099 bytes), in-world memory heap 760 MiB, deko3d 507 MiB (textures 233, buffers
  208), no `panic.txt`, 0 `ERROR` lines, one pre-existing `TOSText: Unknown element type` UI WARN. **UI check in
  Lichii (hover, tooltip, portrait pane, chat fade): not possible from the frame.** The emulator's own
  Tools → Capture Screenshot of this NRO with the mode on is a flat grey 1280×720 frame (the rain and blob shadow
  are gone, as the weather-0 and shadow-off levers expect); the same NRO with the mode off and the older release
  NRO `e8089b12…` (no 60 fps option) show a sky frame with rain and one blob shadow and no terrain or UI either. So
  the emulator frame carries no UI for any NRO here; the logs show the UI came up (`ui_script: in-game UI up in
  6124 ms`) and no UI error fired. Viewing the UI with the new 30 Hz walk still needs a PC run or the console.

- **60 fps option, release `switch-ship` NRO with the test seam (2026-12-25 ~14:57 UTC).** Built at `086fd470` with
  `WOWNX_SHIP=1 CARGO_PROFILE_SWITCH_SHIP_LTO=thin CARGO_PROFILE_SWITCH_SHIP_CODEGEN_UNITS=4 sh switch/build-windows.sh
  -j3` in 36m51s (`BUILD_EXIT=0`): `target/wow-nx.nro` was 89,579,576 bytes, SHA-256
  `0e776580308988643b65b25df50f3c012b735d1a0e713832ecdad2c66c2ec1b3`, `target/wow-nx.build` = 0. **This is the file
  to copy to the Switch (`sdmc:/wow-nx/wow-nx.nro`)**; it has the 60 fps option, the test seam and the unit tests, and
  the NRO contains the `WOWNX_FPS60` and `fps60:` strings. The homebrew menu icon was added on 2026-12-25 without a
  recompile: `switch/icon.jpg` (256×256 JPEG on white, made from `docs/images/app-icon.png`) is passed as
  `--icon=switch/icon.jpg` to `elf2nro` in `switch/build-benilla.sh`, and the same `elf2nro` step was re-run on the
  existing `switch-ship` ELF. The NRO is now 89,606,362 bytes (the icon adds 26,786 bytes), SHA-256
  `5c16b2dec7b0d60673fe1d70cfc279c298da9344a82e083107a96ca281073bf4`; the icon bytes are inside it, the rest of the
  file is unchanged. Booted in Lichii on 2026-12-25 (200 s timeout, `WOWNX_FPS60=1` in the staged `benilla.env`, the
  emulator copy's SHA-256 equals `target/wow-nx.nro`'s): all fourteen `fps60:` lines, `net: realm "Microbot Vanilla"`,
  `net: in world as Kiaza (guid 871377)`, `loading screen: cleared (1521/1521 resident, 54.5s)`, no `panic.txt`,
  0 `ERROR` lines, `samples.txt` written. The one `present_frames` report read 3.0 fps (334 ms a frame, 1783 pipelines
  made in 31.5 s) and audio underrun warnings ran to the end, so the host was heavily loaded during that window; the
  earlier release run on the same profile read 34–37 fps, and emulator fps is no console number. Not yet run on the
  console after the icon was added. It is unnumbered (`WOWNX_BUILD_NUMBER=0`, `dev` in the
  NACP), so the on-console updater stays silent. Steps to run it on the Switch with the mode on: (1) copy
  `target/wow-nx.nro` to `sdmc:/wow-nx/wow-nx.nro`; (2) keep the 1.12.1 client's `Data` folder at
  `sdmc:/wow-nx/Data`; (3) in `sdmc:/wow-nx/benilla.env` add the line `WOWNX_FPS60=1` (also `WOWNX_FPS=1` for the
  overlay and `WOWNX_PROFILE=1` for `samples.txt`), next to the existing `WOW_HOST`, `WOW_USER` and `WOW_PASS`
  lines; (4) start wow-nx from the homebrew menu; (5) open the world and read the fps overlay, then check
  `sdmc:/wow-nx/benilla.txt` for the `fps60:` lines (fourteen in the earlier release run). To go back to normal,
  remove the line or set `WOWNX_FPS60=0`. Record fps, frame ms and the `samples.txt` summary in this bullet. No
  emulator run was made on this NRO yet (the `a334aa9b…` build ran in Lichii with the mode on, as the bullet above
  records); the console run is the fps evidence.

## Rules for agents on this goal

- One file family per agent; no two agents edit the same file in one wave.
- Verify on the PC: `cargo check -p benilla-app --lib` (MSVC, `CARGO_PROFILE_DEV_DEBUG=0`,
  `CARGO_PROFILE_DEV_INCREMENTAL=false`) and focused unit tests. A change that touches `target_os = "horizon"` code,
  the boot path or the renderer also gets a Switch build (`sh switch/build-windows.sh`) and an emulator run
  (`sh switch/emulator.sh`) before it is called done.
- No Switch build or fps claim without a run: say what was checked and what only the console can settle.
- Update this file: tick the item, note what was measured and what the next agent should pick up.
