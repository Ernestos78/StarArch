// SPDX-License-Identifier: GPL-2.0-only

//! StarArch shell.
//! Step 1 draws the always-on top bar and nothing else.

use std::path::Path;
use std::time::Duration;

use chrono::Local;

slint::slint! {
    import { TopBar } from "ui/topbar.slint";

    export component MainWindow inherits Window {
        title: "StarArch";
        // Native panel of the Galaxy S9+ (SM-G965F). The bar stays pinned to the top.
        preferred-width: 1440px;
        preferred-height: 2960px;
        background: #050807;

        in-out property <string> time: "--:--";
        in-out property <string> date-label: "";
        in-out property <int> battery: -1;
        in-out property <bool> wifi-on: false;
        in-out property <int> signal-bars: 0;
        in-out property <int> brightness: 0;

        VerticalLayout {
            TopBar {
                time: root.time;
                date: root.date-label;
                battery: root.battery;
                wifi-on: root.wifi-on;
                signal-bars: root.signal-bars;
                brightness: root.brightness;
            }
            // Empty body until the lock screen (step 2). Flat color, no blur.
            Rectangle {
                vertical-stretch: 1;
                background: #050807;
            }
        }
    }
}

fn main() -> Result<(), slint::PlatformError> {
    let ui = MainWindow::new()?;
    refresh(&ui);

    let weak = ui.as_weak();
    let timer = slint::Timer::default();
    // One tick a second is enough for a clock and lets the GPU sleep between frames.
    timer.start(slint::TimerMode::Repeated, Duration::from_secs(1), move || {
        if let Some(ui) = weak.upgrade() {
            refresh(&ui);
        }
    });

    ui.run()
}

/// Clock plus the two sysfs values the bar can show today.
/// Wi-Fi and signal stay idle until step 4 wires NetworkManager.
fn refresh(ui: &MainWindow) {
    let now = Local::now();
    ui.set_time(now.format("%H:%M").to_string().into());
    ui.set_date_label(now.format("%a %d %b").to_string().into());
    ui.set_battery(read_i32("/sys/class/power_supply/battery/capacity").unwrap_or(-1));
    ui.set_brightness(read_brightness_percent().unwrap_or(0));
    ui.set_wifi_on(false);
    ui.set_signal_bars(0);
}

fn read_i32(path: impl AsRef<Path>) -> Option<i32> {
    let text = std::fs::read_to_string(path).ok()?;
    text.trim().parse().ok()
}

/// Percent from the first backlight device, if the node exists.
fn read_brightness_percent() -> Option<i32> {
    let dir = std::fs::read_dir("/sys/class/backlight").ok()?;
    for entry in dir.flatten() {
        let base = entry.path();
        let Some(now) = read_i32(base.join("brightness")) else {
            continue;
        };
        let Some(max) = read_i32(base.join("max_brightness")) else {
            continue;
        };
        if max <= 0 {
            continue;
        }
        return Some(((now as i64 * 100) / max as i64).clamp(0, 100) as i32);
    }
    None
}
