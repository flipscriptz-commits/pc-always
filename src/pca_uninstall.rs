//! PC Always build 41: the "Uninstall PC Always" screen and its optional
//! "Remove all settings, start fresh" wipe.
//!
//! - `--uninstall` on an EXE install copies the install folder to
//!   `%TEMP%\PCAlways-uninstall-<id>` and starts that copy with
//!   `--uninstall-ui` (the screen can't run from the folder it removes).
//!   MSI installs, and any `--uninstall` with more arguments, keep the old
//!   silent path, which never wipes.
//! - The screen's Uninstall runs the usual removal (elevated). Only when the
//!   box is ticked are the wipe commands added after it: by then the service
//!   is removed and every other PC Always process is closed.
//! - The wipe touches only the allowlist ([`allowed`]): the LocalService
//!   `PCAlways` folder, the signed-in user's `%APPDATA%\PCAlways`, and the
//!   systemprofile one (only if it exists; PC Always redirects it to
//!   LocalService, so it normally doesn't).

use hbb_common::log;
use std::path::{Path, PathBuf};

/// Prefix of the screen's temporary copy, under the user's temp folder.
pub const TEMP_PREFIX: &str = "PCAlways-uninstall-";

/// Characters that never appear in a wipe path: wildcards, cmd specials and
/// quotes (a path with any of them is refused, never escaped).
const FORBIDDEN: &[char] = &['*', '?', '"', '<', '>', '|', '%', '!', '^', '&', '\r', '\n'];

fn norm(p: &str) -> String {
    p.replace('/', "\\").trim_end_matches('\\').to_lowercase()
}

/// Build 44: a folder path for comparing temp folders: a `\\?\` drive
/// prefix dropped (network `\\?\UNC\` paths keep it, so never match a
/// drive path), then as [`norm`]. Only for the temp-copy checks, never for
/// the wipe guard.
fn norm_dir(p: &str) -> String {
    let p = p.replace('/', "\\");
    let p = match p.strip_prefix(r"\\?\") {
        Some(rest) if !rest.to_lowercase().starts_with("unc\\") => rest.to_owned(),
        _ => p,
    };
    norm(&p)
}

/// Build 44: whether two paths are the same folder. When both exist,
/// Windows resolves them (long names, real case, links followed) and those
/// are compared; otherwise their text is. Also says which was used.
pub fn same_dir(a: &Path, b: &Path) -> (bool, &'static str) {
    match (std::fs::canonicalize(a), std::fs::canonicalize(b)) {
        (Ok(x), Ok(y)) => (
            norm_dir(&x.to_string_lossy()) == norm_dir(&y.to_string_lossy()),
            "canonical",
        ),
        _ => (
            norm_dir(&a.to_string_lossy()) == norm_dir(&b.to_string_lossy()),
            "text",
        ),
    }
}

/// Build 44: the name of the screen's temporary copy, as `start_screen`
/// makes it: `PCAlways-uninstall-<pid>-<ms>`.
pub fn copy_dir_name(pid: u32, ms: u128) -> String {
    format!("{TEMP_PREFIX}{pid}-{ms}")
}

/// Build 44: the cleanup's own log, in the temp folder (outside the copy,
/// so it outlives it).
pub const CLEANUP_LOG: &str = "PCAlways-cleanup.log";

pub fn cleanup_log_path(temp: &Path) -> PathBuf {
    temp.join(CLEANUP_LOG)
}

/// Build 44: one timed line in [`CLEANUP_LOG`]; never fails the caller.
pub fn cleanup_log(temp: &Path, msg: &str) {
    use std::io::Write;
    if let Ok(mut f) = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(cleanup_log_path(temp))
    {
        writeln!(
            f,
            "{} [{}] {msg}\r",
            chrono::Local::now().format("%Y-%m-%d %H:%M:%S"),
            std::process::id()
        )
        .ok();
    }
}

/// Drive-absolute (`X:\...`), no wildcards or cmd specials, no `.`/`..`
/// segments, no empty segments.
fn plain_absolute(p: &str) -> bool {
    let b = p.as_bytes();
    if b.len() < 4 || !b[0].is_ascii_alphabetic() || b[1] != b':' || b[2] != b'\\' {
        return false;
    }
    if p.contains(FORBIDDEN) || p[2..].contains(':') {
        return false;
    }
    p[3..]
        .split('\\')
        .all(|s| !s.is_empty() && s != "." && s != ".." && s.trim() == s)
}

/// The path guard: true only for one of the three allowed folders.
/// `system_root` is `%SystemRoot%` (e.g. `C:\Windows`), `app` the app name.
pub fn allowed(path: &str, system_root: &str, app: &str) -> bool {
    let p = norm(path);
    let sr = norm(system_root);
    let app = app.to_lowercase();
    if app.is_empty() || app.contains(FORBIDDEN) || app.contains('\\') || app.contains("..") {
        return false;
    }
    if !plain_absolute(&p) || !plain_absolute(&sr) {
        return false;
    }
    let local_service = format!("{sr}\\serviceprofiles\\localservice\\appdata\\roaming\\{app}");
    let system_profile =
        format!("{sr}\\system32\\config\\systemprofile\\appdata\\roaming\\{app}");
    if p == local_service || p == system_profile {
        return true;
    }
    // The signed-in user's folder: <profile>\AppData\Roaming\<app>, with a
    // profile at least two folders deep (X:\Users\name), never under Windows.
    let tail = format!("\\appdata\\roaming\\{app}");
    let Some(profile) = p.strip_suffix(&tail) else {
        return false;
    };
    let rest = profile.get(3..).unwrap_or("");
    !rest.is_empty() && rest.split('\\').count() >= 2 && !p.starts_with(&format!("{sr}\\"))
}

/// The three wipe targets, from the environment of the (unelevated) screen.
pub fn targets(system_root: &str, user_appdata: &str, app: &str) -> Vec<String> {
    let sr = system_root.trim_end_matches(['\\', '/']);
    let ua = user_appdata.trim_end_matches(['\\', '/']);
    vec![
        format!("{sr}\\ServiceProfiles\\LocalService\\AppData\\Roaming\\{app}"),
        format!("{ua}\\{app}"),
        format!("{sr}\\System32\\config\\systemprofile\\AppData\\Roaming\\{app}"),
    ]
}

/// Commands that remove the allowed targets, each only if it exists, and
/// write any folder still there to `result` (one per line). A refused target
/// gets no command; the caller lists it as not removed.
/// Order per folder: delete; if that fails, take ownership and give the
/// Administrators group (by its SID, any Windows language) full rights, then
/// delete; if still there, wait 2 s and try once more.
pub fn wipe_cmds(targets: &[String], system_root: &str, app: &str, result: &str) -> String {
    let mut s = String::new();
    for t in targets.iter().filter(|t| allowed(t, system_root, app)) {
        s += &format!(
            "if exist \"{t}\" rd /s /q \"{t}\" > nul 2>&1\r\n\
             if exist \"{t}\" takeown /f \"{t}\" /r /d y > nul 2>&1\r\n\
             if exist \"{t}\" icacls \"{t}\" /grant *S-1-5-32-544:F /t /c /q > nul 2>&1\r\n\
             if exist \"{t}\" rd /s /q \"{t}\" > nul 2>&1\r\n\
             if exist \"{t}\" timeout /t 2 /nobreak > nul 2>&1\r\n\
             if exist \"{t}\" rd /s /q \"{t}\" > nul 2>&1\r\n\
             if exist \"{t}\" echo {t}>> \"{result}\"\r\n"
        );
    }
    s
}

/// The removal script: exactly `base` without the wipe; `base` then the wipe
/// commands with it.
pub fn compose(base: &str, wipe: Option<&str>) -> String {
    match wipe {
        None => base.to_owned(),
        Some(w) => format!("{base}\r\n{w}"),
    }
}

/// Whether `dir` is a screen copy folder: directly in `temp`, named
/// `PCAlways-uninstall-...`.
pub fn is_temp_copy_dir(dir: &Path, temp: &Path) -> bool {
    let name_ok = dir
        .file_name()
        .and_then(|n| n.to_str())
        .map(|n| n.len() > TEMP_PREFIX.len() && n.starts_with(TEMP_PREFIX) && !n.contains(FORBIDDEN))
        .unwrap_or(false);
    // Build 44: compared as Windows resolves them (see [`same_dir`]).
    let parent_ok = dir.parent().map(|p| same_dir(p, temp).0).unwrap_or(false);
    name_ok && parent_ok
}

/// Build 42: where the Uninstall screen keeps its own settings (and so its
/// log, next to them): inside its temp copy, or, if it isn't run from one,
/// a folder of its own in the temp folder. Never in a wipe folder (its open
/// log file kept %APPDATA%\PCAlways from being removed in build 41).
pub fn own_config_dir(exe_dir: &Path, temp: &Path, pid: u32) -> PathBuf {
    let base = if is_temp_copy_dir(exe_dir, temp) {
        exe_dir.to_path_buf()
    } else {
        temp.join(format!("{TEMP_PREFIX}{pid}-ui"))
    };
    base.join("PCAlways-data").join("config")
}

/// `--uninstall-ui`, first thing in core_main: send this process's settings
/// and log to [own_config_dir] before anything reads or writes them.
pub fn redirect_own_files() {
    let temp = std::env::temp_dir();
    let exe_dir = std::env::current_exe()
        .ok()
        .and_then(|e| e.parent().map(PathBuf::from))
        .unwrap_or_else(|| temp.clone());
    let dir = own_config_dir(&exe_dir, &temp, std::process::id());
    std::fs::create_dir_all(&dir).ok();
    hbb_common::config::set_config_dir_override(dir);
}

fn copy_dir(from: &Path, to: &Path) -> std::io::Result<()> {
    std::fs::create_dir_all(to)?;
    for e in std::fs::read_dir(from)? {
        let e = e?;
        let target = to.join(e.file_name());
        if e.file_type()?.is_dir() {
            copy_dir(&e.path(), &target)?;
        } else {
            std::fs::copy(e.path(), target)?;
        }
    }
    Ok(())
}

/// `--uninstall` (Settings > Apps, Start menu): copies the install folder to
/// the temp folder and starts the screen from there. False (old silent path)
/// on an MSI install or if the copy can't be made.
#[cfg(windows)]
pub fn start_screen() -> bool {
    if crate::platform::windows::pca_is_msi_install() {
        return false;
    }
    let (_, install_dir, _, exe) = crate::platform::windows::get_install_info();
    let exe_name = match Path::new(&exe).file_name() {
        Some(n) => n.to_owned(),
        None => return false,
    };
    let dir = std::env::temp_dir().join(copy_dir_name(
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis())
            .unwrap_or(0),
    ));
    if let Err(e) = copy_dir(Path::new(&install_dir), &dir) {
        log::error!("Uninstall screen: copy to {:?} failed: {e}", dir);
        std::fs::remove_dir_all(&dir).ok();
        return false;
    }
    match std::process::Command::new(dir.join(exe_name))
        .arg("--uninstall-ui")
        // Build 43: not the copy (it must be removable after Close).
        .current_dir(cleanup_cwd(&std::env::temp_dir()))
        .spawn()
    {
        Ok(_) => true,
        Err(e) => {
            log::error!("Uninstall screen: start failed: {e}");
            std::fs::remove_dir_all(&dir).ok();
            false
        }
    }
}

/// The screen's Uninstall. Returns JSON: {"ok":bool,"left":[...]} where
/// `left` lists the wipe folders still there (or refused by the guard).
#[cfg(windows)]
pub fn run(wipe: bool) -> String {
    let app = crate::get_app_name();
    let system_root = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
    let appdata = std::env::var("APPDATA").unwrap_or_default();
    let dir = std::env::current_exe()
        .ok()
        .and_then(|e| e.parent().map(|p| p.to_path_buf()))
        .unwrap_or_else(std::env::temp_dir);
    let result_file = dir.join("uninstall_left.txt");
    std::fs::remove_file(&result_file).ok();
    let mut left: Vec<String> = Vec::new();
    let wipe = wipe && !crate::platform::windows::pca_is_msi_install();
    let t = targets(&system_root, &appdata, &app);
    let wipe_script = if wipe {
        left.extend(t.iter().filter(|p| !allowed(p, &system_root, &app)).cloned());
        let result = result_file.to_string_lossy().to_string();
        if result.contains(FORBIDDEN) {
            None
        } else {
            Some(wipe_cmds(&t, &system_root, &app, &result))
        }
    } else {
        None
    };
    let ok = match crate::platform::windows::pca_uninstall(wipe_script.as_deref()) {
        Ok(()) => true,
        Err(e) => {
            log::error!("Uninstall failed: {e:#}");
            false
        }
    };
    if let Ok(text) = std::fs::read_to_string(&result_file) {
        left.extend(text.lines().map(|l| l.trim().to_owned()).filter(|l| !l.is_empty()));
    }
    std::fs::remove_file(&result_file).ok();
    // Build 42: a final pass on the user's own folder, from this process
    // (the folder is the user's), after the elevated removal: catches
    // anything written there meanwhile. Its result replaces the script's.
    if ok && wipe && allowed(&t[1], &system_root, &app) {
        let user = Path::new(&t[1]);
        if user.exists() {
            std::fs::remove_dir_all(user).ok();
        }
        left.retain(|p| norm(p) != norm(&t[1]));
        if user.exists() {
            left.push(t[1].clone());
        }
    }
    left.dedup();
    serde_json::json!({ "ok": ok, "left": left }).to_string()
}

/// Closing the screen: removes the temporary copy a few seconds after this
/// process exits (only a `PCAlways-uninstall-...` folder in the temp folder).
/// Build 44: `source` says how the screen was closed (Close button, or the
/// window's X / Alt+F4); every step goes to [`CLEANUP_LOG`].
#[cfg(windows)]
pub fn cleanup_later(source: &str) {
    use std::os::windows::process::CommandExt;
    let temp = std::env::temp_dir();
    let exe = std::env::current_exe();
    cleanup_log(&temp, &format!("close from {source}: exe {exe:?}, temp {temp:?}"));
    let Some(dir) = exe.ok().and_then(|e| e.parent().map(PathBuf::from)) else {
        cleanup_log(&temp, "no exe folder: nothing removed");
        return;
    };
    let resolved = |p: &Path| match std::fs::canonicalize(p) {
        Ok(c) => format!("{c:?}"),
        Err(e) => format!("(not resolved: {e})"),
    };
    let parent = dir.parent().map(PathBuf::from).unwrap_or_default();
    let (same, how) = same_dir(&parent, &temp);
    let guard = is_temp_copy_dir(&dir, &temp);
    cleanup_log(
        &temp,
        &format!(
            "copy {dir:?} resolves to {}; temp resolves to {}; copy is in temp: {same} ({how}); guard: {}",
            resolved(&dir),
            resolved(&temp),
            if guard { "accepted" } else { "refused, nothing removed" }
        ),
    );
    if !guard {
        return;
    }
    let Some(script) = cleanup_script(&dir, std::process::id(), &cleanup_log_path(&temp)) else {
        cleanup_log(&temp, "a path has characters cmd can't take: nothing removed");
        return;
    };
    cleanup_log(&temp, &format!("script: {script}"));
    // Build 43: started from the temp folder (a process standing in the
    // copy keeps it from being removed), with no input or output, and the
    // script passed to cmd as is (Rust's quoting is not cmd's). Build 44:
    // /v:on for the times in its log lines.
    match std::process::Command::new("cmd")
        .current_dir(cleanup_cwd(&temp))
        .args(["/d", "/v:on", "/s", "/c"])
        .raw_arg(format!("\"{script}\""))
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .creation_flags(0x08000000) // CREATE_NO_WINDOW
        .spawn()
    {
        Ok(c) => cleanup_log(&temp, &format!("cmd started, pid {}", c.id())),
        Err(e) => cleanup_log(&temp, &format!("cmd failed to start: {e}")),
    }
}

/// Build 43: the folder the cleanup (and the screen) start in: the temp
/// folder itself, never the copy.
pub fn cleanup_cwd(temp: &Path) -> PathBuf {
    temp.to_path_buf()
}

/// Build 44: tries at deleting the copy, 3 s apart (3 minutes in all).
pub const CLEANUP_TRIES: u32 = 60;

/// Removes the screen's copy (`dir`) after the screen (`pid`) has exited,
/// logging each step to `log`. Run with `cmd /d /v:on /s /c`.
/// 1. Waits for the screen to end: up to 10 rounds of tasklist plus a 2 s
///    wait (about 20 s), then goes on anyway. Waits use ping, which needs no
///    console (`timeout` quits at once without one).
/// 2. Up to [`CLEANUP_TRIES`] deletes, 3 s apart, stopping once it's gone.
pub fn cleanup_script(dir: &Path, pid: u32, log: &Path) -> Option<String> {
    let d = dir.to_string_lossy().to_string();
    let l = log.to_string_lossy().to_string();
    if d.is_empty() || l.is_empty() || d.contains(FORBIDDEN) || l.contains(FORBIDDEN) {
        return None;
    }
    let n = CLEANUP_TRIES;
    // `>>"log" echo ...` puts the redirection first, so no text can be
    // taken as a handle number; the lines have no parentheses.
    let say = |text: &str| format!(">>\"{l}\" echo !date! !time! cmd: {text}");
    let running = format!("tasklist /fi \"PID eq {pid}\" /nh | find \" {pid} \" > nul");
    Some(format!(
        "{start} & for /l %w in (1,1,10) do @({running} && ping -n 3 127.0.0.1 > nul) & \
         ({running} && ({still}) || ({ended})) & \
         for /l %i in (1,1,{n}) do @(if exist \"{d}\" (rd /s /q \"{d}\" > nul 2>&1 & if exist \"{d}\" ({fail} & ping -n 4 127.0.0.1 > nul) else ({done} & exit)) else ({gone} & exit)) & \
         {gave_up}",
        start = say(&format!("started, waiting up to 20 s for the screen {pid} to end")),
        still = say(&format!("screen {pid} still running after 20 s, deleting anyway")),
        ended = say(&format!("screen {pid} has ended")),
        fail = say("try %i: still there"),
        done = say("try %i: removed"),
        gone = say("try %i: folder already gone"),
        gave_up = say(&format!("gave up after {n} tries, folder still there")),
    ))
}

/// Build 44: leftover copies are removed at start-up once older than this.
pub const STALE_AFTER: std::time::Duration = std::time::Duration::from_secs(10 * 60);

/// Build 44: which entries of the temp folder are leftover copies to remove:
/// folders (not files or links) named and placed like the screen's copy,
/// last changed more than [`STALE_AFTER`] ago, never the folder this app
/// runs from. Entries: (path, is a folder, last changed).
pub fn stale_copies(
    temp: &Path,
    entries: &[(PathBuf, bool, Option<std::time::SystemTime>)],
    now: std::time::SystemTime,
    own: Option<&Path>,
) -> Vec<PathBuf> {
    entries
        .iter()
        .filter(|(p, is_dir, changed)| {
            *is_dir
                && is_temp_copy_dir(p, temp)
                && own.map_or(true, |o| !same_dir(p, o).0)
                && changed
                    .and_then(|c| now.duration_since(c).ok())
                    .map_or(false, |age| age > STALE_AFTER)
        })
        .map(|(p, ..)| p.clone())
        .collect()
}

/// Build 44: at normal start-up, removes leftover copies (see
/// [`stale_copies`]). Each is first renamed: Windows refuses that while any
/// file in it is open, so a copy still in use is skipped, never half
/// removed. Logged to [`CLEANUP_LOG`].
#[cfg(windows)]
pub fn sweep_on_startup() {
    let temp = std::env::temp_dir();
    let own = std::env::current_exe()
        .ok()
        .and_then(|e| e.parent().map(PathBuf::from));
    let Ok(read) = std::fs::read_dir(&temp) else {
        return;
    };
    let entries: Vec<_> = read
        .flatten()
        .filter(|e| e.file_name().to_string_lossy().starts_with(TEMP_PREFIX))
        .map(|e| {
            let meta = std::fs::symlink_metadata(e.path()).ok();
            (
                e.path(),
                meta.as_ref().map_or(false, |m| m.file_type().is_dir()),
                meta.and_then(|m| m.modified().ok()),
            )
        })
        .collect();
    for p in stale_copies(&temp, &entries, std::time::SystemTime::now(), own.as_deref()) {
        let mut moved = p.clone().into_os_string();
        moved.push(".old");
        let moved = PathBuf::from(moved);
        if let Err(e) = std::fs::rename(&p, &moved) {
            cleanup_log(&temp, &format!("start-up: {p:?} in use, skipped: {e}"));
            continue;
        }
        match std::fs::remove_dir_all(&moved) {
            Ok(()) => cleanup_log(&temp, &format!("start-up: removed leftover copy {p:?}")),
            Err(e) => cleanup_log(&temp, &format!("start-up: could not remove {moved:?}: {e}")),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SR: &str = r"C:\Windows";
    const APP: &str = "PCAlways";

    #[test]
    fn guard_accepts_only_the_three_folders() {
        for p in [
            r"C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\PCAlways",
            r"c:\windows\serviceprofiles\localservice\appdata\roaming\pcalways\",
            "C:/Windows/ServiceProfiles/LocalService/AppData/Roaming/PCAlways",
            r"C:\Windows\System32\config\systemprofile\AppData\Roaming\PCAlways",
            r"C:\Users\Jo\AppData\Roaming\PCAlways",
            r"D:\Profiles\Jo Smith\AppData\Roaming\PCAlways",
        ] {
            assert!(allowed(p, SR, APP), "should allow {p}");
        }
    }

    #[test]
    fn guard_refuses_everything_else() {
        for p in [
            "",
            r"C:\",
            "C:",
            r"PCAlways",
            r"AppData\Roaming\PCAlways",
            r"C:\Windows",
            r"C:\Windows\ServiceProfiles\LocalService",
            r"C:\Windows\ServiceProfiles\LocalService\AppData\Roaming",
            r"C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\RustDesk",
            r"C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\PCAlways\config",
            r"C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\PCAlways\..",
            r"C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\*",
            r"C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\PCAlway?",
            r"C:\Users\*\AppData\Roaming\PCAlways",
            r"C:\Users\..\AppData\Roaming\PCAlways",
            r"C:\Users\Jo\..\..\AppData\Roaming\PCAlways",
            r"C:\AppData\Roaming\PCAlways",
            r"C:\Users\AppData\Roaming\PCAlways",
            r"C:\Windows\Temp\AppData\Roaming\PCAlways",
            r"\\server\share\Users\Jo\AppData\Roaming\PCAlways",
            r"C:\Users\Jo\AppData\Roaming\PCAlways\peers",
            r"C:\Users\Jo\AppData\Local\PCAlways",
            r"C:\Users\Jo%\AppData\Roaming\PCAlways",
            r"C:\Users\A&B\AppData\Roaming\PCAlways",
            r#"C:\Users\Jo"\AppData\Roaming\PCAlways"#,
            r"C:\Program Files\PCAlways",
        ] {
            assert!(!allowed(p, SR, APP), "should refuse {p:?}");
        }
        // A bad app name or Windows folder refuses everything.
        let ok = r"C:\Users\Jo\AppData\Roaming\PCAlways";
        assert!(!allowed(ok, SR, ""));
        assert!(!allowed(ok, SR, ".."));
        assert!(!allowed(ok, "", APP));
    }

    #[test]
    fn targets_are_the_three_folders() {
        let t = targets(r"C:\Windows\", r"C:\Users\Jo\AppData\Roaming", APP);
        assert_eq!(
            t,
            vec![
                r"C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\PCAlways",
                r"C:\Users\Jo\AppData\Roaming\PCAlways",
                r"C:\Windows\System32\config\systemprofile\AppData\Roaming\PCAlways",
            ]
        );
        assert!(t.iter().all(|p| allowed(p, SR, APP)));
    }

    #[test]
    fn wipe_commands_quote_guard_and_use_the_admin_sid() {
        let mut t = targets(SR, r"C:\Users\Jo Smith\AppData\Roaming", APP);
        t.push(r"C:\Windows".to_owned());
        t.push(r"C:\Users\Jo\AppData\Roaming\*".to_owned());
        let s = wipe_cmds(&t, SR, APP, r"C:\Temp\left.txt");
        // Every command is gated by "if exist" (the systemprofile folder is
        // only touched if it exists), and every path is quoted.
        for line in s.lines() {
            assert!(line.starts_with("if exist \""), "{line}");
        }
        assert!(s.contains(r#"rd /s /q "C:\Users\Jo Smith\AppData\Roaming\PCAlways""#));
        assert!(s.contains(
            r#"rd /s /q "C:\Windows\System32\config\systemprofile\AppData\Roaming\PCAlways""#
        ));
        assert!(s.contains("*S-1-5-32-544:F"));
        assert!(!s.contains("Administrators"));
        // Refused paths get no command at all.
        assert!(!s.contains(r#""C:\Windows""#));
        assert!(!s.contains(r"Roaming\*"));
        // Only the allowed folders appear.
        let mut quoted: Vec<&str> = s.split('"').skip(1).step_by(2).collect();
        quoted.sort();
        quoted.dedup();
        assert_eq!(quoted.len(), 4, "{quoted:?}"); // 3 folders + result file
        assert_eq!(wipe_cmds(&[], SR, APP, "x"), "");
    }

    #[test]
    fn no_wipe_leaves_the_removal_script_unchanged() {
        let base = "chcp 65001\r\nrd /s /q \"C:\\Program Files\\PCAlways\"";
        assert_eq!(compose(base, None), base);
        let w = wipe_cmds(&targets(SR, r"C:\Users\Jo\AppData\Roaming", APP), SR, APP, "r");
        let both = compose(base, Some(&w));
        assert!(both.starts_with(base) && both.ends_with(&w));
    }

    /// Build 42: the Uninstall screen's own settings and log never land in a
    /// wipe folder (build 41's log in %APPDATA%\PCAlways blocked the wipe).
    #[test]
    fn uninstall_ui_never_logs_in_a_wipe_folder() {
        let temp = Path::new(r"C:\Users\Jo\AppData\Local\Temp");
        let wipe = targets(SR, r"C:\Users\Jo\AppData\Roaming", APP);
        let copy = temp.join("PCAlways-uninstall-12-34");
        for exe_dir in [
            copy.clone(),
            PathBuf::from(r"C:\Program Files\PCAlways"),
            PathBuf::from(r"C:\Users\Jo\AppData\Roaming\PCAlways"),
        ] {
            let config = own_config_dir(&exe_dir, temp, 7);
            // Exactly how init_log picks its folder (Config::log_path).
            let log = hbb_common::config::Config::log_dir_for(&config.join(""));
            for dir in [&config, &log] {
                let d = dir.to_string_lossy().to_string();
                assert!(dir.starts_with(temp), "{d} not in temp");
                for w in &wipe {
                    assert!(
                        !norm(&d).starts_with(&norm(w)),
                        "{d} is inside wipe folder {w}"
                    );
                }
                assert!(!allowed(&d, SR, APP), "{d} is a wipe folder");
            }
        }
        // From the temp copy: inside the copy, removed with it on Close.
        let config = own_config_dir(&copy, temp, 7);
        assert!(config.starts_with(&copy));
        assert!(hbb_common::config::Config::log_dir_for(&config.join("")).starts_with(&copy));
    }

    /// Build 43: the copy is removed after Close: the cleanup doesn't stand
    /// in it, doesn't use `timeout`, waits with ping and retries.
    #[test]
    fn cleanup_runs_outside_the_copy_without_timeout() {
        let temp = Path::new(r"C:\Users\Jo\AppData\Local\Temp");
        let copy = temp.join("PCAlways-uninstall-12-34");
        let cwd = cleanup_cwd(temp);
        assert!(!cwd.starts_with(&copy), "cleanup starts inside the copy");
        assert_eq!(cwd, temp);
        let log = cleanup_log_path(temp);
        let s = cleanup_script(&copy, 1800, &log).unwrap();
        assert!(!s.to_lowercase().contains("timeout"), "{s}");
        assert!(s.contains("ping -n 4 127.0.0.1 > nul"), "{s}");
        assert!(s.contains(r#"rd /s /q "C:\Users\Jo\AppData\Local\Temp\PCAlways-uninstall-12-34""#));
        // Only the copy is deleted; the log is only written; the screen's
        // pid only looked up.
        let quoted: std::collections::BTreeSet<&str> =
            s.split('"').skip(1).step_by(2).collect();
        let expected: std::collections::BTreeSet<&str> = [
            r"C:\Users\Jo\AppData\Local\Temp\PCAlways-uninstall-12-34",
            r"C:\Users\Jo\AppData\Local\Temp\PCAlways-cleanup.log",
            "PID eq 1800",
            " 1800 ",
        ]
        .into();
        assert_eq!(quoted, expected);
        assert_eq!(s.matches("rd /s /q").count(), 1);
        assert!(cleanup_script(Path::new(r"C:\Temp\a&b"), 1, &log).is_none());
        assert!(cleanup_script(&copy, 1, Path::new(r"C:\Temp\100%.log")).is_none());
    }

    /// Build 44: wait for the screen up to about 20 s, then delete anyway;
    /// delete for longer than 30 s (3 minutes); log every step.
    #[test]
    fn cleanup_waits_20_s_then_retries_3_minutes_and_logs() {
        let temp = Path::new(r"C:\Users\user\AppData\Local\Temp");
        let copy = temp.join(copy_dir_name(1800, 1796604976334));
        let log = cleanup_log_path(temp);
        assert_eq!(log, Path::new(r"C:\Users\user\AppData\Local\Temp\PCAlways-cleanup.log"));
        assert!(!log.starts_with(&copy), "log must outlive the copy");
        let s = cleanup_script(&copy, 1800, &log).unwrap();
        // Wait: 10 rounds of tasklist + 2 s, skipping the wait once ended.
        assert!(s.contains(
            r#"for /l %w in (1,1,10) do @(tasklist /fi "PID eq 1800" /nh | find " 1800 " > nul && ping -n 3 127.0.0.1 > nul)"#
        ), "{s}");
        // Then goes on whether or not the screen ended.
        let wait_end = s.find("for /l %i").unwrap();
        assert!(s[..wait_end].contains("still running after 20 s, deleting anyway"));
        assert!(s[..wait_end].contains("has ended"));
        // Deletes: 60 tries 3 s apart = 3 minutes, more than 30 s.
        assert!(s.contains(&format!("for /l %i in (1,1,{CLEANUP_TRIES})")));
        assert!(CLEANUP_TRIES as u64 * 3 > 30);
        for text in ["started", "try %i: still there", "try %i: removed", "gave up after 60 tries"] {
            assert!(s.contains(text), "no log line {text:?}: {s}");
        }
        // Every log line goes to the log file, redirection first.
        assert_eq!(
            s.matches(r#">>"C:\Users\user\AppData\Local\Temp\PCAlways-cleanup.log" echo !date! !time! cmd: "#).count(),
            s.matches(" echo ").count()
        );
    }

    /// Build 44: the real folder name from check 77 b on the guest PC.
    #[test]
    fn guard_accepts_the_real_copy_name() {
        let temp = Path::new(r"C:\Users\user\AppData\Local\Temp\");
        let real = Path::new(r"C:\Users\user\AppData\Local\Temp\PCAlways-uninstall-1800-1796604976334");
        assert!(is_temp_copy_dir(real, temp));
        assert_eq!(copy_dir_name(1800, 1796604976334), "PCAlways-uninstall-1800-1796604976334");
        for (pid, ms) in [(1, 0), (4, 1700000000000), (u32::MAX, u128::from(u64::MAX))] {
            assert!(is_temp_copy_dir(&temp.join(copy_dir_name(pid, ms)), temp), "{pid} {ms}");
        }
        assert!(cleanup_script(real, 1800, &cleanup_log_path(temp)).is_some());
    }

    /// Build 44: the same folder written differently is the same; others
    /// and look-alikes are not.
    #[test]
    fn canonical_guard_compares_the_folder_not_its_spelling() {
        let temp = Path::new(r"C:\Users\user\AppData\Local\Temp");
        let name = "PCAlways-uninstall-1800-1796604976334";
        for t in [
            r"C:\Users\user\AppData\Local\Temp\",
            r"c:\users\USER\appdata\local\temp",
            r"\\?\C:\Users\user\AppData\Local\Temp",
            "C:/Users/user/AppData/Local/Temp/",
        ] {
            assert!(same_dir(Path::new(t), temp).0, "{t}");
            assert!(is_temp_copy_dir(&Path::new(t).join(name), temp), "{t}");
            assert!(is_temp_copy_dir(&temp.join(name), Path::new(t)), "{t}");
        }
        for t in [
            r"C:\Users\user\AppData\Local\Temp2",
            r"C:\Users\user\AppData\Local",
            r"\\?\UNC\server\C$\Users\user\AppData\Local\Temp",
            r"D:\Users\user\AppData\Local\Temp",
        ] {
            assert!(!is_temp_copy_dir(&Path::new(t).join(name), temp), "{t}");
        }
        for n in ["PCAlways-uninstall", "PCAlways-uninstal-1-2", "XPCAlways-uninstall-1-2", "PCAlways-uninstall-1&2"] {
            assert!(!is_temp_copy_dir(&temp.join(n), temp), "{n}");
        }
        // Real folders: resolved by Windows, an 8.3 or \\?\ spelling of the
        // real temp folder is the same folder.
        let real_temp = std::env::temp_dir();
        let dir = real_temp.join(copy_dir_name(std::process::id(), 7));
        std::fs::create_dir_all(&dir).unwrap();
        let canon = std::fs::canonicalize(&real_temp).unwrap();
        assert_eq!(same_dir(&canon, &real_temp), (true, "canonical"));
        assert!(is_temp_copy_dir(&dir, &canon));
        assert!(is_temp_copy_dir(&std::fs::canonicalize(&dir).unwrap(), &real_temp));
        assert!(!same_dir(&dir, &real_temp).0);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    /// Build 44: the start-up sweep picks only old copies.
    #[test]
    fn sweep_removes_only_old_copies() {
        use std::time::{Duration, SystemTime};
        let temp = Path::new(r"C:\Users\user\AppData\Local\Temp");
        let now = SystemTime::UNIX_EPOCH + Duration::from_secs(1_000_000);
        let ago = |m: u64| Some(now - Duration::from_secs(m * 60));
        let old = temp.join("PCAlways-uninstall-1800-1796604976334");
        let own = temp.join("PCAlways-uninstall-2-2");
        let entries = vec![
            (old.clone(), true, ago(11)),
            (temp.join("PCAlways-uninstall-3-3"), true, ago(9)), // too new
            (own.clone(), true, ago(60)),                        // running from it
            (temp.join("PCAlways-uninstall-4-4"), false, ago(60)), // a file or link
            (temp.join("PCAlways-uninstall-5-5"), true, None),     // age unknown
            (temp.join("Other-uninstall-6-6"), true, ago(60)),
            (temp.join("PCAlways-cleanup.log"), false, ago(60)),
            (temp.join("x").join("PCAlways-uninstall-7-7"), true, ago(60)),
            (temp.join("PCAlways-uninstall-8-8"), true, Some(now + Duration::from_secs(60))),
        ];
        assert_eq!(stale_copies(temp, &entries, now, Some(&own)), vec![old.clone()]);
        assert_eq!(STALE_AFTER, Duration::from_secs(600));
        // Exactly 10 minutes is not yet old.
        assert!(stale_copies(temp, &[(old.clone(), true, ago(10))], now, None).is_empty());
    }

    /// Build 44: the sweep renames a copy before removing it; Windows
    /// refuses that while a file in it is open, so a copy in use is skipped.
    #[test]
    fn a_copy_in_use_cannot_be_renamed() {
        let dir = std::env::temp_dir().join(copy_dir_name(std::process::id(), 8));
        std::fs::create_dir_all(&dir).unwrap();
        let held = std::fs::File::create(dir.join("PCAlways.exe")).unwrap();
        let moved = dir.with_extension("old");
        assert!(std::fs::rename(&dir, &moved).is_err(), "renamed while in use");
        drop(held);
        std::fs::rename(&dir, &moved).unwrap();
        std::fs::remove_dir_all(&moved).unwrap();
    }

    #[test]
    fn temp_copy_cleanup_only_for_its_own_folder() {
        let temp = Path::new(r"C:\Users\Jo\AppData\Local\Temp");
        assert!(is_temp_copy_dir(&temp.join("PCAlways-uninstall-12-34"), temp));
        assert!(!is_temp_copy_dir(&temp.join("PCAlways-uninstall-"), temp));
        assert!(!is_temp_copy_dir(&temp.join("Other"), temp));
        assert!(!is_temp_copy_dir(temp, temp));
        assert!(!is_temp_copy_dir(
            Path::new(r"C:\Program Files\PCAlways-uninstall-1"),
            temp
        ));
        assert!(!is_temp_copy_dir(&temp.join("x").join("PCAlways-uninstall-1"), temp));
    }
}
