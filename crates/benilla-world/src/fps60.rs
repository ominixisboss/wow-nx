//! The 60 fps option: one env switch, `WOWNX_FPS60=1` or `WOW_FPS60=1`, that lets the world
//! spend less per frame so a slow device (the Switch) can present at 60 Hz. Off by default and
//! read once: without the env every lever below is a no-op and behaviour is unchanged.
//!
//! The switch is the shared seam between independent levers (render scale, glow, view distance,
//! cloud cadence, particle budget, collision cadence): each one asks [`enabled`] whether to trim
//! itself, and a per-frame system in [`plugin`] bumps [`frame`] so a lever can run on every
//! n-th frame with [`due`] / [`every`]. A value of `""` or `"0"` leaves the mode off, as does an
//! unset env, so `WOWNX_FPS60=0` in a config file turns it off explicitly.

use std::cell::Cell;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering};

use bevy::prelude::*;

/// Whether the 60 fps mode is on, read from the process env once.
static ON: OnceLock<bool> = OnceLock::new();
/// Frames ticked since the frame counter's system was installed; 0 before the first tick.
static FRAME: AtomicU64 = AtomicU64::new(0);

thread_local! {
    /// Test seam: this thread's forced value of the switch, `None` when unset.
    static TEST_ON: Cell<Option<bool>> = const { Cell::new(None) };
}

/// The env variable's value, as the switch reads it: set and neither empty nor `"0"`.
fn env_on(name: &str) -> bool {
    matches!(std::env::var(name), Ok(v) if !v.is_empty() && v != "0")
}

/// Whether the 60 fps mode is on (`WOWNX_FPS60` or `WOW_FPS60`, any value but `""` / `"0"`).
/// Cached: the env is read once, and the first call logs the mode. Inside [`forced`] the forced
/// value wins.
pub fn enabled() -> bool {
    if let Some(on) = TEST_ON.with(Cell::get) {
        return on;
    }
    *ON.get_or_init(|| {
        let on = env_on("WOWNX_FPS60") || env_on("WOW_FPS60");
        if on {
            info!("fps60: 60 fps mode on (WOWNX_FPS60/WOW_FPS60); default behaviour is unchanged without it");
        }
        on
    })
}

/// Test seam: runs `f` with [`enabled`] forced to `on` on this thread, whatever the env says, and
/// restores the previous state after. Tests use it to check the mode-on branch of a lever beside
/// its mode-off branch; production code never calls it.
#[doc(hidden)]
pub fn forced<T>(on: bool, f: impl FnOnce() -> T) -> T {
    struct Restore(Option<bool>);
    impl Drop for Restore {
        fn drop(&mut self) {
            TEST_ON.with(|cell| cell.set(self.0));
        }
    }
    let previous = TEST_ON.with(|cell| cell.replace(Some(on)));
    let _restore = Restore(previous);
    f()
}

/// The per-frame counter [`plugin`] bumps in `First`; every system in the same frame sees the
/// same value.
pub fn frame() -> u64 {
    FRAME.load(Ordering::Relaxed)
}

/// [`due`] with the switch and frame passed in, for tests.
fn due_at(on: bool, frame: u64, every: u64) -> bool {
    every <= 1 || !on || frame % every == 0
}

/// True when a lever that runs every `every` frames should run this frame: always when the mode
/// is off or `every <= 1`, otherwise on every n-th frame counted from [`frame`] 0.
pub fn due(every: u64) -> bool {
    due_at(enabled(), frame(), every)
}

/// `every` when the mode is on, else 1: the stride for a loop that walks one item in `every`
/// when the mode is on and all items when it is off.
pub fn every(every: u64) -> u64 {
    if enabled() { every.max(1) } else { 1 }
}

/// Bumps [`frame`] once per frame in `First`.
fn tick_frame() {
    FRAME.fetch_add(1, Ordering::Relaxed);
}

/// Installs the frame counter. Adds no other behaviour.
pub fn plugin(app: &mut App) {
    app.add_systems(First, tick_frame);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn due_is_every_frame_when_off_or_every_one() {
        assert!(due_at(false, 7, 4));
        assert!(due_at(true, 7, 1));
        assert!(due_at(true, 7, 0));
    }

    #[test]
    fn due_hits_every_nth_frame_when_on() {
        let hits: Vec<u64> = (0..8).filter(|&f| due_at(true, f, 4)).collect();
        assert_eq!(hits, vec![0, 4]);
    }

    /// [`forced`] drives [`enabled`] inside its scope, restores the switch after, and nests.
    #[test]
    fn forced_sets_the_switch_only_inside_its_scope() {
        let base = enabled();
        assert!(forced(true, enabled));
        assert!(!forced(false, enabled));
        assert_eq!(enabled(), base);
        assert!(forced(true, || {
            assert!(enabled());
            assert!(!forced(false, enabled));
            assert!(enabled(), "the inner scope restores the outer one");
            true
        }));
        assert_eq!(enabled(), base);
    }
}
