// SPDX-License-Identifier: GPL-3.0-only
//! StarArch home screen: status bar, clock and the installed apps.

use std::cell::{Cell, RefCell};
use std::rc::Rc;
use std::time::Duration;

use chrono::{DateTime, Datelike, Local};
use slint::{ModelRc, VecModel};
use stararch_shell::{apply_background, apps, background, system};

slint::slint! {
    export { HomeWindow, AppItem } from "../../ui/home.slint";
}

fn main() -> Result<(), slint::PlatformError> {
    let ui = HomeWindow::new()?;
    // Needs the backend that new() selects; applied when the window is shown.
    slint::set_xdg_app_id("stararch-shell")?;

    let installed = Rc::new(apps::installed());
    let items: Vec<AppItem> = installed
        .iter()
        .map(|a| {
            let icon = apps::icon_path(&a.icon).and_then(|p| slint::Image::load_from_path(&p).ok());
            let first = a.name.chars().take(1).flat_map(char::to_uppercase);
            AppItem {
                name: a.name.as_str().into(),
                letter: first.collect::<String>().into(),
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

    let ticks = Cell::new(0u32);
    let shown = RefCell::new(String::new());
    let refresh = move |ui: &HomeWindow| {
        let now = Local::now();
        ui.set_time(now.format("%H:%M").to_string().into());
        ui.set_date_label(date_ro(&now).into());
        ui.set_battery(system::battery().map_or(-1, |(level, _)| level));
        let choice = background::saved();
        if *shown.borrow() != choice {
            apply_background!(ui, &choice);
            *shown.borrow_mut() = choice;
        }
        // nmcli is a process start, so ask for Wi-Fi less often than the clock.
        if ticks.get().is_multiple_of(10) {
            // Off the UI thread: NetworkManager can be slow to answer.
            let weak = ui.as_weak();
            std::thread::spawn(move || {
                let signal = system::wifi().signal;
                let _ = weak.upgrade_in_event_loop(move |ui| ui.set_signal(signal));
            });
        }
        ticks.set(ticks.get().wrapping_add(1));
    };
    refresh(&ui);
    let weak = ui.as_weak();
    let timer = slint::Timer::default();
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
