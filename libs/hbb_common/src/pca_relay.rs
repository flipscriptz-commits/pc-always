//! PC Always: the relay's address. Name first (pcalways.com); the IP when the
//! name does not resolve. The name is looked up on its own background thread,
//! started at startup and again when the answer is old; callers (the UI
//! thread included) only read the cached answer and never wait on DNS.
//! Before the first answer the name is used.
//! Each answer that differs from the last goes to the normal log:
//! "relay: name (...)" or "relay: IP fallback (...)".

use crate::log;
use std::{
    net::ToSocketAddrs,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

/// The relay's name.
pub const RELAY_NAME: &str = "pcalways.com";
/// The relay's IP, used when the name does not resolve.
pub const RELAY_IP: &str = "64.177.41.123";

/// How long an answer is kept: the name for 10 minutes; after a failed lookup
/// the name is tried again sooner (1 minute), so the app goes back to it.
const NAME_TTL: Duration = Duration::from_secs(600);
const IP_TTL: Duration = Duration::from_secs(60);

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Pick {
    Name,
    Ip,
}

impl Pick {
    fn host(self) -> &'static str {
        match self {
            Pick::Name => RELAY_NAME,
            Pick::Ip => RELAY_IP,
        }
    }
    fn ttl(self) -> Duration {
        match self {
            Pick::Name => NAME_TTL,
            Pick::Ip => IP_TTL,
        }
    }
}

#[derive(Default)]
struct State {
    pick: Option<Pick>,
    checked: Option<Instant>,
    in_flight: bool,
}

/// Looks up a name; Ok(first address) or Err(reason).
pub type Lookup = fn(&str) -> Result<String, String>;

pub struct RelayHost {
    state: Mutex<State>,
    lookup: Lookup,
}

impl RelayHost {
    pub fn new(lookup: Lookup) -> Arc<Self> {
        Arc::new(Self {
            state: Mutex::new(State::default()),
            lookup,
        })
    }

    /// The host to use now, at once. Starts a background lookup when there is
    /// no answer yet or it is old (at most one at a time).
    pub fn host(self: &Arc<Self>) -> String {
        let mut st = self.state.lock().unwrap();
        let pick = st.pick.unwrap_or(Pick::Name);
        let stale = match st.checked {
            None => true,
            Some(t) => t.elapsed() >= pick.ttl(),
        };
        if stale && !st.in_flight {
            st.in_flight = true;
            let me = self.clone();
            let spawned = std::thread::Builder::new()
                .name("pca-relay-lookup".to_owned())
                .spawn(move || me.refresh());
            if spawned.is_err() {
                st.in_flight = false;
            }
        }
        pick.host().to_owned()
    }

    /// Current answer, if a lookup has finished.
    pub fn pick(&self) -> Option<Pick> {
        self.state.lock().unwrap().pick
    }

    fn refresh(self: Arc<Self>) {
        let result = (self.lookup)(RELAY_NAME);
        let new = if result.is_ok() { Pick::Name } else { Pick::Ip };
        let changed = {
            let mut st = self.state.lock().unwrap();
            let changed = st.pick != Some(new);
            st.pick = Some(new);
            st.checked = Some(Instant::now());
            st.in_flight = false;
            changed
        };
        if changed {
            match result {
                Ok(ip) => log::info!("relay: name ({RELAY_NAME} -> {ip})"),
                Err(e) => log::warn!("relay: IP fallback ({RELAY_NAME} did not resolve: {e}; using {RELAY_IP})"),
            }
        }
    }

    #[cfg(test)]
    fn expire(&self) {
        let mut st = self.state.lock().unwrap();
        st.checked = Some(Instant::now() - Duration::from_secs(3600));
    }
}

fn dns_lookup(name: &str) -> Result<String, String> {
    (name, crate::config::RENDEZVOUS_PORT as u16)
        .to_socket_addrs()
        .map_err(|e| e.to_string())?
        .next()
        .map(|a| a.ip().to_string())
        .ok_or_else(|| "no address".to_owned())
}

lazy_static::lazy_static! {
    static ref RELAY: Arc<RelayHost> = RelayHost::new(dns_lookup);
}

/// Starts the first lookup in the background (call once at startup).
pub fn start() {
    let _ = RELAY.host();
}

/// The relay host to use now (never waits on DNS).
pub fn host() -> String {
    RELAY.host()
}

/// [RELAY_NAME] becomes the host to use now; anything else is kept as is.
pub fn map(server: &str) -> String {
    if server.eq_ignore_ascii_case(RELAY_NAME) {
        host()
    } else {
        server.to_owned()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};

    fn wait_for(r: &Arc<RelayHost>, want: Pick) {
        let t = Instant::now();
        while r.pick() != Some(want) {
            assert!(t.elapsed() < Duration::from_secs(5), "no answer");
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    fn ok(_: &str) -> Result<String, String> {
        Ok(RELAY_IP.to_owned())
    }
    fn fail(_: &str) -> Result<String, String> {
        Err("no such host".to_owned())
    }

    #[test]
    fn name_resolves_name_is_used() {
        let r = RelayHost::new(ok);
        assert_eq!(r.host(), RELAY_NAME);
        wait_for(&r, Pick::Name);
        assert_eq!(r.host(), RELAY_NAME);
    }

    #[test]
    fn name_fails_ip_is_used() {
        let r = RelayHost::new(fail);
        assert_eq!(r.host(), RELAY_NAME); // name first, before any answer
        wait_for(&r, Pick::Ip);
        assert_eq!(r.host(), RELAY_IP);
    }

    static SLOW_GATE: AtomicBool = AtomicBool::new(false);
    static SLOW_CALLS: AtomicUsize = AtomicUsize::new(0);
    fn slow(_: &str) -> Result<String, String> {
        SLOW_CALLS.fetch_add(1, Ordering::SeqCst);
        while !SLOW_GATE.load(Ordering::SeqCst) {
            std::thread::sleep(Duration::from_millis(5));
        }
        Err("timed out".to_owned())
    }

    #[test]
    fn callers_never_wait_and_one_lookup_at_a_time() {
        let r = RelayHost::new(slow);
        let t = Instant::now();
        for _ in 0..100 {
            assert_eq!(r.host(), RELAY_NAME);
        }
        // The lookup is stuck, yet 100 calls returned at once.
        assert!(t.elapsed() < Duration::from_millis(500));
        std::thread::sleep(Duration::from_millis(50));
        assert_eq!(SLOW_CALLS.load(Ordering::SeqCst), 1);
        SLOW_GATE.store(true, Ordering::SeqCst);
        wait_for(&r, Pick::Ip);
        assert_eq!(r.host(), RELAY_IP);
    }

    static FLIP_OK: AtomicBool = AtomicBool::new(false);
    fn flip(_: &str) -> Result<String, String> {
        if FLIP_OK.load(Ordering::SeqCst) {
            Ok(RELAY_IP.to_owned())
        } else {
            Err("no such host".to_owned())
        }
    }

    #[test]
    fn back_to_name_when_it_resolves_again() {
        let r = RelayHost::new(flip);
        r.host();
        wait_for(&r, Pick::Ip);
        // Kept until old: no new lookup yet.
        FLIP_OK.store(true, Ordering::SeqCst);
        assert_eq!(r.host(), RELAY_IP);
        r.expire();
        assert_eq!(r.host(), RELAY_IP); // still served at once, lookup started
        wait_for(&r, Pick::Name);
        assert_eq!(r.host(), RELAY_NAME);
    }

    #[test]
    fn map_only_touches_the_relay_name() {
        assert_eq!(map("example.com"), "example.com");
        assert_eq!(map("1.2.3.4:21116"), "1.2.3.4:21116");
        let h = map(RELAY_NAME);
        assert!(h == RELAY_NAME || h == RELAY_IP);
    }
}
