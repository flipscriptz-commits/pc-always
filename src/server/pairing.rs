// PC Always: paired devices on the home PC.
//
// After a right PC PIN, a stick (or an installed copy) can ask to be paired.
// The home PC then makes a random 32-byte key and sends it once. Here it keeps
// only a SHA-256 of that key, the device's fingerprint (a hash of the stick's
// hardware serial, or of the computer's id), a name and two dates. A stolen
// copy of this file is not enough to log in.
//
// A paired device logs in with its key instead of the PC PIN. The key only
// works together with the same device fingerprint, and Remove stops it at
// once, closing any session it has open. Changing the PC PIN removes them all.
//
// Each entry also records what the device is: a USB stick or an installed
// copy. In stick-only mode (on by default) only paired sticks get in. Entries
// paired before this was recorded have no kind, and what such a device claims
// is never trusted: under stick-only it stays refused until it is paired
// again through setup or recovery.

use hbb_common::{
    config::Config,
    log,
    sha2::{Digest, Sha256},
    sodiumoxide::randombytes::randombytes,
};
use serde_derive::{Deserialize, Serialize};
use std::{
    sync::Mutex,
    time::{SystemTime, UNIX_EPOCH},
};

pub const KEY_LEN: usize = 32;
/// Device kinds.
pub const KIND_STICK: &str = "stick";
pub const KIND_COMPUTER: &str = "computer";
/// Paired with the PC PIN: the device's own claim is not trusted.
pub const KIND_UNVERIFIED: &str = "";
/// Login error under stick-only mode for anything but a paired stick.
pub const ERR_STICK_ONLY: &str = "PCA_STICK_ONLY";
/// Config option: "N" turns stick-only mode off; anything else leaves it on.
pub const OPTION_STICK_ONLY: &str = "pca-stick-only";
/// Login error for a key that is not (or no longer) paired.
pub const ERR_PAIR_INVALID: &str = "PCA_PAIR_INVALID";
const MAX_NAME: usize = 64;

#[derive(Serialize, Deserialize, Clone, Debug, Default, PartialEq)]
pub struct Paired {
    pub id: String,
    pub name: String,
    /// Hex SHA-256 of the key. Never sent to the UI.
    #[serde(default)]
    pub key_hash: String,
    /// Hex fingerprint of the device.
    #[serde(default)]
    pub device_fp: String,
    pub paired_at: u64,
    pub last_used: u64,
    /// KIND_STICK or KIND_COMPUTER; empty for entries from before it was kept.
    #[serde(default)]
    pub kind: String,
}

/// Stick-only mode: only paired USB sticks may connect. On by default, but
/// only once the home PC has a recovery code: a PC set up before Phase 3, or
/// installed from the MSI without a stick, keeps it off until "Finish setup",
/// so nobody is locked out.
pub fn stick_only() -> bool {
    stick_only_state(
        &Config::get_option(OPTION_STICK_ONLY),
        super::recovery::has_code(),
    ) == STATE_ON
}

pub const STATE_ON: &str = "on";
pub const STATE_OFF: &str = "off";
/// No recovery code yet: "Finish setup to turn on Stick-only mode".
pub const STATE_NEEDS_SETUP: &str = "needs-setup";

/// Stick-only mode from its option and whether a recovery code exists.
pub fn stick_only_state(option: &str, has_recovery_code: bool) -> &'static str {
    if !has_recovery_code {
        STATE_NEEDS_SETUP
    } else if option == "N" {
        STATE_OFF
    } else {
        STATE_ON
    }
}

/// The current state, for the home PC's settings.
pub fn current_stick_only_state() -> &'static str {
    stick_only_state(
        &Config::get_option(OPTION_STICK_ONLY),
        super::recovery::has_code(),
    )
}

/// A device kind as reported by a device; anything unknown is a computer.
pub fn clean_kind(kind: &str) -> &'static str {
    if kind == KIND_STICK {
        KIND_STICK
    } else {
        KIND_COMPUTER
    }
}

lazy_static::lazy_static! {
    static ref STORE: Mutex<Option<Vec<Paired>>> = Mutex::new(None);
    /// Live connections that logged in (or paired) with a key: (conn id, paired id).
    static ref CONNS: Mutex<Vec<(i32, String)>> = Default::default();
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{:02x}", x)).collect()
}

/// Equal, without stopping at the first difference.
fn same(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).fold(0u8, |x, (p, q)| x | (p ^ q)) == 0
}

pub fn key_hash(key: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(b"pca-pair-key");
    h.update(key);
    hex(&h.finalize())
}

fn file() -> std::path::PathBuf {
    Config::path(format!(
        "{}_paired.json",
        hbb_common::config::APP_NAME.read().unwrap()
    ))
}

fn load() -> Vec<Paired> {
    match std::fs::read_to_string(file()) {
        Ok(text) => serde_json::from_str(&text).unwrap_or_else(|e| {
            log::error!("Paired devices file is damaged: {}", e);
            vec![]
        }),
        Err(_) => vec![],
    }
}

fn save(list: &[Paired]) {
    let path = file();
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).ok();
    }
    match serde_json::to_string_pretty(list) {
        Ok(text) => {
            if let Err(e) = std::fs::write(&path, text) {
                log::error!("Could not save paired devices: {}", e);
            }
        }
        Err(e) => log::error!("Could not save paired devices: {}", e),
    }
}

fn with_store<R>(f: impl FnOnce(&mut Vec<Paired>) -> R) -> R {
    let mut guard = STORE.lock().unwrap();
    let mut list = guard.take().unwrap_or_else(load);
    let before = list.clone();
    let r = f(&mut list);
    if list != before {
        save(&list);
    }
    *guard = Some(list);
    r
}

fn clean_name(name: &str) -> String {
    let n: String = name
        .chars()
        .filter(|c| !c.is_control())
        .take(MAX_NAME)
        .collect();
    let n = n.trim();
    if n.is_empty() {
        "Unnamed device".to_owned()
    } else {
        n.to_owned()
    }
}

/// Pairs a device of [kind]. Returns (paired id, the key to send it once).
pub fn add(name: &str, device_fp: &[u8], kind: &str) -> (String, Vec<u8>) {
    let key = randombytes(KEY_LEN);
    let id = add_with_hash(name, device_fp, kind, &key_hash(&key));
    (id, key)
}

/// Pairs a device whose key the device made itself; only its hash is known
/// here (first setup from a stick). Returns the paired id.
pub fn add_with_hash(name: &str, device_fp: &[u8], kind: &str, hash: &str) -> String {
    let id = hex(&randombytes(4));
    let t = now();
    let entry = Paired {
        id: id.clone(),
        name: clean_name(name),
        key_hash: hash.to_owned(),
        device_fp: hex(device_fp),
        paired_at: t,
        last_used: t,
        kind: if kind == KIND_STICK || kind == KIND_COMPUTER { kind } else { KIND_UNVERIFIED }
            .to_owned(),
    };
    log::info!("Paired a new {}: {} ({})", entry.kind, entry.name, id);
    with_store(|list| {
        // Pairing the same device again replaces its old key.
        list.retain(|p| p.device_fp != entry.device_fp);
        list.push(entry);
    });
    id
}

/// The paired (id, kind) for this key and device, if it is paired. Updates
/// "last used". The kind is the one recorded at pairing; "" for old entries.
pub fn verify(key: &[u8], device_fp: &[u8]) -> Option<(String, String)> {
    if key.len() != KEY_LEN || device_fp.is_empty() {
        return None;
    }
    let h = key_hash(key);
    let fp = hex(device_fp);
    with_store(|list| {
        let p = list
            .iter_mut()
            .find(|p| same(p.key_hash.as_bytes(), h.as_bytes()) && p.device_fp == fp)?;
        p.last_used = now();
        Some((p.id.clone(), p.kind.clone()))
    })
}

/// Whether any device is paired.
pub fn any() -> bool {
    with_store(|list| !list.is_empty())
}

/// Paired devices for the UI, as JSON: [{id, name, paired_at, last_used}].
pub fn list_json() -> String {
    let list: Vec<serde_json::Value> = with_store(|list| {
        list.iter()
            .map(|p| {
                serde_json::json!({
                    "id": p.id,
                    "name": p.name,
                    "paired_at": p.paired_at,
                    "last_used": p.last_used,
                    "kind": p.kind,
                })
            })
            .collect()
    });
    serde_json::Value::Array(list).to_string()
}

/// Notes a live connection that used (or got) a key, so Remove can close it.
pub fn note_conn(conn_id: i32, paired_id: &str) {
    let mut conns = CONNS.lock().unwrap();
    conns.retain(|(c, _)| *c != conn_id);
    conns.push((conn_id, paired_id.to_owned()));
}

pub fn forget_conn(conn_id: i32) {
    CONNS.lock().unwrap().retain(|(c, _)| *c != conn_id);
}

fn close_conns_of(ids: &[String]) {
    let conn_ids: Vec<i32> = CONNS
        .lock()
        .unwrap()
        .iter()
        .filter(|(_, p)| ids.contains(p))
        .map(|(c, _)| *c)
        .collect();
    if !conn_ids.is_empty() {
        log::info!("Closing sessions of removed devices: {:?}", conn_ids);
        super::connection::pca_close_conns(&conn_ids);
    }
}

/// Removes one paired device ("*" for all). Its key stops working at once and
/// its open sessions are closed.
pub fn remove(id: &str) {
    let removed: Vec<String> = with_store(|list| {
        let ids: Vec<String> = list
            .iter()
            .filter(|p| id == "*" || p.id == id)
            .map(|p| p.id.clone())
            .collect();
        list.retain(|p| !ids.contains(&p.id));
        ids
    });
    if !removed.is_empty() {
        log::info!("Removed paired devices: {:?}", removed);
        close_conns_of(&removed);
    }
}

pub fn remove_all() {
    remove("*");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_are_cleaned() {
        assert_eq!(clean_name("  SanDisk\n Ultra "), "SanDisk Ultra");
        assert_eq!(clean_name(""), "Unnamed device");
        assert_eq!(clean_name(&"x".repeat(200)).len(), MAX_NAME);
    }

    #[test]
    fn key_hash_is_stable_and_salted() {
        assert_eq!(key_hash(b"abc"), key_hash(b"abc"));
        assert_ne!(key_hash(b"abc"), key_hash(b"abd"));
        assert_eq!(key_hash(b"abc").len(), 64);
    }

    #[test]
    fn unknown_kinds_are_computers() {
        assert_eq!(clean_kind("stick"), KIND_STICK);
        assert_eq!(clean_kind("computer"), KIND_COMPUTER);
        assert_eq!(clean_kind(""), KIND_COMPUTER);
        assert_eq!(clean_kind("Stick"), KIND_COMPUTER);
    }

    #[test]
    fn old_entries_have_no_kind() {
        // Paired before Phase 3: no kind, so stick-only mode refuses it until
        // it is paired again through setup or recovery.
        let p: Paired = serde_json::from_str(
            r#"{"id":"a","name":"b","key_hash":"","device_fp":"","paired_at":1,"last_used":1}"#,
        )
        .unwrap();
        assert!(p.kind.is_empty());
    }

    #[test]
    fn stick_only_needs_a_recovery_code() {
        // Upgraded or MSI-installed PC with no recovery code: never locked out.
        assert_eq!(stick_only_state("", false), STATE_NEEDS_SETUP);
        assert_eq!(stick_only_state("N", false), STATE_NEEDS_SETUP);
        // After setup or "Finish setup": on by default, off only if chosen.
        assert_eq!(stick_only_state("", true), STATE_ON);
        assert_eq!(stick_only_state("Y", true), STATE_ON);
        assert_eq!(stick_only_state("N", true), STATE_OFF);
    }
}
