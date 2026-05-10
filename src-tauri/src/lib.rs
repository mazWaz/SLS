use std::sync::Mutex;
use tauri::{AppHandle, Emitter, Manager, State};
use tauri_plugin_shell::process::{CommandChild, CommandEvent};
use tauri_plugin_shell::ShellExt;

#[derive(Default)]
struct BridgeState {
    child: Mutex<Option<CommandChild>>,
    mode: Mutex<String>,
}

fn spawn_bridge(app: &AppHandle, mode: &str) -> Result<CommandChild, String> {
    let exe_dir = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|p| p.to_path_buf()))
        .ok_or_else(|| "could not resolve exe dir".to_string())?;

    let mut cmd = app
        .shell()
        .sidecar("kinect-bridge")
        .map_err(|e| e.to_string())?
        .current_dir(&exe_dir);

    if mode == "ir" {
        cmd = cmd.args(["--mode=ir"]);
    }

    let (mut rx, child) = cmd.spawn().map_err(|e| e.to_string())?;

    let app_handle = app.clone();
    tauri::async_runtime::spawn(async move {
        while let Some(event) = rx.recv().await {
            match event {
                CommandEvent::Stdout(line) => {
                    let s = String::from_utf8_lossy(&line);
                    match serde_json::from_str::<serde_json::Value>(&s) {
                        Ok(json) => {
                            let _ = app_handle.emit("kinect-frame", json);
                        }
                        Err(e) => {
                            eprintln!("[kinect-bridge] JSON parse fail ({}b): {}", s.len(), e)
                        }
                    }
                }
                CommandEvent::Stderr(line) => {
                    eprintln!("[kinect-bridge] {}", String::from_utf8_lossy(&line));
                }
                CommandEvent::Terminated(payload) => {
                    eprintln!("[kinect-bridge] terminated: {:?}", payload);
                    break;
                }
                _ => {}
            }
        }
    });

    Ok(child)
}

#[tauri::command]
async fn start_kinect_bridge(
    app: AppHandle,
    state: State<'_, BridgeState>,
) -> Result<(), String> {
    {
        let lock = state.child.lock().unwrap();
        if lock.is_some() {
            return Ok(());
        }
    }
    let child = spawn_bridge(&app, "skeleton")?;
    *state.child.lock().unwrap() = Some(child);
    *state.mode.lock().unwrap() = "skeleton".to_string();
    Ok(())
}

#[tauri::command]
async fn set_bridge_mode(
    app: AppHandle,
    state: State<'_, BridgeState>,
    mode: String,
) -> Result<(), String> {
    let want = if mode == "ir" { "ir" } else { "skeleton" };
    {
        let cur = state.mode.lock().unwrap();
        if *cur == want {
            return Ok(());
        }
    }
    if let Some(mut child) = state.child.lock().unwrap().take() {
        // Graceful shutdown: write to stdin so the sidecar's stdin watcher
        // sees EOF / data, sets g_running=false, and runs OpenNI::shutdown
        // to release the Kinect device promptly.
        let _ = child.write(b"q\n");
        std::thread::sleep(std::time::Duration::from_millis(200));
        let _ = child.kill();
    }
    // Brief settling time for USB device to be re-acquirable
    std::thread::sleep(std::time::Duration::from_millis(300));
    let child = spawn_bridge(&app, want)?;
    *state.child.lock().unwrap() = Some(child);
    *state.mode.lock().unwrap() = want.to_string();
    Ok(())
}

#[tauri::command]
fn save_capture(ext: String, bytes: Vec<u8>) -> Result<String, String> {
    use std::fs;
    use std::io::Write;

    let base = dirs::video_dir()
        .or_else(dirs::picture_dir)
        .or_else(dirs::home_dir)
        .ok_or("no user dir")?
        .join("SLS-Captures");
    fs::create_dir_all(&base).map_err(|e| e.to_string())?;

    let stamp = chrono::Local::now().format("%Y%m%d-%H%M%S");
    let kind = if ext == "webm" || ext == "mp4" { "video" } else { "shot" };
    let path = base.join(format!("sls-{}-{}.{}", kind, stamp, ext));

    let mut f = fs::File::create(&path).map_err(|e| e.to_string())?;
    f.write_all(&bytes).map_err(|e| e.to_string())?;
    Ok(path.to_string_lossy().to_string())
}

#[tauri::command]
fn stop_kinect_bridge(state: State<'_, BridgeState>) -> Result<(), String> {
    if let Some(child) = state.child.lock().unwrap().take() {
        child.kill().map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tracing_subscriber::fmt::init();

    tauri::Builder::default()
        .plugin(tauri_plugin_shell::init())
        .manage(BridgeState::default())
        .invoke_handler(tauri::generate_handler![
            start_kinect_bridge,
            stop_kinect_bridge,
            set_bridge_mode,
            save_capture
        ])
        .setup(|app| {
            #[cfg(debug_assertions)]
            if let Some(window) = app.get_webview_window("main") {
                window.open_devtools();
            }
            let _ = app;
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
