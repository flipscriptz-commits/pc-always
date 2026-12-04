//! PC Always setup helpers: the home PC's 6-digit PIN.

use base::config::keys;
use hbb_common::{bail, ResultType};

/// How long setup waits for the freshly started service to accept the PIN.
const SERVICE_WAIT_SECS: u64 = 60;

/// A PC Always PIN is exactly 6 digits.
pub fn is_valid_pin(pin: &str) -> bool {
    pin.len() == 6 && pin.bytes().all(|b| b.is_ascii_digit())
}

/// Makes the PIN the home PC's permanent password and the only way in: no
/// one-time password, no click-to-approve. Called by setup right after the
/// service starts, so it retries until the service answers.
pub fn set_pin_from_setup(pin: &str) -> ResultType<()> {
    if !is_valid_pin(pin) {
        bail!("The PC PIN must be exactly 6 digits");
    }
    let mut last_err = None;
    for _ in 0..SERVICE_WAIT_SECS {
        match crate::ipc::set_permanent_password(pin.to_owned()) {
            Ok(()) => {
                crate::ipc::set_option(keys::OPTION_VERIFICATION_METHOD, "use-permanent-password");
                crate::ipc::set_option(keys::OPTION_APPROVE_MODE, "password");
                return Ok(());
            }
            Err(err) => {
                last_err = Some(err);
                std::thread::sleep(std::time::Duration::from_secs(1));
            }
        }
    }
    match last_err {
        Some(err) => bail!("Could not set the PC PIN: {err}"),
        None => bail!("Could not set the PC PIN"),
    }
}

/// Whether [pin] is this home PC's PC PIN (checked on the home PC itself).
pub fn pin_matches(pin: &str) -> bool {
    use hbb_common::config::{decode_permanent_password_h1_from_storage, Config};
    use hbb_common::sha2::{Digest, Sha256};
    if !is_valid_pin(pin) {
        return false;
    }
    let (storage, salt) = Config::get_local_permanent_password_storage_and_salt();
    if storage.is_empty() {
        return false;
    }
    let mut h = Sha256::new();
    h.update(pin.as_bytes());
    h.update(salt.as_bytes());
    let h1 = h.finalize();
    let same = |a: &[u8], b: &[u8]| {
        a.len() == b.len() && a.iter().zip(b).fold(0u8, |x, (p, q)| x | (p ^ q)) == 0
    };
    match decode_permanent_password_h1_from_storage(&storage) {
        Some(stored) => same(&stored[..], &h1[..]),
        None => same(storage.as_bytes(), pin.as_bytes()),
    }
}

/// On the home PC, from the local pipe: turns stick-only mode on or off.
/// [request] is {"on": bool, "pin": "123456"}; the PC PIN must be right and
/// counts towards its lockout. Replies "ok", "PCA_PIN_WRONG:<left>" or
/// "PCA_PIN_LOCKED:<secs>".
pub fn set_stick_only_from_ipc(request: &str) -> String {
    use crate::server::{pairing, pin_lockout};
    let v: serde_json::Value = serde_json::from_str(request).unwrap_or_default();
    let on = v["on"].as_bool().unwrap_or(true);
    let pin = v["pin"].as_str().unwrap_or_default();
    if let Some(secs) = pin_lockout::locked_secs_left() {
        return pin_lockout::locked_error(secs);
    }
    if !pin_matches(pin) {
        return pin_lockout::record_failure().login_error();
    }
    pin_lockout::record_success();
    if on && !crate::server::recovery::has_code() {
        // Turning it on needs a recovery code first ("Finish setup").
        return "PCA_NEEDS_SETUP".to_owned();
    }
    hbb_common::config::Config::set_option(
        pairing::OPTION_STICK_ONLY.to_owned(),
        if on { "" } else { "N" }.to_owned(),
    );
    hbb_common::log::info!("PC Always: stick-only mode turned {}", if on { "on" } else { "off" });
    "ok".to_owned()
}

/// Windows 11: colours the main window's frame (the 1px line Windows draws
/// along its top edge, and its border) [rgb] (0xRRGGBB), so it matches the
/// skin's title bar instead of showing a thin white line. Earlier Windows
/// versions ignore it.
#[cfg(windows)]
pub fn set_main_frame_color(rgb: u32) {
    use winapi::shared::{
        minwindef::{BOOL, DWORD, LPARAM, TRUE},
        windef::HWND,
    };
    use winapi::um::winuser::{EnumWindows, GetClassNameW, GetWindowThreadProcessId};
    #[link(name = "dwmapi")]
    extern "system" {
        fn DwmSetWindowAttribute(h: HWND, attr: DWORD, value: *const u32, size: DWORD) -> i32;
    }
    const DWMWA_BORDER_COLOR: DWORD = 34;
    const DWMWA_CAPTION_COLOR: DWORD = 35;
    // COLORREF is 0x00BBGGRR.
    let colorref = ((rgb & 0xFF) << 16) | (rgb & 0xFF00) | ((rgb >> 16) & 0xFF);
    unsafe extern "system" fn each(h: HWND, lp: LPARAM) -> BOOL {
        let mut pid: DWORD = 0;
        GetWindowThreadProcessId(h, &mut pid);
        if pid == std::process::id() {
            let mut buf = [0u16; 64];
            let n = GetClassNameW(h, buf.as_mut_ptr(), buf.len() as i32);
            if n > 0 && String::from_utf16_lossy(&buf[..n as usize]) == "FLUTTER_RUNNER_WIN32_WINDOW" {
                let c = lp as u32;
                DwmSetWindowAttribute(h, DWMWA_CAPTION_COLOR, &c, 4);
                DwmSetWindowAttribute(h, DWMWA_BORDER_COLOR, &c, 4);
            }
        }
        TRUE
    }
    unsafe {
        EnumWindows(Some(each), colorref as LPARAM);
    }
}

/// Started with --demo-favorites: the home screen's Favorites show fake
/// entries (for marketing screenshots). Off by default.
pub static DEMO_FAVORITES: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);

/// This build's number and commit, stamped by CI ("0" and "local" otherwise),
/// so logs from two PCs show which build each ran.
pub const BUILD: &str = match option_env!("PCA_BUILD") {
    Some(b) => b,
    None => "0",
};
pub const COMMIT: &str = match option_env!("PCA_COMMIT") {
    Some(c) => c,
    None => "local",
};

/// Whether starting the app should open the install page: started with no
/// arguments, not from a USB stick, and PC Always not installed here.
pub fn should_offer_install(no_args: bool, is_stick: bool, installed: bool) -> bool {
    no_args && !is_stick && !installed
}

// ---------------------------------------------------------------------------
// First setup from a USB stick (see pca_stick.rs, "Set up this PC as your
// home PC").
//
// 1. The stick makes its own pairing key and keeps it. It runs itself
//    elevated with "--pca-install-setup <key hash> <stick fp> <name>": that
//    installs PC Always if needed and writes the hash to pca-setup.json in the
//    install folder, which only administrators can write.
// 2. The stick runs the installed copy with "--pca-setup-pair", giving it the
//    PC PIN and the key on stdin. The home PC finishes setup only if the key
//    matches the hash: it sets the PC PIN, pairs that stick, makes the
//    recovery code and deletes pca-setup.json. Nothing else can pair, because
//    nothing else has the key.

const SETUP_FILE: &str = "pca-setup.json";
/// A pending setup older than this is ignored.
const SETUP_MAX_AGE_SECS: u64 = 3600;

fn now() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// pca-setup.json next to [exe].
pub fn setup_file_next_to(exe: &std::path::Path) -> Option<std::path::PathBuf> {
    Some(exe.parent()?.join(SETUP_FILE))
}

/// Elevated, from the stick: installs PC Always if needed and records the
/// stick's key hash for the home PC. [args]: key hash, stick fp, name (hex).
#[cfg(windows)]
pub fn install_for_stick(args: &[String]) -> ResultType<()> {
    let (Some(hash), Some(fp), Some(name)) = (args.get(0), args.get(1), args.get(2)) else {
        bail!("missing arguments");
    };
    if hash.len() != 64 || unhex(hash).is_none() || unhex(fp).is_none() {
        bail!("bad arguments");
    }
    let name = String::from_utf8_lossy(&unhex(name).unwrap_or_default()).to_string();
    if !crate::platform::is_installed() {
        let options = crate::platform::get_silent_install_options(None);
        crate::platform::windows::install_me(options, "".to_owned(), true, false)?;
    }
    let exe = crate::platform::windows::get_install_info().3;
    let Some(path) = setup_file_next_to(std::path::Path::new(&exe)) else {
        bail!("no install folder");
    };
    let text = serde_json::json!({
        "key_hash": hash,
        "fp": fp,
        "name": name,
        "created": now(),
    })
    .to_string();
    std::fs::write(&path, text)?;
    hbb_common::log::info!("PC Always: setup for a USB stick is waiting at {:?}", path);
    Ok(())
}

/// On the home PC (the service), from the local pipe: finishes first setup.
/// [request] is {"pin", "key": hex}. Reply {"id", "code"} or {"error"}.
pub async fn setup_finish(request: &str) -> String {
    use crate::server::{pairing, recovery};
    let err = |e: &str| serde_json::json!({ "error": e }).to_string();
    let v: serde_json::Value = serde_json::from_str(request).unwrap_or_default();
    if v["token"].is_string() {
        return finish_with_token(&v);
    }
    let pin = v["pin"].as_str().unwrap_or_default().to_owned();
    let key = v["key"].as_str().and_then(unhex).unwrap_or_default();
    if !is_valid_pin(&pin) {
        return err("bad-pin");
    }
    let Some(path) = std::env::current_exe()
        .ok()
        .and_then(|e| setup_file_next_to(&e))
    else {
        return err("no-setup");
    };
    let pending: serde_json::Value = match std::fs::read_to_string(&path) {
        Ok(t) => serde_json::from_str(&t).unwrap_or_default(),
        Err(_) => return err("no-setup"),
    };
    let created = pending["created"].as_u64().unwrap_or(0);
    if now().saturating_sub(created) > SETUP_MAX_AGE_SECS {
        std::fs::remove_file(&path).ok();
        return err("setup-expired");
    }
    // Already set up from a stick: that is recovery's job. A PC with no
    // recovery code (set up before Phase 3, or installed from the MSI) can be
    // finished here; devices it already paired stay listed but are unverified.
    if recovery::has_code() {
        std::fs::remove_file(&path).ok();
        return err("already-set-up");
    }
    let want = pending["key_hash"].as_str().unwrap_or_default().to_owned();
    if key.len() != pairing::KEY_LEN || !same_text(&want, &pairing::key_hash(&key)) {
        hbb_common::log::warn!("PC Always: setup refused, the key does not match");
        return err("wrong-key");
    }
    let fp = pending["fp"].as_str().and_then(unhex).unwrap_or_default();
    if fp.is_empty() {
        return err("bad-setup");
    }
    // A PC that already has a PC PIN (an MSI install, or an older setup)
    // keeps it: the PIN typed on the stick must be that PIN, and wrong tries
    // count towards its lockout. Otherwise the PIN typed is set here.
    if pin_is_set() {
        if let Some(secs) = crate::server::pin_lockout::locked_secs_left() {
            return err(&format!("locked:{secs}"));
        }
        if !pin_matches(&pin) {
            return match crate::server::pin_lockout::record_failure() {
                crate::server::pin_lockout::Outcome::Wrong(left) => err(&format!("wrong-pin:{left}")),
                crate::server::pin_lockout::Outcome::Locked(secs) => err(&format!("locked:{secs}")),
            };
        }
        crate::server::pin_lockout::record_success();
        return finish_pairing(
            pending["name"].as_str().unwrap_or_default(),
            &fp,
            &want,
            Some(&path),
        );
    }
    // The PC PIN, set here in the service (as the PIN setting does).
    let p = pin.clone();
    let affected = crate::trusted_devices::config::changes_password(&pin);
    if let Err(e) = crate::trusted_devices::config::update_auth(affected, move || {
        crate::trusted_devices::config::set_password(&p)
    })
    .await
    {
        hbb_common::log::error!("PC Always: setup could not set the PC PIN: {e}");
        return err("pin-not-set");
    }
    if !pin_matches(&pin) {
        return err("pin-not-set");
    }
    hbb_common::config::Config::set_option(
        keys::OPTION_VERIFICATION_METHOD.to_owned(),
        "use-permanent-password".to_owned(),
    );
    hbb_common::config::Config::set_option(
        keys::OPTION_APPROVE_MODE.to_owned(),
        "password".to_owned(),
    );
    finish_pairing(
        pending["name"].as_str().unwrap_or_default(),
        &fp,
        &want,
        Some(&path),
    )
}

/// Whether this home PC has a PC PIN.
fn pin_is_set() -> bool {
    !hbb_common::config::Config::get_local_permanent_password_storage_and_salt()
        .0
        .is_empty()
}

/// The last step of setup and of "Finish setup": pairs the stick whose key
/// hash is [key_hash], makes the recovery code and turns stick-only mode on.
/// Reply {"id", "code"} or {"error"}.
fn finish_pairing(
    name: &str,
    fp: &[u8],
    key_hash: &str,
    setup_file: Option<&std::path::Path>,
) -> String {
    use crate::server::{pairing, recovery};
    let err = |e: &str| serde_json::json!({ "error": e }).to_string();
    let _one_at_a_time = recovery::RECOVERY_LOCK.lock().unwrap();
    if recovery::has_code() {
        return err("already-set-up");
    }
    let id = hbb_common::config::Config::get_id();
    let Some(code) = recovery::generate(&id) else {
        return err("no-recovery-code");
    };
    pairing::add_with_hash(name, fp, pairing::KIND_STICK, key_hash);
    hbb_common::config::Config::set_option(pairing::OPTION_STICK_ONLY.to_owned(), "".to_owned());
    if let Some(path) = setup_file {
        std::fs::remove_file(path).ok();
    }
    hbb_common::log::info!("PC Always: setup paired the USB stick; stick-only mode is on");
    serde_json::json!({ "id": id, "code": code }).to_string()
}

// ---------------------------------------------------------------------------
// "Finish setup" on the home PC (no recovery code yet: set up before Phase 3,
// or installed from the MSI without a stick).
//
// 1. On the home PC, the PC PIN is typed and checked here (wrong tries count
//    towards its lockout). The service then makes a one-time token, valid for
//    10 minutes, and gives it only to the home PC's own app.
// 2. That app starts PC Always on the plugged-in stick and hands it the token.
// 3. The stick makes its own pairing key and sends it with the token through
//    the installed copy ("--pca-setup-pair"), as in setup: the home PC pairs
//    that key, makes the recovery code (shown once on the stick) and turns
//    stick-only mode on.

const FINISH_TOKEN_SECS: u64 = 600;

lazy_static::lazy_static! {
    /// (token hash, expiry) of the open "Finish setup", if any.
    static ref FINISH: std::sync::Mutex<Option<(String, u64)>> = Default::default();
}

/// From the home PC's app: {"pin"}. Reply {"token"} or an error.
pub fn finish_open(request: &str) -> String {
    use crate::server::{pin_lockout, recovery};
    let v: serde_json::Value = serde_json::from_str(request).unwrap_or_default();
    let pin = v["pin"].as_str().unwrap_or_default();
    if recovery::has_code() {
        return serde_json::json!({ "error": "already-set-up" }).to_string();
    }
    if let Some(secs) = pin_lockout::locked_secs_left() {
        return serde_json::json!({ "error": pin_lockout::locked_error(secs) }).to_string();
    }
    if !pin_matches(pin) {
        let e = pin_lockout::record_failure().login_error();
        return serde_json::json!({ "error": e }).to_string();
    }
    pin_lockout::record_success();
    let token = hbb_common::sodiumoxide::randombytes::randombytes(32);
    *FINISH.lock().unwrap() = Some((
        crate::server::pairing::key_hash(&token),
        now() + FINISH_TOKEN_SECS,
    ));
    hbb_common::log::info!("PC Always: Finish setup is open for 10 minutes");
    serde_json::json!({ "token": hex(&token) }).to_string()
}

/// Takes the open "Finish setup" if [token] is its token (once only).
fn take_finish_token(token: &[u8]) -> bool {
    let mut f = FINISH.lock().unwrap();
    let ok = match f.as_ref() {
        Some((hash, expires)) => {
            now() <= *expires && same_text(hash, &crate::server::pairing::key_hash(token))
        }
        None => false,
    };
    if ok {
        *f = None;
    }
    ok
}

/// On the home PC's app: checks the PC PIN with the service, then starts PC
/// Always on the plugged-in stick with the one-time token. Replies "ok",
/// "no-stick", "already-set-up", "PCA_PIN_WRONG:<left>", "PCA_PIN_LOCKED:<s>"
/// or "error:<text>".
#[cfg(windows)]
pub fn start_finish_from_home(pin: &str) -> String {
    let req = serde_json::json!({ "pin": pin }).to_string();
    let reply = match crate::ipc::pca_request("pca-finish-open", req) {
        Ok(r) => r,
        Err(e) => return format!("error:{e}"),
    };
    let v: serde_json::Value = serde_json::from_str(&reply).unwrap_or_default();
    if let Some(e) = v["error"].as_str() {
        return e.to_owned();
    }
    let Some(token) = v["token"].as_str() else {
        return "error:no reply".to_owned();
    };
    let Some(launcher) = find_stick_launcher() else {
        return "no-stick".to_owned();
    };
    match std::process::Command::new(&launcher)
        .env("PCA_FINISH_TOKEN", token)
        .current_dir(launcher.parent().unwrap_or(std::path::Path::new("\\")))
        .spawn()
    {
        Ok(_) => "ok".to_owned(),
        Err(e) => format!("error:{e}"),
    }
}

/// The launcher of a PC Always USB stick plugged into this PC, if any:
/// X:\PCAlways.exe with its PCAlways-app folder.
#[cfg(windows)]
fn find_stick_launcher() -> Option<std::path::PathBuf> {
    ('D'..='Z').find_map(|d| {
        let root = std::path::PathBuf::from(format!("{d}:\\"));
        let launcher = root.join("PCAlways.exe");
        let app = root.join("PCAlways-app").join("PCAlways.exe");
        (launcher.is_file() && app.is_file()).then_some(launcher)
    })
}

/// From the stick, through the installed copy: {"token", "key", "fp", "name"}.
fn finish_with_token(v: &serde_json::Value) -> String {
    let err = |e: &str| serde_json::json!({ "error": e }).to_string();
    let token = v["token"].as_str().and_then(unhex).unwrap_or_default();
    let key = v["key"].as_str().and_then(unhex).unwrap_or_default();
    let fp = v["fp"].as_str().and_then(unhex).unwrap_or_default();
    if key.len() != crate::server::pairing::KEY_LEN || fp.is_empty() {
        return err("bad-request");
    }
    if !take_finish_token(&token) {
        hbb_common::log::warn!("PC Always: Finish setup refused, no valid token");
        return err("finish-expired");
    }
    finish_pairing(
        v["name"].as_str().unwrap_or_default(),
        &fp,
        &crate::server::pairing::key_hash(&key),
        None,
    )
}

/// Equal, without stopping at the first difference.
fn same_text(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0u8, |x, (p, q)| x | (p ^ q)) == 0
}

/// The installed copy's side, run as "--pca-setup-pair" by the stick: hands
/// {"pin", "key"} from stdin to the service and prints its reply.
pub fn setup_pair_from_stick(request: &str) -> String {
    let mut last = String::from("no-service");
    for _ in 0..SERVICE_WAIT_SECS {
        match crate::ipc::pca_request("pca-setup-finish", request.to_owned()) {
            Ok(reply) => return reply,
            Err(e) => last = e.to_string(),
        }
        std::thread::sleep(std::time::Duration::from_secs(1));
    }
    hbb_common::log::warn!("PC Always: setup could not reach the service: {last}");
    serde_json::json!({ "error": "no-service" }).to_string()
}

pub fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{:02x}", x)).collect()
}

pub fn unhex(s: &str) -> Option<Vec<u8>> {
    if s.len() % 2 != 0 || s.is_empty() {
        return None;
    }
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(s.get(i..i + 2)?, 16).ok())
        .collect()
}

#[cfg(test)]
mod tests {
    use super::is_valid_pin;

    #[test]
    fn pin_must_be_six_digits() {
        assert!(is_valid_pin("123456"));
        assert!(!is_valid_pin("12345"));
        assert!(!is_valid_pin("1234567"));
        assert!(!is_valid_pin("12a456"));
        assert!(!is_valid_pin(""));
    }

    #[test]
    fn hex_round_trip() {
        let b = vec![0u8, 1, 0xab, 0xff];
        assert_eq!(super::unhex(&super::hex(&b)), Some(b));
        assert_eq!(super::unhex("abc"), None);
        assert_eq!(super::unhex(""), None);
        assert_eq!(super::unhex("zz"), None);
    }

    #[test]
    fn setup_key_must_match_its_hash() {
        use crate::server::pairing::key_hash;
        let key = [7u8; 32];
        let other = [8u8; 32];
        assert!(super::same_text(&key_hash(&key), &key_hash(&key)));
        assert!(!super::same_text(&key_hash(&key), &key_hash(&other)));
        assert!(!super::same_text("", &key_hash(&key)));
    }

    #[test]
    fn setup_file_sits_next_to_the_exe() {
        let p = super::setup_file_next_to(std::path::Path::new(r"C:\Program Files\PCAlways\PCAlways.exe"))
            .unwrap();
        assert!(p.ends_with("pca-setup.json"));
        assert!(p.to_string_lossy().contains("PCAlways"));
    }

    #[test]
    fn finish_token_works_once() {
        let token = [5u8; 32];
        *super::FINISH.lock().unwrap() = Some((
            crate::server::pairing::key_hash(&token),
            super::now() + 60,
        ));
        assert!(!super::take_finish_token(&[6u8; 32]));
        assert!(super::take_finish_token(&token));
        assert!(!super::take_finish_token(&token));
    }

    #[test]
    fn finish_token_expires() {
        let token = [7u8; 32];
        *super::FINISH.lock().unwrap() =
            Some((crate::server::pairing::key_hash(&token), 1));
        assert!(!super::take_finish_token(&token));
    }

    #[test]
    fn setup_exe_offers_install_only_on_a_normal_uninstalled_pc() {
        assert!(super::should_offer_install(true, false, false));
        assert!(!super::should_offer_install(true, true, false)); // the stick
        assert!(!super::should_offer_install(true, false, true)); // installed
        assert!(!super::should_offer_install(false, false, false)); // --noinstall etc.
    }
}
