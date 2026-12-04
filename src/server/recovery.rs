// PC Always: the home PC's recovery code.
//
// Made when the home PC is set up, shown once, and never stored in the clear:
// the home PC keeps only an Argon2id hash. With it and the PC PIN, a stick
// running the free download can get back in after every paired stick is lost.
// A recovery removes every paired device (closing their sessions), pairs the
// new stick, and replaces the code: each code works once.
//
// The code as shown is "<PC code>-XXXX-XXXX-XXXX-XXXX-XXXX": the home PC's
// code (so one written-down line is enough), then 20 random characters
// (100 bits) from an alphabet without look-alikes (no I, O, 0 or 1).

use hbb_common::{
    config::Config,
    log,
    sodiumoxide::{crypto::pwhash::argon2id13, randombytes::randombytes},
};
use serde_derive::{Deserialize, Serialize};
use std::sync::Mutex;

const ALPHABET: &[u8; 32] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const SECRET_LEN: usize = 20;
const GROUP: usize = 4;
/// Login error for a wrong recovery code (or PC PIN): same lockout as the PIN.
pub const ERR_RECOVERY_WRONG_PREFIX: &str = "PCA_RECOVERY_WRONG:";
/// Login error when the home PC has no recovery code yet.
pub const ERR_NO_RECOVERY: &str = "PCA_NO_RECOVERY";

#[derive(Serialize, Deserialize, Default, Clone)]
struct Stored {
    v: u32,
    salt: String,
    hash: String,
    created: u64,
}

lazy_static::lazy_static! {
    /// One recovery at a time: the check, the revoke and the new code.
    pub static ref RECOVERY_LOCK: Mutex<()> = Mutex::new(());
}

fn file() -> std::path::PathBuf {
    Config::path(format!(
        "{}_recovery.json",
        hbb_common::config::APP_NAME.read().unwrap()
    ))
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
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).ok())
        .collect()
}

fn load() -> Option<Stored> {
    let text = std::fs::read_to_string(file()).ok()?;
    serde_json::from_str(&text).ok()
}

fn derive(secret: &str, salt: &[u8]) -> Option<[u8; 32]> {
    let salt = argon2id13::Salt::from_slice(salt)?;
    let mut key = [0u8; 32];
    argon2id13::derive_key(
        &mut key,
        secret.as_bytes(),
        &salt,
        argon2id13::OPSLIMIT_INTERACTIVE,
        argon2id13::MEMLIMIT_INTERACTIVE,
    )
    .ok()?;
    Some(key)
}

/// Equal, without stopping at the first difference.
fn same(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).fold(0u8, |x, (p, q)| x | (p ^ q)) == 0
}

fn random_secret() -> String {
    // 256 is a multiple of 32, so taking the low 5 bits is unbiased.
    randombytes(SECRET_LEN)
        .iter()
        .map(|b| ALPHABET[(*b & 31) as usize] as char)
        .collect()
}

fn grouped(secret: &str) -> String {
    secret
        .as_bytes()
        .chunks(GROUP)
        .map(|c| std::str::from_utf8(c).unwrap_or_default())
        .collect::<Vec<_>>()
        .join("-")
}

/// Splits a typed recovery code into (the PC code if it is there, the secret
/// part, normalised). Spaces, dashes and letter case do not matter.
pub fn parse(typed: &str) -> (Option<String>, String) {
    let parts: Vec<&str> = typed
        .split(|c: char| c == '-' || c.is_whitespace())
        .filter(|p| !p.is_empty())
        .collect();
    let mut pc = None;
    let mut rest = parts.as_slice();
    if let Some(first) = parts.first() {
        if first.len() >= 6 && first.chars().all(|c| c.is_ascii_digit()) {
            pc = Some(first.to_string());
            rest = &parts[1..];
        }
    }
    let secret: String = rest
        .concat()
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .map(|c| c.to_ascii_uppercase())
        .collect();
    (pc, secret)
}

/// Whether this home PC has a recovery code.
pub fn has_code() -> bool {
    load().map(|s| !s.hash.is_empty()).unwrap_or(false)
}

/// Makes a new recovery code for the home PC with code [pc_id], replacing any
/// old one. Returns it as shown to the user; only its hash is kept.
pub fn generate(pc_id: &str) -> Option<String> {
    let secret = random_secret();
    let salt = randombytes(argon2id13::SALTBYTES);
    let key = derive(&secret, &salt)?;
    let stored = Stored {
        v: 1,
        salt: hex(&salt),
        hash: hex(&key),
        created: std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0),
    };
    let path = file();
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).ok();
    }
    let text = serde_json::to_string_pretty(&stored).ok()?;
    if let Err(e) = std::fs::write(&path, text) {
        log::error!("Could not save the recovery code: {}", e);
        return None;
    }
    log::info!("PC Always: a new recovery code was made (the old one, if any, stops working)");
    Some(format!("{}-{}", pc_id, grouped(&secret)))
}

/// Whether [typed] is this home PC's recovery code. The PC code part, if
/// typed, is not checked here (it only finds the PC).
pub fn verify(typed: &str) -> bool {
    let (_, secret) = parse(typed);
    if secret.len() != SECRET_LEN {
        return false;
    }
    let Some(stored) = load() else { return false };
    let (Some(salt), Some(hash)) = (unhex(&stored.salt), unhex(&stored.hash)) else {
        return false;
    };
    match derive(&secret, &salt) {
        Some(key) => same(&key, &hash),
        None => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_takes_pc_code_and_normalises() {
        let (pc, s) = parse("123456789-abcd-EFGH jkmn-PQRS-tuvw");
        assert_eq!(pc.as_deref(), Some("123456789"));
        assert_eq!(s, "ABCDEFGHJKMNPQRSTUVW");
        let (pc, s) = parse("ABCD-EFGH-JKMN-PQRS-TUVW");
        assert_eq!(pc, None);
        assert_eq!(s, "ABCDEFGHJKMNPQRSTUVW");
    }

    #[test]
    fn secrets_use_the_alphabet() {
        let s = random_secret();
        assert_eq!(s.len(), SECRET_LEN);
        assert!(s.bytes().all(|b| ALPHABET.contains(&b)));
        assert_eq!(grouped("ABCDEFGHJK"), "ABCD-EFGH-JK");
    }

    #[test]
    fn derive_matches_only_the_same_secret() {
        hbb_common::sodiumoxide::init().ok();
        let salt = randombytes(argon2id13::SALTBYTES);
        let a = derive("ABCDEFGHJKMNPQRSTUVW", &salt).unwrap();
        let b = derive("ABCDEFGHJKMNPQRSTUVW", &salt).unwrap();
        let c = derive("ABCDEFGHJKMNPQRSTUVX", &salt).unwrap();
        assert!(same(&a, &b));
        assert!(!same(&a, &c));
    }
}
