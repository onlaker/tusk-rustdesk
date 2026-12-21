use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;
use tauri::Manager;

#[derive(Debug, Deserialize)]
struct ProgressFile {
    index: u32,
    total: u32,
    id: String,
    label: String,
    #[serde(default)]
    detail: Option<String>,
}

#[derive(Debug, Deserialize)]
struct ResultFile {
    #[serde(default)]
    id: String,
    #[serde(default)]
    password: String,
    #[serde(default)]
    role: String,
    #[serde(default)]
    written_at_ms: Option<u64>,
}

#[derive(Serialize)]
struct ProgressSnap {
    index: u32,
    total: u32,
    id: String,
    label: String,
    detail: Option<String>,
}

#[derive(Serialize)]
struct ResultSnap {
    id: String,
    password: String,
    role: String,
    mtime_ms: u64,
    len: u64,
    written_at_ms: Option<u64>,
}

#[derive(Serialize)]
struct StatusSnap {
    progress: Option<ProgressSnap>,
    result: Option<ResultSnap>,
}

#[derive(Serialize)]
struct BeginPayload {
    result_mtime_ms: Option<u64>,
    result_len: Option<u64>,
}

fn support_dir() -> PathBuf {
    // Shared with elevated install.ps1. Public avoids LOCALAPPDATA divergence when UAC
    // elevates as a different admin user than the one running the Tauri window.
    PathBuf::from(r"C:\Users\Public\Tuskdesk\ui")
}

fn normalize_token(raw: &str) -> String {
    raw.trim().trim_start_matches('\u{feff}').to_ascii_lowercase()
}

fn read_sidecar_in(dir: &Path, name: &str) -> Option<String> {
    let raw = std::fs::read_to_string(dir.join(name)).ok()?;
    Some(normalize_token(&raw))
}

fn read_sidecar(name: &str) -> Option<String> {
    let mut dirs: Vec<PathBuf> = Vec::new();
    if let Ok(exe) = std::env::current_exe() {
        if let Some(parent) = exe.parent() {
            dirs.push(parent.to_path_buf());
        }
    }
    if let Ok(cwd) = std::env::current_dir() {
        dirs.push(cwd);
    }
    dirs.push(PathBuf::from(r"C:\Users\Public\Tuskdesk"));
    for dir in dirs {
        if let Some(value) = read_sidecar_in(&dir, name) {
            return Some(value);
        }
    }
    None
}

fn arg_value(flag: &str) -> Option<String> {
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        if arg == flag {
            return args.next().map(|v| normalize_token(&v));
        }
        if let Some(value) = arg.strip_prefix(&(flag.to_string() + "=")) {
            return Some(normalize_token(value));
        }
    }
    None
}

fn read_ui_language() -> String {
    match arg_value("--lang")
        .or_else(|| arg_value("-lang"))
        .or_else(|| read_sidecar("tuskdesk-lang.txt"))
        .as_deref()
    {
        Some("en") => "en".to_string(),
        _ => "ru".to_string(),
    }
}

fn read_client_role() -> String {
    match arg_value("--role")
        .or_else(|| arg_value("-role"))
        .or_else(|| read_sidecar("tuskdesk-role.txt"))
        .as_deref()
    {
        Some("engineer") => "engineer".to_string(),
        _ => "customer".to_string(),
    }
}

fn is_en() -> bool {
    read_ui_language() == "en"
}

fn msg_exe_path() -> &'static str {
    if is_en() {
        "Could not resolve the program path."
    } else {
        "Не удалось определить путь к программе."
    }
}

fn msg_exe_dir() -> &'static str {
    if is_en() {
        "Could not resolve the program folder."
    } else {
        "Не удалось определить папку программы."
    }
}

fn msg_installer_missing() -> &'static str {
    if is_en() {
        "Tusk-Support.exe was not found. Place it next to this program or under client\\dist and try again."
    } else {
        "Не найден установщик Tusk-Support.exe. Положите его рядом с этой программой или в папку client\\dist и повторите."
    }
}

fn msg_admin_cancelled() -> &'static str {
    if is_en() {
        "Administrator approval was cancelled. Install did not start."
    } else {
        "Запрос администратора отменён. Установка не началась."
    }
}

fn msg_launch_failed() -> &'static str {
    if is_en() {
        "Could not start the installer. Try again."
    } else {
        "Не удалось запустить установщик. Повторите запуск."
    }
}

fn msg_progress_clear() -> &'static str {
    if is_en() {
        "Could not clear the previous install progress. Close progress.json and try again."
    } else {
        "Не удалось очистить прошлый ход установки. Закройте файл progress.json и повторите."
    }
}

fn msg_begin_interrupted() -> &'static str {
    if is_en() {
        "Starting install was interrupted. Try again."
    } else {
        "Запуск установки прервался. Повторите."
    }
}

fn msg_clipboard_open() -> &'static str {
    if is_en() {
        "Could not open the clipboard. Select the ID and password manually."
    } else {
        "Не удалось открыть буфер обмена. Выделите ID и пароль вручную."
    }
}

fn msg_clipboard_copy() -> &'static str {
    if is_en() {
        "Could not copy text. Select the ID and password manually."
    } else {
        "Не удалось скопировать текст. Выделите ID и пароль вручную."
    }
}

fn mtime_ms(path: &Path) -> Option<u64> {
    let modified = std::fs::metadata(path).ok()?.modified().ok()?;
    Some(modified.duration_since(UNIX_EPOCH).ok()?.as_millis() as u64)
}

fn decode_text(bytes: &[u8]) -> String {
    if bytes.starts_with(&[0xEF, 0xBB, 0xBF]) {
        return String::from_utf8_lossy(&bytes[3..]).into_owned();
    }
    if bytes.starts_with(&[0xFF, 0xFE]) && bytes.len() >= 2 {
        let units: Vec<u16> = bytes[2..]
            .chunks_exact(2)
            .map(|chunk| u16::from_le_bytes([chunk[0], chunk[1]]))
            .collect();
        return String::from_utf16_lossy(&units);
    }
    String::from_utf8_lossy(bytes).into_owned()
}

fn read_json<T: for<'de> Deserialize<'de>>(path: &Path) -> Option<T> {
    let bytes = std::fs::read(path).ok()?;
    if bytes.is_empty() {
        return None;
    }
    serde_json::from_str(&decode_text(&bytes)).ok()
}

fn blank_to_none(value: Option<String>) -> Option<String> {
    value.and_then(|text| {
        let trimmed = text.trim().to_string();
        if trimmed.is_empty() { None } else { Some(trimmed) }
    })
}

fn find_installer() -> Result<PathBuf, String> {
    let exe = std::env::current_exe().map_err(|_| msg_exe_path().to_string())?;
    let dir = exe.parent().ok_or_else(|| msg_exe_dir().to_string())?;
    let sibling = dir.join("Tusk-Support.exe");
    if sibling.is_file() {
        return Ok(sibling);
    }
    let mut cursor = dir;
    for _ in 0..10 {
        let candidate = cursor.join("client").join("dist").join("Tusk-Support.exe");
        if candidate.is_file() {
            return Ok(candidate);
        }
        match cursor.parent() {
            Some(parent) => cursor = parent,
            None => break,
        }
    }
    Err(msg_installer_missing().to_string())
}

fn map_launch_error(err: windows::core::Error) -> String {
    let code = err.code().0;
    // ERROR_CANCELLED is 1223. The HRESULT form is 0x800704C7.
    if code == 1223 || code == 0x8007_04C7u32 as i32 {
        return msg_admin_cancelled().to_string();
    }
    msg_launch_failed().to_string()
}

fn process_is_elevated() -> bool {
    use windows::Win32::Foundation::{CloseHandle, HANDLE};
    use windows::Win32::Security::{
        GetTokenInformation, TokenElevation, TOKEN_ELEVATION, TOKEN_QUERY,
    };
    use windows::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};

    unsafe {
        let mut token = HANDLE::default();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token).is_err() {
            return false;
        }
        let mut elevation = TOKEN_ELEVATION::default();
        let mut returned = 0u32;
        let ok = GetTokenInformation(
            token,
            TokenElevation,
            Some((&mut elevation as *mut TOKEN_ELEVATION).cast()),
            std::mem::size_of::<TOKEN_ELEVATION>() as u32,
            &mut returned,
        );
        let _ = CloseHandle(token);
        ok.is_ok() && elevation.TokenIsElevated != 0
    }
}

fn launch_elevated(path: &Path) -> Result<(), String> {
    use std::os::windows::ffi::OsStrExt;
    use windows::core::PCWSTR;
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::UI::Shell::{
        SEE_MASK_FLAG_NO_UI, SEE_MASK_NOASYNC, SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW,
        ShellExecuteExW,
    };
    use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;

    let wide = |value: &std::ffi::OsStr| -> Vec<u16> {
        value.encode_wide().chain(std::iter::once(0)).collect()
    };
    let file = wide(path.as_os_str());
    // The outer pack already requested requireAdministrator. A second runas
    // would prompt again after the code is entered.
    let verb_name = if process_is_elevated() { "open" } else { "runas" };
    let verb: Vec<u16> = std::ffi::OsStr::new(verb_name)
        .encode_wide()
        .chain(std::iter::once(0))
        .collect();
    let directory = path
        .parent()
        .map(|parent| wide(parent.as_os_str()))
        .unwrap_or_else(|| vec![0]);

    let mut info: SHELLEXECUTEINFOW = unsafe { std::mem::zeroed() };
    info.cbSize = std::mem::size_of::<SHELLEXECUTEINFOW>() as u32;
    info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI;
    info.lpVerb = PCWSTR(verb.as_ptr());
    info.lpFile = PCWSTR(file.as_ptr());
    info.lpDirectory = PCWSTR(directory.as_ptr());
    info.nShow = SW_SHOWNORMAL.0 as i32;

    unsafe {
        ShellExecuteExW(&mut info).map_err(map_launch_error)?;
        if !info.hProcess.is_invalid() {
            let _ = CloseHandle(info.hProcess);
        }
    }
    Ok(())
}

#[tauri::command]
fn get_ui_language() -> String {
    read_ui_language()
}

#[tauri::command]
fn get_client_role() -> String {
    read_client_role()
}

#[tauri::command]
async fn begin_install(code: String) -> Result<BeginPayload, String> {
    tauri::async_runtime::spawn_blocking(move || {
        let code = code.trim().to_ascii_lowercase();
        if !code.is_empty() {
            if code.len() != 128 || !code.chars().all(|c| c.is_ascii_hexdigit()) {
                return Err("activation code must be 128 hex characters".to_string());
            }
            let dir = support_dir();
            std::fs::create_dir_all(&dir).map_err(|_| "activation code path".to_string())?;
            std::fs::write(dir.join("activation.code"), code.as_bytes())
                .map_err(|_| "activation code write".to_string())?;
        }
        let result_mtime_ms = mtime_ms(&support_dir().join("result.json"));
        let progress = support_dir().join("progress.json");
        if progress.exists() {
            std::fs::remove_file(&progress).map_err(|_| msg_progress_clear().to_string())?;
        }
        let result_len = std::fs::metadata(support_dir().join("result.json"))
            .ok()
            .map(|meta| meta.len());
        let installer = find_installer()?;
        launch_elevated(&installer)?;
        Ok(BeginPayload {
            result_mtime_ms,
            result_len,
        })
    })
    .await
    .map_err(|_| msg_begin_interrupted().to_string())?
}

#[tauri::command]
fn poll_status() -> StatusSnap {
    let dir = support_dir();
    let progress = read_json::<ProgressFile>(&dir.join("progress.json")).map(|file| ProgressSnap {
        index: file.index,
        total: file.total,
        id: file.id.trim().to_string(),
        label: file.label.trim().to_string(),
        detail: blank_to_none(file.detail),
    });
    let result_path = dir.join("result.json");
    let result = read_json::<ResultFile>(&result_path).and_then(|file| {
        let id = file.id.trim().to_string();
        let password = file.password.trim().to_string();
        let role = {
            let raw = file.role.trim().to_ascii_lowercase();
            if raw == "engineer" {
                "engineer".to_string()
            } else {
                "customer".to_string()
            }
        };
        let engineer_ok = role == "engineer";
        if !engineer_ok && (id.is_empty() || password.is_empty()) {
            return None;
        }
        Some(ResultSnap {
            id,
            password,
            role,
            mtime_ms: mtime_ms(&result_path).unwrap_or(0),
            len: std::fs::metadata(&result_path).map(|meta| meta.len()).unwrap_or(0),
            written_at_ms: file.written_at_ms,
        })
    });
    StatusSnap { progress, result }
}

#[tauri::command]
fn copy_text(text: String) -> Result<(), String> {
    let mut clipboard = arboard::Clipboard::new().map_err(|_| msg_clipboard_open().to_string())?;
    clipboard
        .set_text(text)
        .map_err(|_| msg_clipboard_copy().to_string())?;
    Ok(())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![
            get_ui_language,
            get_client_role,
            begin_install,
            poll_status,
            copy_text
        ])
        .setup(|app| {
            let title = if read_client_role() == "engineer" {
                if is_en() {
                    "Tuskdesk — Engineer"
                } else {
                    "Tuskdesk — Инженер"
                }
            } else if is_en() {
                "Tuskdesk — Support Access"
            } else {
                "Tuskdesk — Доступ для ТАСК"
            };
            if let Some(window) = app.get_webview_window("main") {
                let _ = window.set_title(title);
            }
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
