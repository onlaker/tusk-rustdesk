//! Tuskdesk overlay: load locked server/key from `tuskdesk-lock.json` next to the EXE.
//! Values go into OVERWRITE_SETTINGS so the stock UI cannot change them.
//! In-app update checks are already skipped when APP_NAME != "RustDesk".

use hbb_common::{config, log};
use serde_json::Value;
use std::{
    fs,
    path::{Path, PathBuf},
};

pub const TUSKDESK_PRODUCT_VERSION: &str = "0.3.1";
pub const TUSKDESK_UPSTREAM_VERSION: &str = "1.5.4";
pub const TUSKDESK_LOCK_FILE: &str = "tuskdesk-lock.json";

pub fn about_line() -> String {
    format!(
        "Tuskdesk {} - на базе RustDesk {}",
        TUSKDESK_PRODUCT_VERSION, TUSKDESK_UPSTREAM_VERSION
    )
}

fn lock_candidates() -> Vec<PathBuf> {
    let mut out = Vec::new();
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            out.push(dir.join(TUSKDESK_LOCK_FILE));
            #[cfg(target_os = "macos")]
            out.push(dir.join("../Resources").join(TUSKDESK_LOCK_FILE));
        }
    }
    out.push(PathBuf::from(TUSKDESK_LOCK_FILE));
    out
}

fn read_lock_file(path: &Path) -> Option<Value> {
    let raw = fs::read_to_string(path).ok()?;
    serde_json::from_str(&raw).ok()
}

fn set_overwrite(key: &str, value: &str) {
    if value.is_empty() {
        return;
    }
    config::OVERWRITE_SETTINGS
        .write()
        .unwrap()
        .insert(key.to_owned(), value.to_owned());
}

/// Apply locked rendezvous/relay/key. Safe to call more than once.
pub fn load_tuskdesk_lock() {
    *config::APP_NAME.write().unwrap() = "Tuskdesk".to_owned();

    let Some(path) = lock_candidates().into_iter().find(|p| p.is_file()) else {
        log::warn!("Tuskdesk lock file {} not found next to EXE", TUSKDESK_LOCK_FILE);
        return;
    };
    let Some(data) = read_lock_file(&path) else {
        log::error!("Failed to parse {}", path.display());
        return;
    };

    let server = data
        .get("server")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim()
        .to_owned();
    let key = data
        .get("key")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim()
        .to_owned();

    if server.is_empty() || key.is_empty() {
        log::error!("Tuskdesk lock file missing server or key: {}", path.display());
        return;
    }

    set_overwrite("custom-rendezvous-server", &server);
    set_overwrite("relay-server", &server);
    set_overwrite("key", &key);
    // Belt-and-suspenders: hide update check even if APP_NAME were ever reset.
    set_overwrite("enable-check-update", "N");

    log::info!(
        "Tuskdesk lock applied from {} (product {})",
        path.display(),
        TUSKDESK_PRODUCT_VERSION
    );
}
