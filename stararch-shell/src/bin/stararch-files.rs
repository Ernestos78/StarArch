// SPDX-License-Identifier: GPL-3.0-only
//! StarArch file manager.

use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;

use slint::{ComponentHandle, ModelRc, VecModel};
use stararch_shell::{apply_background, background, files, home};

slint::slint! {
    export { FilesWindow, FileItem } from "../../ui/files.slint";
}

struct State {
    dir: PathBuf,
    entries: Vec<files::Entry>,
    clipboard: Option<(PathBuf, bool)>,
}

fn show(ui: &FilesWindow, state: &mut State, message: &str) {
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

fn main() -> Result<(), slint::PlatformError> {
    let ui = FilesWindow::new()?;
    // Needs the backend that new() selects; applied when the window is shown.
    slint::set_xdg_app_id("stararch-files")?;
    apply_background!(ui, &background::saved());
    connect(&ui);
    ui.run()
}

fn connect(ui: &FilesWindow) {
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
    on!(on_refresh_list, |ui, s| {
        let message = ui.get_message();
        show(&ui, s, &message);
    });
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
    on!(on_open_sd, |ui, s| {
        match stararch_shell::system::mount_sd() {
            Some(dir) => {
                s.dir = dir;
                show(&ui, s, "");
            }
            None => show(&ui, s, "Nu găsesc un card microSD"),
        }
    });
    on!(on_create_folder, |ui, s, name| {
        let ok = files::new_folder(&s.dir, &name).is_ok();
        show(
            &ui,
            s,
            if ok {
                "Dosar creat"
            } else {
                "Nu am putut crea dosarul"
            },
        );
    });
    on!(on_rename_file, |ui, s, i, name| {
        let Some(entry) = at(s, i) else { return };
        let ok = files::rename(&entry.path, &name).is_ok();
        show(
            &ui,
            s,
            if ok {
                "Redenumit"
            } else {
                "Nu am putut redenumi"
            },
        );
    });
    on!(on_paste, |ui, s| {
        let Some((from, cut)) = s.clipboard.take() else {
            return;
        };
        let to = s.dir.clone();
        show(&ui, s, "Se copiază…");
        // Large copies run beside the UI; the list refreshes when the user moves.
        let weak = ui.as_weak();
        std::thread::spawn(move || {
            let message = match files::paste(&from, &to, cut) {
                Ok(()) => "Gata",
                Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {
                    "Există deja un fișier cu acest nume"
                }
                Err(_) => "Nu am putut lipi",
            };
            let _ = weak.upgrade_in_event_loop(move |ui| {
                ui.set_message(message.into());
                ui.invoke_refresh_list();
            });
        });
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
        if background::load(&path).is_some() {
            background::save(&path);
            apply_background!(ui, &path);
            show(&ui, s, "Fundal schimbat");
        } else {
            show(&ui, s, "Nu pot citi imaginea");
        }
    });
}
