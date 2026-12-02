// PC Always: one PIN lockout for the whole PC, shared by every caller.
//
// The per-IP limits in connection.rs still apply on top. This one counts wrong
// PINs from anywhere, so trying from many addresses does not help:
//   - wrong PINs 1-4: allowed (3rd and 4th warn "2 tries left" / "1 try left");
//   - 5th wrong PIN: locked for 1 minute;
//   - every wrong PIN after that: locked again, twice as long, up to 1 hour.
// A correct PIN resets everything. The state is kept in a small file in the
// service's config folder, so restarting the service or the PC does not reset it.

use hbb_common::{config::Config, log};
use std::{
    sync::Mutex,
    time::{SystemTime, UNIX_EPOCH},
};

pub const FREE_TRIES: u32 = 5;
const FIRST_LOCK_SECS: u64 = 60;
const MAX_LOCK_SECS: u64 = 60 * 60;

/// Login error sent for a wrong PIN: `PCA_PIN_WRONG:<tries left before a lock>`.
pub const ERR_WRONG_PREFIX: &str = "PCA_PIN_WRONG:";
/// Login error sent while locked: `PCA_PIN_LOCKED:<seconds left>`.
pub const ERR_LOCKED_PREFIX: &str = "PCA_PIN_LOCKED:";

#[derive(Default, Clone, Copy, PartialEq, Debug)]
struct State {
    fails: u32,
    locked_until: u64, // unix seconds
}

lazy_static::lazy_static! {
    static ref STATE: Mutex<Option<State>> = Mutex::new(None);
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn file() -> std::path::PathBuf {
    Config::path(format!(
        "{}_pinlock.toml",
        hbb_common::config::APP_NAME.read().unwrap()
    ))
}

fn load() -> State {
    let Ok(text) = std::fs::read_to_string(file()) else {
        return State::default();
    };
    let mut s = State::default();
    for line in text.lines() {
        if let Some((k, v)) = line.split_once('=') {
            let v = v.trim();
            match k.trim() {
                "fails" => s.fails = v.parse().unwrap_or(0),
                "locked_until" => s.locked_until = v.parse().unwrap_or(0),
                _ => {}
            }
        }
    }
    s
}

fn save(s: &State) {
    let text = format!("fails = {}\nlocked_until = {}\n", s.fails, s.locked_until);
    if let Err(e) = std::fs::write(file(), text) {
        log::error!("PIN lockout: could not save state: {}", e);
    }
}

fn with_state<R>(f: impl FnOnce(&mut State) -> R) -> R {
    let mut guard = STATE.lock().unwrap();
    let mut s = guard.unwrap_or_else(load);
    let before = s;
    let r = f(&mut s);
    if s != before {
        save(&s);
    }
    *guard = Some(s);
    r
}

/// Lock length after `fails` wrong PINs in a row (only called when fails >= FREE_TRIES).
fn lock_secs(fails: u32) -> u64 {
    let doublings = (fails - FREE_TRIES).min(10);
    (FIRST_LOCK_SECS << doublings).min(MAX_LOCK_SECS)
}

fn secs_left(s: &State, now: u64) -> Option<u64> {
    if s.locked_until <= now {
        return None;
    }
    // Never more than the longest lock, even if the clock was moved back.
    Some((s.locked_until - now).min(MAX_LOCK_SECS))
}

/// Seconds until PIN attempts are allowed again, or None if not locked.
pub fn locked_secs_left() -> Option<u64> {
    with_state(|s| secs_left(s, now()))
}

pub enum Outcome {
    /// Wrong PIN, not locked yet. Tries left before the first lock.
    Wrong(u32),
    /// Wrong PIN, now locked for this many seconds.
    Locked(u64),
}

impl Outcome {
    pub fn login_error(&self) -> String {
        match self {
            Outcome::Wrong(left) => format!("{}{}", ERR_WRONG_PREFIX, left),
            Outcome::Locked(secs) => format!("{}{}", ERR_LOCKED_PREFIX, secs),
        }
    }
}

pub fn locked_error(secs: u64) -> String {
    Outcome::Locked(secs).login_error()
}

pub fn record_failure() -> Outcome {
    let t = now();
    with_state(|s| {
        s.fails = s.fails.saturating_add(1);
        if s.fails < FREE_TRIES {
            log::warn!("Wrong PIN ({} in a row)", s.fails);
            return Outcome::Wrong(FREE_TRIES - s.fails);
        }
        let secs = lock_secs(s.fails);
        s.locked_until = t + secs;
        log::warn!(
            "Wrong PIN ({} in a row): remote access locked for {}s",
            s.fails,
            secs
        );
        Outcome::Locked(secs)
    })
}

pub fn record_success() {
    with_state(|s| *s = State::default());
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lock_doubles_up_to_an_hour() {
        let got: Vec<u64> = (5..=13).map(lock_secs).collect();
        assert_eq!(got, vec![60, 120, 240, 480, 960, 1920, 3600, 3600, 3600]);
        assert_eq!(lock_secs(u32::MAX), 3600);
    }

    #[test]
    fn secs_left_is_capped() {
        let s = State {
            fails: 5,
            locked_until: 100_000,
        };
        assert_eq!(secs_left(&s, 99_940), Some(60));
        assert_eq!(secs_left(&s, 100_000), None);
        assert_eq!(secs_left(&s, 0), Some(MAX_LOCK_SECS));
    }
}
