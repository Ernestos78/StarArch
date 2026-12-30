// SPDX-License-Identifier: GPL-2.0-only
//! List of open apps: tap to switch, or close.

use std::cell::RefCell;
use std::rc::Rc;

use slint::{ModelRc, SharedString, VecModel};
use stararch_shell::{apply_background, background, toplevels::Toplevels};

slint::slint! {
    export { RecentsWindow } from "../../ui/recents.slint";
}

const HIDDEN: [&str; 2] = ["stararch-shell", "stararch-recents"];

/// Show the other apps; returns their positions in the window list.
fn show(ui: &RecentsWindow, top: &Toplevels) -> Vec<usize> {
    let (index, names): (Vec<usize>, Vec<SharedString>) = top
        .list
        .windows
        .iter()
        .enumerate()
        .filter(|(_, w)| !HIDDEN.contains(&w.app_id.as_str()))
        .map(|(i, w)| {
            let name = if w.title.is_empty() {
                &w.app_id
            } else {
                &w.title
            };
            (i, SharedString::from(name.as_str()))
        })
        .unzip();
    ui.set_names(ModelRc::new(VecModel::from(names)));
    index
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let top = Rc::new(RefCell::new(Toplevels::connect()?));
    let ui = RecentsWindow::new()?;
    slint::set_xdg_app_id("stararch-recents")?;
    apply_background!(ui, &background::saved());
    let shown = Rc::new(RefCell::new(show(&ui, &top.borrow())));

    let (t, s) = (top.clone(), shown.clone());
    ui.on_open(move |i| {
        if let Some(&window) = s.borrow().get(i as usize) {
            t.borrow().activate(window);
            let _ = slint::quit_event_loop();
        }
    });
    let weak = ui.as_weak();
    ui.on_close_app(move |i| {
        let Some(ui) = weak.upgrade() else { return };
        let Some(window) = shown.borrow().get(i as usize).copied() else {
            return;
        };
        let mut top = top.borrow_mut();
        top.close(window);
        let _ = top.sync();
        *shown.borrow_mut() = show(&ui, &top);
    });
    ui.run()?;
    Ok(())
}
