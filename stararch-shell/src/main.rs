// SPDX-License-Identifier: GPL-2.0-only

//! StarArch shell: home screen with installed apps, and settings.

mod apps;
mod browser;
mod files;
mod system;

use std::cell::Cell;
use std::rc::Rc;
use std::time::Duration;

use chrono::{DateTime, Datelike, Local};
use slint::{ModelRc, VecModel};

slint::slint! {
    export { MainWindow, AppItem, FileItem } from "ui/main.slint";
}

fn main() -> Result<(), slint::PlatformError> {
    let ui = MainWindow::new()?;

    let installed = Rc::new(apps::installed());
    let items: Vec<AppItem> = installed
        .iter()
        .map(|a| {
            let icon = apps::icon_path(&a.icon).and_then(|p| slint::Image::load_from_path(&p).ok());
            AppItem {
                name: a.name.as_str().into(),
                letter: a
                    .name
                    .chars()
                    .take(1)
                    .flat_map(char::to_uppercase)
                    .collect::<String>()
                    .into(),
                has_icon: icon.is_some(),
                icon: icon.unwrap_or_default(),
            }
        })
        .collect();
    ui.set_apps(ModelRc::new(VecModel::from(items)));
    ui.on_launch(move |i| {
        if let Some(app) = installed.get(i as usize) {
            apps::launch(app);
        }
    });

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

    browser::connect(&ui);

    let ticks = Cell::new(0u32);
    refresh(&ui, true);
    let weak = ui.as_weak();
    let timer = slint::Timer::default();
    timer.start(
        slint::TimerMode::Repeated,
        Duration::from_secs(1),
        move || {
            ticks.set(ticks.get().wrapping_add(1));
            if let Some(ui) = weak.upgrade() {
                // nmcli is a process start, so ask for Wi-Fi less often than the clock.
                refresh(&ui, ticks.get().is_multiple_of(10));
            }
        },
    );

    ui.run()
}

fn refresh(ui: &MainWindow, with_wifi: bool) {
    let now = Local::now();
    ui.set_time(now.format("%H:%M").to_string().into());
    ui.set_date_label(date_ro(&now).into());
    let (level, state) = system::battery().unwrap_or((-1, "Necunoscut"));
    ui.set_battery(level);
    ui.set_battery_state(state.into());
    if let Some(b) = system::brightness() {
        ui.set_brightness(b);
    }
    if with_wifi {
        let wifi = system::wifi();
        ui.set_wifi_on(wifi.on);
        ui.set_network(wifi.network.into());
        ui.set_signal(wifi.signal);
    }
}

/// "Miercuri, 30 decembrie"
fn date_ro(now: &DateTime<Local>) -> String {
    const DAYS: [&str; 7] = [
        "Luni",
        "Marți",
        "Miercuri",
        "Joi",
        "Vineri",
        "Sâmbătă",
        "Duminică",
    ];
    const MONTHS: [&str; 12] = [
        "ianuarie",
        "februarie",
        "martie",
        "aprilie",
        "mai",
        "iunie",
        "iulie",
        "august",
        "septembrie",
        "octombrie",
        "noiembrie",
        "decembrie",
    ];
    let day = DAYS[now.weekday().num_days_from_monday() as usize];
    format!("{day}, {} {}", now.day(), MONTHS[now.month0() as usize])
}
