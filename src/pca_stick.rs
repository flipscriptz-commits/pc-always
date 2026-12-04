//! PC Always: pairing keys on the connecting side, and the USB stick's Passcode.
//!
//! Running from a USB stick (the portable build), everything is locked until
//! the stick's 6-digit Passcode is typed:
//!   - the pairing keys are sealed with a key made from the Passcode and the
//!     stick's hardware serial (Argon2id, deliberately slow and memory-heavy),
//!     so copying the files to another stick, or finding the stick, is not
//!     enough;
//!   - saved PCs are encrypted files (see `pca_set_peer_key` in hbb_common),
//!     readable only while the stick is unlocked.
//! Wrong Passcodes use the same lockout as the PC PIN.
//!
//! An installed copy (not on a stick) has no Passcode: its pairing keys are
//! sealed with a random key that Windows protects for the signed-in user
//! (DPAPI), and saved PCs stay as they were.
//!
//! Every device also sends a fingerprint (the stick's serial, or this
//! computer's id, hashed); the home PC only accepts a key with the same one.

use crate::server::pin_lockout::STICK_PASSCODE;
use hbb_common::{
    config::{self, Config, PeerConfig},
    log,
    sha2::{Digest, Sha256},
    sodiumoxide::{crypto::pwhash::argon2id13, randombytes::randombytes},
};
use serde_derive::{Deserialize, Serialize};
use std::{collections::HashMap, sync::Mutex};

/// A Passcode is 6 to 20 digits.
const PASSCODE_MIN: usize = 6;
const PASSCODE_MAX: usize = 20;

#[derive(Serialize, Deserialize, Default, Clone)]
struct VaultFile {
    v: u32,
    /// "passcode" (USB stick) or "dpapi" (installed copy).
    kind: String,
    /// Argon2id salt, hex.
    #[serde(default)]
    salt: String,
    /// Proof that a Passcode is right: hex SHA-256 of the derived key.
    #[serde(default)]
    check: String,
    /// Installed copy: the vault key, protected by Windows for this user, hex.
    #[serde(default)]
    dpapi: String,
    /// The pairing keys (peer id -> hex key), sealed with the vault key, hex.
    #[serde(default)]
    keys: String,
    /// Favorites data (use counts, last used, removed), JSON sealed with the
    /// vault key, hex: on a stick it is locked by the Passcode too.
    #[serde(default)]
    meta: String,
}

struct Open {
    key: [u8; 32],
    keys: HashMap<String, String>,
}

lazy_static::lazy_static! {
    static ref OPEN: Mutex<Option<Open>> = Mutex::new(None);
}

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{:02x}", x)).collect()
}

fn unhex(s: &str) -> Option<Vec<u8>> {
    if s.len() % 2 != 0 {
        return None;
    }
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(s.get(i..i + 2)?, 16).ok())
        .collect()
}

fn sha(parts: &[&[u8]]) -> [u8; 32] {
    let mut h = Sha256::new();
    for p in parts {
        h.update(p);
    }
    h.finalize().into()
}

pub fn is_valid_passcode(p: &str) -> bool {
    (PASSCODE_MIN..=PASSCODE_MAX).contains(&p.len()) && p.bytes().all(|b| b.is_ascii_digit())
}

/// Running from a USB stick (the portable build)?
pub fn is_stick() -> bool {
    config::portable_config_dir().is_some()
}

fn vault_path() -> std::path::PathBuf {
    Config::path(format!("{}_vault.json", config::APP_NAME.read().unwrap()))
}

fn load_vault() -> Option<VaultFile> {
    let text = std::fs::read_to_string(vault_path()).ok()?;
    serde_json::from_str(&text).ok()
}

fn save_vault(v: &VaultFile) -> bool {
    let path = vault_path();
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).ok();
    }
    match serde_json::to_string_pretty(v) {
        Ok(text) => std::fs::write(&path, text).is_ok(),
        Err(_) => false,
    }
}

// ---------------------------------------------------------------------------
// This device: fingerprint and name.

struct Device {
    fp: Vec<u8>,
    name: String,
    /// What the stick key is tied to (the hardware serial, or a fallback).
    tie: Vec<u8>,
}

fn device() -> &'static Device {
    static D: std::sync::OnceLock<Device> = std::sync::OnceLock::new();
    D.get_or_init(|| {
        if is_stick() {
            let info = stick_hw::info();
            let tie = info.serial.into_bytes();
            let name = if info.model.is_empty() {
                "USB stick".to_owned()
            } else {
                format!("{} USB stick", info.model)
            };
            Device {
                fp: sha(&[b"pca-stick-fp", &tie]).to_vec(),
                name,
                tie,
            }
        } else {
            let id = hbb_common::machine_uid::get().unwrap_or_default();
            Device {
                fp: sha(&[b"pca-pc-fp", id.as_bytes()]).to_vec(),
                name: crate::common::hostname(),
                tie: id.into_bytes(),
            }
        }
    })
}

pub fn device_fp() -> Vec<u8> {
    device().fp.clone()
}

pub fn device_name() -> String {
    device().name.clone()
}

// ---------------------------------------------------------------------------
// Opening the vault.

fn derive(passcode: &str, salt: &[u8]) -> Option<[u8; 32]> {
    let salt = argon2id13::Salt::from_slice(salt)?;
    let mut key = [0u8; 32];
    let mut pass = passcode.as_bytes().to_vec();
    pass.extend_from_slice(&device().tie);
    argon2id13::derive_key(
        &mut key,
        &pass,
        &salt,
        argon2id13::OPSLIMIT_MODERATE,
        argon2id13::MEMLIMIT_MODERATE,
    )
    .ok()?;
    Some(key)
}

fn check_of(key: &[u8; 32]) -> String {
    hex(&sha(&[b"pca-vault-check", key]))
}

/// The key for saved-PC files: separate from the vault key.
fn peers_key(key: &[u8; 32]) -> [u8; 32] {
    sha(&[b"pca-peers", key])
}

fn read_keys(v: &VaultFile, key: &[u8; 32]) -> HashMap<String, String> {
    if v.keys.is_empty() {
        return HashMap::new();
    }
    unhex(&v.keys)
        .and_then(|sealed| config::pca_open(key, &sealed))
        .and_then(|plain| serde_json::from_slice(&plain).ok())
        .unwrap_or_default()
}

fn write_keys(open: &Open) {
    let Some(mut v) = load_vault() else {
        log::error!("Pairing keys: vault file is missing");
        return;
    };
    let plain = serde_json::to_vec(&open.keys).unwrap_or_default();
    v.keys = hex(&config::pca_seal(&open.key, &plain));
    if !save_vault(&v) {
        log::error!("Pairing keys: could not save");
    }
}

fn set_open(key: [u8; 32], keys: HashMap<String, String>) {
    if is_stick() {
        config::pca_set_peer_key(Some(peers_key(&key)));
        PeerConfig::pca_encrypt_plain_peers();
    }
    *OPEN.lock().unwrap() = Some(Open { key, keys });
}

/// Installed copy: opens (or first creates) the vault with no Passcode.
fn open_installed() -> bool {
    if is_stick() {
        return false;
    }
    if OPEN.lock().unwrap().is_some() {
        return true;
    }
    if let Some(v) = load_vault() {
        if v.kind == "dpapi" {
            let key = unhex(&v.dpapi)
                .and_then(|b| dpapi::unprotect(&b))
                .and_then(|k| <[u8; 32]>::try_from(k.as_slice()).ok());
            if let Some(key) = key {
                let keys = read_keys(&v, &key);
                set_open(key, keys);
                return true;
            }
            log::warn!("Pairing keys: could not open; starting again");
        }
    }
    let key: [u8; 32] = match randombytes(32).try_into() {
        Ok(k) => k,
        Err(_) => return false,
    };
    let Some(protected) = dpapi::protect(&key) else {
        log::error!("Pairing keys: Windows could not protect the key");
        return false;
    };
    let v = VaultFile {
        v: 1,
        kind: "dpapi".to_owned(),
        dpapi: hex(&protected),
        ..Default::default()
    };
    if !save_vault(&v) {
        return false;
    }
    set_open(key, HashMap::new());
    true
}

fn is_open() -> bool {
    OPEN.lock().unwrap().is_some() || open_installed()
}

// ---------------------------------------------------------------------------
// The Passcode screen.

/// "none" (not a stick), "setup" (no Passcode yet), "locked" or "unlocked",
/// as JSON with the seconds left on a lockout.
pub fn state_json() -> String {
    let state = if !is_stick() {
        "none"
    } else if OPEN.lock().unwrap().is_some() {
        "unlocked"
    } else if load_vault().map_or(true, |v| v.kind != "passcode") {
        "setup"
    } else {
        "locked"
    };
    let lock = if state == "locked" {
        STICK_PASSCODE.locked_secs_left().unwrap_or(0)
    } else {
        0
    };
    serde_json::json!({ "state": state, "lock": lock }).to_string()
}

/// Sets the stick's Passcode the first time. "ok" or "error:<text>".
pub fn setup(passcode: &str) -> String {
    if !is_stick() {
        return "error:Not running from a USB stick".to_owned();
    }
    if !is_valid_passcode(passcode) {
        return "error:The Passcode must be exactly 6 digits.".to_owned();
    }
    if load_vault().map_or(false, |v| v.kind == "passcode") {
        return "error:This stick already has a Passcode.".to_owned();
    }
    let salt = randombytes(argon2id13::SALTBYTES);
    let Some(key) = derive(passcode, &salt) else {
        return "error:Could not set the Passcode.".to_owned();
    };
    let v = VaultFile {
        v: 1,
        kind: "passcode".to_owned(),
        salt: hex(&salt),
        check: check_of(&key),
        ..Default::default()
    };
    if !save_vault(&v) {
        return "error:Could not save to the stick. Is it write-protected?".to_owned();
    }
    STICK_PASSCODE.record_success();
    set_open(key, HashMap::new());
    log::info!("Stick Passcode set");
    "ok".to_owned()
}

/// Unlocks the stick: "ok", "wrong:<tries left>" or "locked:<seconds>".
pub fn unlock(passcode: &str) -> String {
    if let Some(secs) = STICK_PASSCODE.locked_secs_left() {
        return format!("locked:{}", secs);
    }
    let Some(v) = load_vault().filter(|v| v.kind == "passcode") else {
        return "error:This stick has no Passcode yet.".to_owned();
    };
    let key = if is_valid_passcode(passcode) {
        unhex(&v.salt).and_then(|salt| derive(passcode, &salt))
    } else {
        None
    };
    match key {
        Some(key) if check_of(&key) == v.check => {
            STICK_PASSCODE.record_success();
            let keys = read_keys(&v, &key);
            set_open(key, keys);
            "ok".to_owned()
        }
        _ => STICK_PASSCODE.record_failure().short(),
    }
}

/// Forgot the Passcode: wipes this stick's saved PCs and pairing keys.
pub fn reset() -> String {
    if !is_stick() {
        return "error:Not running from a USB stick".to_owned();
    }
    *OPEN.lock().unwrap() = None;
    config::pca_set_peer_key(None);
    PeerConfig::pca_remove_encrypted_peers();
    std::fs::remove_file(vault_path()).ok();
    STICK_PASSCODE.record_success();
    log::warn!("Stick reset: saved PCs and pairing keys wiped");
    "ok".to_owned()
}

// ---------------------------------------------------------------------------
// Pairing keys.

/// The saved pairing key for this home PC, if any.
pub fn key_for(peer_id: &str) -> Option<Vec<u8>> {
    if !is_open() {
        return None;
    }
    let open = OPEN.lock().unwrap();
    unhex(open.as_ref()?.keys.get(peer_id)?)
}

pub fn save_key(peer_id: &str, key: &[u8]) {
    if !is_open() {
        log::warn!("Pairing key received while locked; not saved");
        return;
    }
    let mut open = OPEN.lock().unwrap();
    if let Some(o) = open.as_mut() {
        o.keys.insert(peer_id.to_owned(), hex(key));
        write_keys(o);
        log::info!("Paired with {}", peer_id);
    }
}

/// Drops the key only (the home PC no longer accepts it).
pub fn drop_key(peer_id: &str) {
    if !is_open() {
        return;
    }
    let mut open = OPEN.lock().unwrap();
    if let Some(o) = open.as_mut() {
        if o.keys.remove(peer_id).is_some() {
            write_keys(o);
            log::info!("Dropped the pairing key for {}", peer_id);
        }
    }
}

/// "Forget this PC": the key and the saved PC.
pub fn forget(peer_id: &str) {
    drop_key(peer_id);
    PeerConfig::remove(peer_id);
}

/// The ids of the PCs this copy is paired with (has a key for); empty while
/// locked.
pub fn paired_ids() -> Vec<String> {
    if !is_open() {
        return vec![];
    }
    let open = OPEN.lock().unwrap();
    let mut ids: Vec<String> = open
        .as_ref()
        .map(|o| o.keys.keys().cloned().collect())
        .unwrap_or_default();
    ids.sort();
    ids
}

/// Favorites data (JSON), kept sealed in the vault. "{}" while locked or
/// when there is none yet.
pub fn fav_meta() -> String {
    if !is_open() {
        return "{}".to_owned();
    }
    let Some(key) = OPEN.lock().unwrap().as_ref().map(|o| o.key) else {
        return "{}".to_owned();
    };
    load_vault()
        .filter(|v| !v.meta.is_empty())
        .and_then(|v| unhex(&v.meta))
        .and_then(|sealed| config::pca_open(&key, &sealed))
        .and_then(|plain| String::from_utf8(plain).ok())
        .filter(|t| serde_json::from_str::<serde_json::Value>(t).is_ok())
        .unwrap_or_else(|| "{}".to_owned())
}

/// Saves favorites data (JSON) sealed in the vault. Refused while locked.
pub fn set_fav_meta(json: &str) -> bool {
    if serde_json::from_str::<serde_json::Value>(json).is_err() || !is_open() {
        return false;
    }
    let Some(key) = OPEN.lock().unwrap().as_ref().map(|o| o.key) else {
        return false;
    };
    let Some(mut v) = load_vault() else {
        return false;
    };
    v.meta = hex(&config::pca_seal(&key, json.as_bytes()));
    save_vault(&v)
}

/// For tests: (serial, model) of a drive.
#[cfg(all(windows, test))]
pub fn probe(drive: char) -> Option<(String, String)> {
    stick_hw::query(drive)
}

pub fn is_paired(peer_id: &str) -> bool {
    key_for(peer_id).is_some()
}

/// Whether this stick (unlocked) is paired with any home PC yet. A stick
/// with none is offered "Set up this PC as your home PC"; a paired stick only
/// connects and never installs.
pub fn has_home_pc() -> bool {
    if !is_open() {
        return false;
    }
    OPEN.lock()
        .unwrap()
        .as_ref()
        .map(|o| !o.keys.is_empty())
        .unwrap_or(false)
}

// ---------------------------------------------------------------------------
// "Set up this PC as your home PC", from a stick that has no home PC yet.
//
// 1. Makes this stick's pairing key, then installs PC Always here (Windows
//    asks for permission); the installer records only the key's hash.
// 2. Runs the installed copy with "--pca-setup-pair": the home PC sets the PC
//    PIN and pairs this stick only if the key matches that hash, and only
//    while it has no paired device and no recovery code (see pc_always.rs).
// 3. Saves the key on the stick and keeps the recovery code in memory until
//    the setup screen has shown it once.

lazy_static::lazy_static! {
    /// {"state": "idle"|"installing"|"pairing"|"done"|"failed", ...}
    static ref HOME_SETUP: Mutex<serde_json::Value> =
        Mutex::new(serde_json::json!({ "state": "idle" }));
}

fn set_home_setup(v: serde_json::Value) {
    log::info!("PC Always home setup: {}", v["state"]);
    *HOME_SETUP.lock().unwrap() = v;
}

/// The setup's state for the UI. A finished setup's recovery code is handed
/// out once; after that only "done" is left.
pub fn home_setup_state() -> String {
    let mut s = HOME_SETUP.lock().unwrap();
    let out = s.to_string();
    if s["state"] == "done" && s.get("code").is_some() {
        if let Some(o) = s.as_object_mut() {
            o.remove("code");
        }
    }
    out
}

/// Starts setting up this PC as the stick's home PC with PC PIN [pin].
/// Returns "ok" or an error word.
pub fn start_home_setup(pin: &str) -> String {
    if !is_stick() {
        return "not-stick".into();
    }
    if !is_open() {
        return "locked".into();
    }
    if has_home_pc() {
        return "has-home-pc".into();
    }
    if !crate::pc_always::is_valid_pin(pin) {
        return "bad-pin".into();
    }
    {
        let s = HOME_SETUP.lock().unwrap();
        if s["state"] == "installing" || s["state"] == "pairing" {
            return "busy".into();
        }
    }
    set_home_setup(serde_json::json!({ "state": "installing" }));
    let pin = pin.to_owned();
    std::thread::spawn(move || {
        let v = run_home_setup(&pin);
        set_home_setup(v);
    });
    "ok".into()
}

#[cfg(windows)]
fn run_home_setup(pin: &str) -> serde_json::Value {
    let failed = |e: &str| serde_json::json!({ "state": "failed", "error": e });
    // This stick's own pairing key, made here and never written anywhere but
    // the stick's vault. The home PC only gets its hash, from the elevated
    // installer, so only this key can finish the setup.
    let key = randombytes(crate::server::pairing::KEY_LEN);
    let hash = crate::server::pairing::key_hash(&key);
    let me = match std::env::current_exe() {
        Ok(p) => p.to_string_lossy().to_string(),
        Err(_) => return failed("no-exe"),
    };
    let args = format!(
        "--pca-install-setup {} {} {}",
        hash,
        hex(&device_fp()),
        hex(device_name().as_bytes())
    );
    match crate::platform::windows::run_uac(&me, &args) {
        Ok(true) => {}
        _ => return failed("cancelled"),
    }
    // The install runs in its own (elevated) process; wait for it to record
    // this stick's key hash.
    let mut waited = 0;
    loop {
        if crate::platform::is_installed() {
            let exe = crate::platform::windows::get_install_info().3;
            let recorded = crate::pc_always::setup_file_next_to(std::path::Path::new(&exe))
                .and_then(|p| std::fs::read_to_string(p).ok())
                .map(|t| t.contains(&hash))
                .unwrap_or(false);
            if recorded {
                break;
            }
        }
        if waited >= 300 {
            return failed("install-timeout");
        }
        std::thread::sleep(std::time::Duration::from_secs(1));
        waited += 1;
    }
    set_home_setup(serde_json::json!({ "state": "pairing" }));
    let request = serde_json::json!({ "pin": pin, "key": hex(&key) }).to_string();
    let reply = run_setup_pair(&request);
    let v: serde_json::Value = serde_json::from_str(&reply).unwrap_or_default();
    if let Some(e) = v["error"].as_str() {
        return failed(e);
    }
    let (Some(id), Some(code)) = (v["id"].as_str(), v["code"].as_str()) else {
        return failed("no-reply");
    };
    save_key(id, &key);
    if !is_paired(id) {
        return failed("not-saved");
    }
    serde_json::json!({ "state": "done", "id": id, "code": code })
}

/// Runs the installed copy with "--pca-setup-pair", giving it [request] on
/// stdin, and returns the service's JSON reply (or "").
#[cfg(windows)]
fn run_setup_pair(request: &str) -> String {
    use std::io::Write;
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    let exe = crate::platform::windows::get_install_info().3;
    for _ in 0..5 {
        let child = std::process::Command::new(&exe)
            .arg("--pca-setup-pair")
            .stdin(std::process::Stdio::piped())
            .stdout(std::process::Stdio::piped())
            .stderr(std::process::Stdio::null())
            .creation_flags(CREATE_NO_WINDOW)
            .spawn();
        if let Ok(mut child) = child {
            if let Some(mut stdin) = child.stdin.take() {
                let _ = writeln!(stdin, "{}", request);
            }
            if let Ok(out) = child.wait_with_output() {
                let reply = String::from_utf8_lossy(&out.stdout)
                    .lines()
                    .rev()
                    .find(|l| l.trim_start().starts_with('{'))
                    .unwrap_or_default()
                    .to_owned();
                if !reply.is_empty() {
                    return reply;
                }
            }
        }
        std::thread::sleep(std::time::Duration::from_secs(2));
    }
    String::new()
}

// "Finish setup" (see pc_always.rs): the home PC's app starts PC Always on
// this stick with a one-time token in PCA_FINISH_TOKEN.

const FINISH_ENV: &str = "PCA_FINISH_TOKEN";

/// The token from the home PC, read once; it is removed from the
/// environment so nothing started from here inherits it.
fn finish_token() -> &'static Mutex<Option<String>> {
    static T: std::sync::OnceLock<Mutex<Option<String>>> = std::sync::OnceLock::new();
    T.get_or_init(|| {
        let t = std::env::var(FINISH_ENV).ok().filter(|t| t.len() == 64);
        std::env::remove_var(FINISH_ENV);
        Mutex::new(t)
    })
}

/// Whether the home PC asked this stick to finish its setup.
pub fn finish_pending() -> bool {
    is_stick() && finish_token().lock().unwrap().is_some()
}

/// Finishes the home PC's setup with the token (once). "ok" or an error word.
pub fn start_finish_setup() -> String {
    if !is_stick() {
        return "not-stick".into();
    }
    if !is_open() {
        return "locked".into();
    }
    let Some(token) = finish_token().lock().unwrap().take() else {
        return "no-token".into();
    };
    set_home_setup(serde_json::json!({ "state": "pairing" }));
    std::thread::spawn(move || {
        let v = run_finish_setup(&token);
        set_home_setup(v);
    });
    "ok".into()
}

#[cfg(windows)]
fn run_finish_setup(token: &str) -> serde_json::Value {
    let failed = |e: &str| serde_json::json!({ "state": "failed", "error": e });
    let key = randombytes(crate::server::pairing::KEY_LEN);
    let request = serde_json::json!({
        "token": token,
        "key": hex(&key),
        "fp": hex(&device_fp()),
        "name": device_name(),
    })
    .to_string();
    let reply = run_setup_pair(&request);
    let v: serde_json::Value = serde_json::from_str(&reply).unwrap_or_default();
    if let Some(e) = v["error"].as_str() {
        return failed(e);
    }
    let (Some(id), Some(code)) = (v["id"].as_str(), v["code"].as_str()) else {
        return failed("no-reply");
    };
    save_key(id, &key);
    if !is_paired(id) {
        return failed("not-saved");
    }
    serde_json::json!({ "state": "done", "id": id, "code": code })
}

#[cfg(not(windows))]
fn run_finish_setup(_token: &str) -> serde_json::Value {
    serde_json::json!({ "state": "failed", "error": "windows-only" })
}

#[cfg(not(windows))]
fn run_home_setup(_pin: &str) -> serde_json::Value {
    serde_json::json!({ "state": "failed", "error": "windows-only" })
}

lazy_static::lazy_static! {
    /// Recovery codes typed for a home PC, kept in memory only until that
    /// recovery succeeds or fails: home PC code -> recovery code.
    static ref PENDING_RECOVERY: Mutex<HashMap<String, String>> = Default::default();
}

/// Starts a recovery for home PC [peer_id]: its next login sends [code]
/// (with the PC PIN typed in the PIN prompt).
pub fn set_pending_recovery(peer_id: &str, code: &str) {
    PENDING_RECOVERY
        .lock()
        .unwrap()
        .insert(peer_id.to_owned(), code.to_owned());
}

pub fn pending_recovery(peer_id: &str) -> Option<String> {
    PENDING_RECOVERY.lock().unwrap().get(peer_id).cloned()
}

pub fn clear_pending_recovery(peer_id: &str) {
    PENDING_RECOVERY.lock().unwrap().remove(peer_id);
}

// ---------------------------------------------------------------------------
// Windows: the stick's hardware serial, and DPAPI.

mod stick_hw {
    pub struct Info {
        pub serial: String,
        pub model: String,
    }

    #[cfg(windows)]
    pub fn info() -> Info {
        let drive = std::env::current_exe()
            .ok()
            .and_then(|p| {
                p.components().next().and_then(|c| match c {
                    std::path::Component::Prefix(pre) => match pre.kind() {
                        std::path::Prefix::Disk(d) | std::path::Prefix::VerbatimDisk(d) => {
                            Some(d as char)
                        }
                        _ => None,
                    },
                    _ => None,
                })
            })
            .unwrap_or('C');
        match query(drive) {
            Some((serial, model)) if !serial.trim().is_empty() => Info {
                serial: serial.trim().to_owned(),
                model,
            },
            other => {
                // Some cheap sticks report no serial: use the volume's serial
                // number instead (weaker: an exact image copy keeps it).
                hbb_common::log::warn!(
                    "USB stick reports no hardware serial; using the volume serial"
                );
                Info {
                    serial: format!("vol-{:08x}", volume_serial(drive).unwrap_or(0)),
                    model: other.map(|o| o.1).unwrap_or_default(),
                }
            }
        }
    }

    #[cfg(not(windows))]
    pub fn info() -> Info {
        Info {
            serial: String::new(),
            model: String::new(),
        }
    }

    #[cfg(windows)]
    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }

    #[cfg(windows)]
    fn volume_serial(drive: char) -> Option<u32> {
        use windows::{core::PCWSTR, Win32::Storage::FileSystem::GetVolumeInformationW};
        let root = wide(&format!("{}:\\", drive));
        let mut serial = 0u32;
        unsafe {
            GetVolumeInformationW(
                PCWSTR(root.as_ptr()),
                None,
                Some(&mut serial),
                None,
                None,
                None,
            )
            .ok()?;
        }
        Some(serial)
    }

    /// (serial, "vendor product") from IOCTL_STORAGE_QUERY_PROPERTY.
    #[cfg(windows)]
    pub(super) fn query(drive: char) -> Option<(String, String)> {
        use windows::{
            core::PCWSTR,
            Win32::{
                Foundation::CloseHandle,
                Storage::FileSystem::{
                    CreateFileW, FILE_FLAGS_AND_ATTRIBUTES, FILE_SHARE_READ, FILE_SHARE_WRITE,
                    OPEN_EXISTING,
                },
                System::IO::DeviceIoControl,
            },
        };
        const IOCTL_STORAGE_QUERY_PROPERTY: u32 = 0x002D_1400;
        #[repr(C)]
        struct Query {
            property_id: u32, // StorageDeviceProperty = 0
            query_type: u32,  // PropertyStandardQuery = 0
            extra: [u8; 4],
        }
        // STORAGE_DEVICE_DESCRIPTOR, up to the fields used.
        #[repr(C)]
        struct Descriptor {
            version: u32,
            size: u32,
            device_type: u8,
            device_type_modifier: u8,
            removable_media: u8,
            command_queueing: u8,
            vendor_id_offset: u32,
            product_id_offset: u32,
            product_revision_offset: u32,
            serial_number_offset: u32,
        }
        let path = wide(&format!("\\\\.\\{}:", drive));
        unsafe {
            let h = CreateFileW(
                PCWSTR(path.as_ptr()),
                0, // no read access needed for this query
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                None,
                OPEN_EXISTING,
                FILE_FLAGS_AND_ATTRIBUTES(0),
                None,
            )
            .ok()?;
            let q = Query {
                property_id: 0,
                query_type: 0,
                extra: [0; 4],
            };
            let mut buf = vec![0u8; 4096];
            let mut got = 0u32;
            let r = DeviceIoControl(
                h,
                IOCTL_STORAGE_QUERY_PROPERTY,
                Some(&q as *const Query as *const _),
                std::mem::size_of::<Query>() as u32,
                Some(buf.as_mut_ptr() as *mut _),
                buf.len() as u32,
                Some(&mut got),
                None,
            );
            let _ = CloseHandle(h);
            r.ok()?;
            if (got as usize) < std::mem::size_of::<Descriptor>() {
                return None;
            }
            let d = &*(buf.as_ptr() as *const Descriptor);
            let text = |off: u32| -> String {
                let off = off as usize;
                if off == 0 || off >= got as usize {
                    return String::new();
                }
                let end = buf[off..got as usize]
                    .iter()
                    .position(|&b| b == 0)
                    .map_or(got as usize, |p| off + p);
                String::from_utf8_lossy(&buf[off..end]).trim().to_owned()
            };
            let model = format!("{} {}", text(d.vendor_id_offset), text(d.product_id_offset))
                .trim()
                .to_owned();
            Some((text(d.serial_number_offset), model))
        }
    }
}

mod dpapi {
    #[cfg(windows)]
    pub fn protect(data: &[u8]) -> Option<Vec<u8>> {
        crypt(data, true)
    }

    #[cfg(windows)]
    pub fn unprotect(data: &[u8]) -> Option<Vec<u8>> {
        crypt(data, false)
    }

    #[cfg(windows)]
    fn crypt(data: &[u8], protect: bool) -> Option<Vec<u8>> {
        use winapi::um::{
            dpapi::{CryptProtectData, CryptUnprotectData, CRYPTPROTECT_UI_FORBIDDEN},
            winbase::LocalFree,
            wincrypt::DATA_BLOB,
        };
        let mut input = DATA_BLOB {
            cbData: data.len() as u32,
            pbData: data.as_ptr() as *mut u8,
        };
        let mut output = DATA_BLOB {
            cbData: 0,
            pbData: std::ptr::null_mut(),
        };
        let ok = unsafe {
            if protect {
                CryptProtectData(
                    &mut input,
                    std::ptr::null(),
                    std::ptr::null_mut(),
                    std::ptr::null_mut(),
                    std::ptr::null_mut(),
                    CRYPTPROTECT_UI_FORBIDDEN,
                    &mut output,
                )
            } else {
                CryptUnprotectData(
                    &mut input,
                    std::ptr::null_mut(),
                    std::ptr::null_mut(),
                    std::ptr::null_mut(),
                    std::ptr::null_mut(),
                    CRYPTPROTECT_UI_FORBIDDEN,
                    &mut output,
                )
            }
        };
        if ok == 0 || output.pbData.is_null() {
            return None;
        }
        let out =
            unsafe { std::slice::from_raw_parts(output.pbData, output.cbData as usize) }.to_vec();
        unsafe { LocalFree(output.pbData as *mut _) };
        Some(out)
    }

    #[cfg(not(windows))]
    pub fn protect(_data: &[u8]) -> Option<Vec<u8>> {
        None
    }

    #[cfg(not(windows))]
    pub fn unprotect(_data: &[u8]) -> Option<Vec<u8>> {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hex_round_trip() {
        let b = vec![0u8, 1, 0xab, 0xff];
        assert_eq!(unhex(&hex(&b)), Some(b));
        assert_eq!(unhex("abc"), None);
        assert_eq!(unhex("zz"), None);
    }

    #[test]
    fn passcodes_are_six_digits() {
        assert!(is_valid_passcode("123456"));
        assert!(!is_valid_passcode("12345"));
        assert!(!is_valid_passcode("12345a"));
        assert!(is_valid_passcode("1234567"));
        assert!(is_valid_passcode("12345678901234567890"));
        assert!(!is_valid_passcode("123456789012345678901"));
    }

    #[test]
    fn derived_key_depends_on_passcode_and_salt() {
        let salt = vec![7u8; argon2id13::SALTBYTES];
        let a = derive("123456", &salt).unwrap();
        assert_eq!(a, derive("123456", &salt).unwrap());
        assert_ne!(a, derive("123457", &salt).unwrap());
        assert_ne!(
            a,
            derive("123456", &vec![8u8; argon2id13::SALTBYTES]).unwrap()
        );
    }
}
