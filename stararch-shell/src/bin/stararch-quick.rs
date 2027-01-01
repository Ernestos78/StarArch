// SPDX-License-Identifier: GPL-3.0-only
//! Quick settings, opened from the top bar.

use stararch_shell::{apply_background, background, system};

slint::slint! {
    export { QuickWindow } from "../../ui/quick.slint";
}

fn main() -> Result<(), slint::PlatformError> {
    let ui = QuickWindow::new()?;
    // Needs the backend that new() selects; applied when the window is shown.
    slint::set_xdg_app_id("stararch-quick")?;
    apply_background!(ui, &background::saved());
    ui.set_brightness(system::brightness().unwrap_or(-1));
    // The rest needs other programs: load it without delaying the window.
    let weak = ui.as_weak();
    std::thread::spawn(move || {
        let volume = system::volume().unwrap_or(-1);
        let wifi = system::wifi().on;
        let bt = system::bluetooth_on();
        let _ = weak.upgrade_in_event_loop(move |ui| {
            ui.set_volume(volume);
            ui.set_wifi_on(wifi);
            ui.set_bt_present(bt.is_some());
            ui.set_bt_on(bt == Some(true));
        });
    });

    let weak = ui.as_weak();
    ui.on_set_brightness(move |percent| {
        system::set_brightness(percent);
        if let Some(ui) = weak.upgrade() {
            ui.set_brightness(percent);
        }
    });
    let weak = ui.as_weak();
    ui.on_set_volume(move |percent| {
        system::set_volume(percent);
        if let Some(ui) = weak.upgrade() {
            ui.set_volume(percent);
        }
    });
    let weak = ui.as_weak();
    ui.on_toggle_wifi(move || {
        if let Some(ui) = weak.upgrade() {
            let on = !ui.get_wifi_on();
            system::set_wifi(on);
            ui.set_wifi_on(on);
        }
    });
    let weak = ui.as_weak();
    ui.on_toggle_bluetooth(move || {
        if let Some(ui) = weak.upgrade() {
            let on = !ui.get_bt_on();
            if system::set_bluetooth(on) {
                ui.set_bt_on(on);
            }
        }
    });
    ui.on_open_settings(|| {
        if std::process::Command::new("stararch-settings")
            .spawn()
            .is_ok()
        {
            let _ = slint::quit_event_loop();
        }
    });
    ui.run()
}
