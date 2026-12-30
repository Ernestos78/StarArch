// SPDX-License-Identifier: GPL-2.0-only
//! StarArch settings app.

use std::time::Duration;

use stararch_shell::{apply_background, background, system};

slint::slint! {
    export { SettingsWindow } from "../../ui/settings.slint";
}

fn refresh(ui: &SettingsWindow) {
    let (level, state) = system::battery().unwrap_or((-1, "Necunoscut"));
    ui.set_battery(level);
    ui.set_battery_state(state.into());
    if let Some(b) = system::brightness() {
        ui.set_brightness(b);
    }
    let wifi = system::wifi();
    ui.set_wifi_on(wifi.on);
    ui.set_network(wifi.network.into());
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
