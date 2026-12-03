//! PC Always USB stick launcher ("Start PC Always.exe").
//!
//! Stick layout:
//!   Start PC Always.exe   this program, the only thing people see
//!   autorun.inf           drive label and icon (hidden)
//!   PCAlways-app\         the app, its "portable" marker and its data (hidden)
//!
//! A zip does not keep the hidden attribute, so the launcher hides
//! autorun.inf and the app folder each time it runs, then starts the app.

#![windows_subsystem = "windows"]

use std::path::{Path, PathBuf};

const APP_DIR: &str = "PCAlways-app";
const APP_EXE: &str = "PCAlways.exe";

#[cfg(windows)]
mod win {
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;

    const FILE_ATTRIBUTE_HIDDEN: u32 = 0x2;
    const INVALID_FILE_ATTRIBUTES: u32 = u32::MAX;
    const MB_ICONERROR: u32 = 0x10;

    #[link(name = "kernel32")]
    extern "system" {
        fn GetFileAttributesW(name: *const u16) -> u32;
        fn SetFileAttributesW(name: *const u16, attrs: u32) -> i32;
    }
    #[link(name = "user32")]
    extern "system" {
        fn MessageBoxW(hwnd: isize, text: *const u16, caption: *const u16, kind: u32) -> i32;
    }

    fn wide(s: &std::ffi::OsStr) -> Vec<u16> {
        s.encode_wide().chain(std::iter::once(0)).collect()
    }

    pub fn hide(path: &Path) {
        let w = wide(path.as_os_str());
        unsafe {
            let a = GetFileAttributesW(w.as_ptr());
            if a != INVALID_FILE_ATTRIBUTES && a & FILE_ATTRIBUTE_HIDDEN == 0 {
                SetFileAttributesW(w.as_ptr(), a | FILE_ATTRIBUTE_HIDDEN);
            }
        }
    }

    pub fn error(text: &str) {
        let t = wide(std::ffi::OsStr::new(text));
        let c = wide(std::ffi::OsStr::new("PC Always"));
        unsafe {
            MessageBoxW(0, t.as_ptr(), c.as_ptr(), MB_ICONERROR);
        }
    }
}

fn root() -> Option<PathBuf> {
    Some(std::env::current_exe().ok()?.parent()?.to_path_buf())
}

fn start(root: &Path) -> Result<(), String> {
    let dir = root.join(APP_DIR);
    let exe = dir.join(APP_EXE);
    #[cfg(windows)]
    {
        win::hide(&dir);
        win::hide(&root.join("autorun.inf"));
    }
    if !exe.is_file() {
        return Err(format!(
            "PC Always can't find its files.\n\nCopy everything from the PC Always \
             download to the USB stick, including the {} folder.",
            APP_DIR
        ));
    }
    std::process::Command::new(&exe)
        .args(std::env::args_os().skip(1))
        .current_dir(&dir)
        .spawn()
        .map(|_| ())
        .map_err(|e| format!("PC Always couldn't start.\n\n{}", e))
}

fn main() {
    let result = match root() {
        Some(r) => start(&r),
        None => Err("PC Always couldn't find where it is running from.".to_owned()),
    };
    if let Err(msg) = result {
        #[cfg(windows)]
        win::error(&msg);
        #[cfg(not(windows))]
        eprintln!("{}", msg);
    }
}
