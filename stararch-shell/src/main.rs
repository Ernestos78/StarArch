// SPDX-License-Identifier: GPL-2.0-only

//! StarArch shell.
//! Step 2: top bar and a home screen that launches installed apps.

mod apps;

use std::path::Path;
use std::rc::Rc;
use std::time::Duration;

use chrono::Local;
use slint::{ModelRc, SharedString, VecModel};

slint::slint! {
    import { TopBar } from "ui/topbar.slint";
    import { Launcher } from "ui/launcher.slint";

    export component MainWindow inherits Window {
        title: "StarArch";
        // Logical size: the 1440x2960 panel at scale 2. Phoc resizes a fullscreen window anyway.
        preferred-width: 720px;
        preferred-height: 1480px;
        background: #050807;

        in-out property <string> time: "--:--";
        in-out property <string> date-label: "";
        in-out property <int> battery: -1;
        in-out property <bool> wifi-on: false;
        in-out property <int> signal-bars: 0;
        in-out property <int> brightness: 0;

        in property <[string]> app-names;
        in property <[string]> app-letters;
        callback launch(int);

        VerticalLayout {
            TopBar {
                time: root.time;
                date: root.date-label;
                battery: root.battery;
                wifi-on: root.wifi-on;
                signal-bars: root.signal-bars;
                brightness: root.brightness;
            }
            Launcher {
                vertical-stretch: 1;
                names: root.app-names;
                letters: root.app-letters;
                launch(i) => { root.launch(i); }
            }
        }
    }
}

fn model(items: impl Iterator<Item = String>) -> ModelRc<SharedString> {
    ModelRc::new(VecModel::from(
        items.map(SharedString::from).collect::<Vec<_>>(),
    ))
}

fn main() -> Result<(), slint::PlatformError> {
    let ui = MainWindow::new()?;
    refresh(&ui);

    let installed = Rc::new(apps::installed());
    ui.set_app_names(model(installed.iter().map(|a| a.name.clone())));
    ui.set_app_letters(model(installed.iter().map(|a| {
        a.name
            .chars()
            .take(1)
            .flat_map(char::to_uppercase)
            .collect()
    })));
    ui.on_launch(move |i| {
        if let Some(app) = installed.get(i as usize) {
            apps::launch(app);
        }
    });

    let weak = ui.as_weak();
    let timer = slint::Timer::default();
    // One tick a second is enough for a clock and lets the GPU sleep between frames.
    timer.start(
        slint::TimerMode::Repeated,
        Duration::from_secs(1),
        move || {
            if let Some(ui) = weak.upgrade() {
                refresh(&ui);
            }
        },
    );

    ui.run()
}

/// Clock plus the two sysfs values the bar can show today.
/// Wi-Fi and signal stay idle until step 4 wires NetworkManager.
fn refresh(ui: &MainWindow) {
    let now = Local::now();
    ui.set_time(now.format("%H:%M").to_string().into());
    ui.set_date_label(now.format("%a %d %b").to_string().into());
    ui.set_battery(read_battery().unwrap_or(-1));
    ui.set_brightness(read_brightness_percent().unwrap_or(0));
    ui.set_wifi_on(false);
    ui.set_signal_bars(0);
}

fn read_i32(path: impl AsRef<Path>) -> Option<i32> {
    let text = std::fs::read_to_string(path).ok()?;
    text.trim().parse().ok()
}

/// Capacity of the first supply whose type is "Battery"; its name varies by driver.
fn read_battery() -> Option<i32> {
    for entry in std::fs::read_dir("/sys/class/power_supply").ok()?.flatten() {
        let base = entry.path();
        if std::fs::read_to_string(base.join("type")).is_ok_and(|t| t.trim() == "Battery") {
            if let Some(v) = read_i32(base.join("capacity")) {
                return Some(v);
            }
        }
    }
    None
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
