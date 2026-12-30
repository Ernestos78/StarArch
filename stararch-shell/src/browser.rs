// SPDX-License-Identifier: GPL-2.0-only
//! Connects the file manager and the background choice to the UI.

use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;

use slint::{ComponentHandle, ModelRc, VecModel};

use crate::{files, FileItem, MainWindow};

struct State {
    dir: PathBuf,
    entries: Vec<files::Entry>,
    clipboard: Option<(PathBuf, bool)>,
}

fn home() -> PathBuf {
    std::env::var_os("HOME").map_or_else(|| "/".into(), PathBuf::from)
}

fn config() -> PathBuf {
    home().join(".config/stararch-shell.background")
}

fn show(ui: &MainWindow, state: &mut State, message: &str) {
    let (entries, error) = match files::list(&state.dir) {
        Ok(e) => (e, ""),
        Err(_) => (Vec::new(), "Nu pot deschide dosarul"),
    };
    state.entries = entries;
    let items: Vec<FileItem> = state
        .entries
        .iter()
        .map(|e| FileItem {
            name: e.name.as_str().into(),
            detail: if e.is_dir {
                "Dosar".into()
            } else {
                files::human_size(e.size).into()
            },
            is_dir: e.is_dir,
            is_image: !e.is_dir && files::is_image(&e.path),
        })
        .collect();
    ui.set_files(ModelRc::new(VecModel::from(items)));
    ui.set_path(state.dir.to_string_lossy().as_ref().into());
    ui.set_can_paste(state.clipboard.is_some());
    ui.set_message(if message.is_empty() { error } else { message }.into());
}

/// `value` is a preset number or the path of a picture.
fn apply_background(ui: &MainWindow, value: &str) -> bool {
    if let Ok(index) = value.parse::<i32>() {
        ui.set_background_index(index.clamp(0, 3));
    } else if let Ok(picture) = slint::Image::load_from_path(value.as_ref()) {
        ui.set_picture(picture);
        ui.set_background_index(-1);
    } else {
        return false;
    }
    true
}

fn save_background(value: &str) {
    let path = config();
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    if let Err(e) = std::fs::write(path, value) {
        eprintln!("cannot save background: {e}");
    }
}

pub fn connect(ui: &MainWindow) {
    if let Ok(saved) = std::fs::read_to_string(config()) {
        apply_background(ui, saved.trim());
    }
    let state = Rc::new(RefCell::new(State {
        dir: home(),
        entries: Vec::new(),
        clipboard: None,
    }));
    show(ui, &mut state.borrow_mut(), "");

    macro_rules! on {
        ($setter:ident, |$ui:ident, $s:ident $(, $arg:ident)*| $body:block) => {{
            let weak = ui.as_weak();
            let state = state.clone();
            ui.$setter(move |$($arg),*| {
                let Some($ui) = weak.upgrade() else { return };
                let $s = &mut *state.borrow_mut();
                $body
            });
        }};
    }
    let at = |s: &State, i: i32| s.entries.get(i as usize).cloned();

    on!(on_open_file, |ui, s, i| {
        let Some(entry) = at(s, i) else { return };
        if entry.is_dir {
            s.dir = entry.path;
            show(&ui, s, "");
        } else {
            // The path is passed as an argument, never through a shell.
            match std::process::Command::new("xdg-open")
                .arg(&entry.path)
                .spawn()
            {
                Ok(mut child) => {
                    std::thread::spawn(move || child.wait());
                }
                Err(_) => show(&ui, s, "Nu pot deschide fișierul"),
            }
        }
    });
    on!(on_up, |ui, s| {
        s.dir.pop();
        show(&ui, s, "");
    });
    on!(on_copy_file, |ui, s, i, cut| {
        s.clipboard = at(s, i).map(|e| (e.path, cut));
        show(&ui, s, "Mergi în dosarul dorit și apasă Lipește");
    });
    on!(on_paste, |ui, s| {
        let Some((from, cut)) = s.clipboard.clone() else {
            return;
        };
        // Runs on the UI thread: large copies freeze the screen until done.
        let message = match files::paste(&from, &s.dir, cut) {
            Ok(()) => {
                s.clipboard = None;
                "Gata"
            }
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {
                "Există deja un fișier cu acest nume"
            }
            Err(_) => "Nu am putut lipi",
        };
        show(&ui, s, message);
    });
    on!(on_delete_file, |ui, s, i| {
        let Some(entry) = at(s, i) else { return };
        let message = if files::delete(&entry.path).is_ok() {
            "Șters"
        } else {
            "Nu am putut șterge"
        };
        show(&ui, s, message);
    });
    on!(on_wallpaper, |ui, s, i| {
        let Some(entry) = at(s, i) else { return };
        let path = entry.path.to_string_lossy().into_owned();
        if apply_background(&ui, &path) {
            save_background(&path);
            show(&ui, s, "Fundal schimbat");
        } else {
            show(&ui, s, "Nu pot citi imaginea");
        }
    });
    let weak = ui.as_weak();
    ui.on_pick_background(move |i| {
        if let Some(ui) = weak.upgrade() {
            apply_background(&ui, &i.to_string());
            save_background(&i.to_string());
        }
    });
}
