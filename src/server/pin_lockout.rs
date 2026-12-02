// PC Always: lockout for wrong 6-digit codes. Used for the PC PIN (on the home
// PC, shared by every caller) and for the stick's Passcode (on the stick).
//
//   - wrong codes 1-4: allowed (3rd and 4th warn "2 tries left" / "1 try left");
//   - 5th wrong code: locked for 1 minute;
//   - every wrong code after that: locked again, twice as long, up to 1 hour.
// A right code resets everything. The state is kept in a small file next to
// the other settings, so restarting does not reset it.
//
// For the PC PIN, the per-IP limits in connection.rs still apply on top.

use hbb_common::{config::Config, log};
use std::{
    sync::Mutex,
    time::{SystemTime, UNIX_EPOCH},
};

pub const FREE_TRIES: u32 = 5;
const FIRST_LOCK_SECS: u64 = 60;
const MAX_LOCK_SECS: u64 = 60 * 60;

/// Login error sent for a wrong PC PIN: `PCA_PIN_WRONG:<tries left before a lock>`.
pub const ERR_WRONG_PREFIX: &str = "PCA_PIN_WRONG:";
/// Login error sent while the PC PIN is locked: `PCA_PIN_LOCKED:<seconds left>`.
pub const ERR_LOCKED_PREFIX: &str = "PCA_PIN_LOCKED:";

#[derive(Default, Clone, Copy, PartialEq, Debug)]
struct State {
    fails: u32,
    locked_until: u64, // unix seconds
}

pub struct Lockout {
    /// File name suffix, e.g. "_pinlock" gives PCAlways_pinlock.toml.
    suffix: &'static str,
    /// What is being typed, for the log.
    what: &'static str,
    state: Mutex<Option<State>>,
}

/// The home PC's PC PIN.
pub static PC_PIN: Lockout = Lockout::new("_pinlock", "PC PIN");
/// The USB stick's Passcode.
pub static STICK_PASSCODE: Lockout = Lockout::new("_sticklock", "Passcode");

pub enum Outcome {
    /// Wrong code, not locked yet. Tries left before the first lock.
    Wrong(u32),
    /// Wrong code, now locked for this many seconds.
    Locked(u64),
}

impl Outcome {
    /// The PC PIN login error for this outcome.
    pub fn login_error(&self) -> String {
        match self {
            Outcome::Wrong(left) => format!("{}{}", ERR_WRONG_PREFIX, left),
            Outcome::Locked(secs) => format!("{}{}", ERR_LOCKED_PREFIX, secs),
        }
    }

    /// "wrong:<left>" or "locked:<secs>", for the Passcode screen.
    pub fn short(&self) -> String {
        match self {
            Outcome::Wrong(left) => format!("wrong:{}", left),
            Outcome::Locked(secs) => format!("locked:{}", secs),
        }
    }
}

pub fn locked_error(secs: u64) -> String {
    Outcome::Locked(secs).login_error()
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Lock length after `fails` wrong codes in a row (only called when fails >= FREE_TRIES).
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

impl Lockout {
    const fn new(suffix: &'static str, what: &'static str) -> Self {
        Self {
            suffix,
            what,
            state: Mutex::new(None),
        }
    }

    fn file(&self) -> std::path::PathBuf {
        Config::path(format!(
            "{}{}.toml",
            hbb_common::config::APP_NAME.read().unwrap(),
            self.suffix
        ))
    }

    fn load(&self) -> State {
        let Ok(text) = std::fs::read_to_string(self.file()) else {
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

    fn save(&self, s: &State) {
        let file = self.file();
        if let Some(dir) = file.parent() {
            std::fs::create_dir_all(dir).ok();
        }
        let text = format!("fails = {}\nlocked_until = {}\n", s.fails, s.locked_until);
        if let Err(e) = std::fs::write(file, text) {
            log::error!("{} lockout: could not save state: {}", self.what, e);
        }
    }

    fn with_state<R>(&self, f: impl FnOnce(&mut State) -> R) -> R {
        let mut guard = self.state.lock().unwrap();
        let mut s = guard.unwrap_or_else(|| self.load());
        let before = s;
        let r = f(&mut s);
        if s != before {
            self.save(&s);
        }
        *guard = Some(s);
        r
    }

    /// Seconds until a code may be tried again, or None if not locked.
    pub fn locked_secs_left(&self) -> Option<u64> {
        self.with_state(|s| secs_left(s, now()))
    }

    pub fn record_failure(&self) -> Outcome {
        let t = now();
        let what = self.what;
        self.with_state(|s| {
            s.fails = s.fails.saturating_add(1);
            if s.fails < FREE_TRIES {
                log::warn!("Wrong {} ({} in a row)", what, s.fails);
                return Outcome::Wrong(FREE_TRIES - s.fails);
            }
            let secs = lock_secs(s.fails);
            s.locked_until = t + secs;
            log::warn!(
                "Wrong {} ({} in a row): locked for {}s",
                what,
                s.fails,
                secs
            );
            Outcome::Locked(secs)
        })
    }

    pub fn record_success(&self) {
        self.with_state(|s| *s = State::default());
    }
}

// The PC PIN, as used by connection.rs.
pub fn locked_secs_left() -> Option<u64> {
    PC_PIN.locked_secs_left()
}

pub fn record_failure() -> Outcome {
    PC_PIN.record_failure()
}

pub fn record_success() {
    PC_PIN.record_success()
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
