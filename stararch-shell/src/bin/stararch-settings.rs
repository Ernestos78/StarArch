// SPDX-License-Identifier: GPL-3.0-only
//! StarArch settings app.

use std::time::Duration;

use stararch_shell::{apply_background, background, system};

slint::slint! {
    export { SettingsWindow } from "../../ui/settings.slint";
}

/// Read the system state on a thread so the window never freezes.
fn refresh(ui: &SettingsWindow) {
    let weak = ui.as_weak();
    std::thread::spawn(move || {
        let (level, state) = system::battery().unwrap_or((-1, "Necunoscut"));
        let brightness = system::brightness();
        let volume = system::volume().unwrap_or(-1);
        let bt = system::bluetooth_on();
        let wifi = system::wifi();
        let _ = weak.upgrade_in_event_loop(move |ui| {
            ui.set_battery(level);
            ui.set_battery_state(state.into());
            if let Some(b) = brightness {
                ui.set_brightness(b);
            }
            ui.set_volume(volume);
            ui.set_bt_present(bt.is_some());
            ui.set_bt_on(bt == Some(true));
            ui.set_wifi_on(wifi.on);
            ui.set_network(wifi.network.into());
        });
    });
}

fn main() -> Result<(), slint::PlatformError> {
    let ui = SettingsWindow::new()?;
    // Needs the backend that new() selects; applied when the window is shown.
    slint::set_xdg_app_id("stararch-settings")?;
    apply_background!(ui, &background::saved());

    let weak = ui.as_weak();
    ui.on_set_brightness(move |percent| {
        system::set_brightness(percent);
        if let Some(ui) = weak.upgrade() {
            ui.set_brightness(percent);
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
    ui.on_pick_background(move |i| {
        if let Some(ui) = weak.upgrade() {
            background::save(&i.to_string());
            apply_background!(ui, &i.to_string());
        }
    });

    let weak = ui.as_weak();
    ui.on_scan(move || {
        let weak = weak.clone();
        if let Some(ui) = weak.upgrade() {
            ui.set_wifi_message("Se caută…".into());
        }
        std::thread::spawn(move || {
            let found = system::networks();
            let _ = weak.upgrade_in_event_loop(move |ui| {
                ui.set_wifi_message(
                    if found.is_empty() {
                        "Nicio rețea găsită"
                    } else {
                        ""
                    }
                    .into(),
                );
                let items: Vec<slint::SharedString> =
                    found.iter().map(|n| n.as_str().into()).collect();
                ui.set_networks(slint::ModelRc::new(slint::VecModel::from(items)));
            });
        });
    });
    let weak = ui.as_weak();
    ui.on_connect(
        move |ssid: slint::SharedString, password: slint::SharedString| {
            let weak = weak.clone();
            if let Some(ui) = weak.upgrade() {
                ui.set_wifi_message("Se conectează…".into());
            }
            std::thread::spawn(move || {
                let ok = system::connect(&ssid, &password);
                let _ = weak.upgrade_in_event_loop(move |ui| {
                    ui.set_wifi_message(
                        if ok {
                            "Conectat"
                        } else {
                            "Nu m-am putut conecta"
                        }
                        .into(),
                    );
                    refresh(&ui);
                });
            });
        },
    );

    let weak = ui.as_weak();
    ui.on_set_volume(move |percent| {
        system::set_volume(percent);
        if let Some(ui) = weak.upgrade() {
            ui.set_volume(percent);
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
    let found = std::sync::Arc::new(std::sync::Mutex::new(Vec::<(String, String)>::new()));
    let (weak, list) = (ui.as_weak(), found.clone());
    ui.on_scan_bluetooth(move || {
        let (weak, list) = (weak.clone(), list.clone());
        if let Some(ui) = weak.upgrade() {
            ui.set_bt_message("Se caută…".into());
        }
        std::thread::spawn(move || {
            let devices = system::bluetooth_devices();
            let _ = weak.upgrade_in_event_loop(move |ui| {
                let names: Vec<slint::SharedString> =
                    devices.iter().map(|(_, n)| n.as_str().into()).collect();
                ui.set_bt_message(
                    if names.is_empty() {
                        "Niciun dispozitiv"
                    } else {
                        ""
                    }
                    .into(),
                );
                ui.set_bt_devices(slint::ModelRc::new(slint::VecModel::from(names)));
                if let Ok(mut l) = list.lock() {
                    *l = devices;
                }
            });
        });
    });
    let weak = ui.as_weak();
    ui.on_connect_bluetooth(move |i| {
        let Some(address) = found
            .lock()
            .ok()
            .and_then(|l| l.get(i as usize).map(|d| d.0.clone()))
        else {
            return;
        };
        let weak = weak.clone();
        if let Some(ui) = weak.upgrade() {
            ui.set_bt_message("Se conectează…".into());
        }
        std::thread::spawn(move || {
            let ok = system::bluetooth_connect(&address);
            let _ = weak.upgrade_in_event_loop(move |ui| {
                ui.set_bt_message(
                    if ok {
                        "Conectat"
                    } else {
                        "Nu m-am putut conecta"
                    }
                    .into(),
                );
            });
        });
    });

    ui.set_timeout(system::idle_seconds() as i32);
    let weak = ui.as_weak();
    ui.on_pick_timeout(move |seconds| {
        system::set_idle_seconds(seconds.max(0) as u32);
        if let Some(ui) = weak.upgrade() {
            ui.set_timeout(seconds);
        }
    });
    ui.on_power(system::power);
    let [name, kernel, memory, storage] = system::about();
    ui.set_system_name(name.into());
    ui.set_kernel(kernel.into());
    ui.set_memory(memory.into());
    ui.set_storage(storage.into());

    refresh(&ui);
    let weak = ui.as_weak();
    let timer = slint::Timer::default();
    timer.start(
        slint::TimerMode::Repeated,
        Duration::from_secs(5),
        move || {
            if let Some(ui) = weak.upgrade() {
                refresh(&ui);
            }
        },
    );
    ui.run()
}
