// Mock kinect-bridge: emits fake skeleton JSON frames so we can validate
// the Tauri+Svelte pipeline without OpenNI2/NiTE2 installed.
// Drop-in replacement for the real C++ sidecar.

use std::io::Write;
use std::thread;
use std::time::{Duration, Instant};

fn main() {
    let stdout = std::io::stdout();
    let mut out = stdout.lock();
    eprintln!("mock-bridge ready");

    let start = Instant::now();
    let w = 640.0_f32;
    let h = 480.0_f32;
    let frame_dur = Duration::from_millis(33); // ~30 FPS

    loop {
        let t_ms = start.elapsed().as_millis() as i64;
        let t = (t_ms as f32) / 1000.0;

        // Two fake "users" wandering around for SLS-style multi-figure feel
        let mut users_json = String::new();
        users_json.push('[');
        for (i, phase) in [0.0_f32, 2.1].iter().enumerate() {
            if i > 0 { users_json.push(','); }
            let cx = w * 0.5 + (t + phase).sin() * w * 0.25;
            let sway = (t * 1.7 + phase).sin() * 18.0;
            let bob = (t * 2.5 + phase).cos() * 8.0;

            // Joint helper
            let j = |name: &str, dx: f32, dy: f32, conf: f32| {
                let x = cx + dx + sway * 0.2;
                let y = h * 0.5 + dy + bob;
                format!("\"{}\":[{:.1},{:.1},{:.1},{:.3}]", name, x, y, 2000.0 - dy, conf)
            };

            let joints = vec![
                j("head",            0.0, -150.0, 0.95),
                j("neck",            0.0, -110.0, 0.95),
                j("torso",           0.0,  -20.0, 0.92),
                j("left_shoulder",  -45.0, -100.0, 0.9),
                j("right_shoulder",  45.0, -100.0, 0.9),
                j("left_elbow",     -65.0 + sway,  -40.0, 0.85),
                j("right_elbow",     65.0 - sway,  -40.0, 0.85),
                j("left_hand",      -75.0 + sway*1.5, 20.0 + bob, 0.7),
                j("right_hand",      75.0 - sway*1.5, 20.0 + bob, 0.7),
                j("left_hip",       -25.0,  20.0, 0.9),
                j("right_hip",       25.0,  20.0, 0.9),
                j("left_knee",      -28.0,  90.0, 0.85),
                j("right_knee",      28.0,  90.0, 0.85),
                j("left_foot",      -30.0, 160.0, 0.75),
                j("right_foot",      30.0, 160.0, 0.75),
            ];

            users_json.push_str(&format!(
                "{{\"id\":{},\"joints\":{{{}}}}}",
                i + 1,
                joints.join(",")
            ));
        }
        users_json.push(']');

        let line = format!(
            "{{\"t\":{},\"width\":{},\"height\":{},\"users\":{}}}\n",
            t_ms, w as i32, h as i32, users_json
        );
        if out.write_all(line.as_bytes()).is_err() { break; }
        if out.flush().is_err() { break; }
        thread::sleep(frame_dur);
    }
}
