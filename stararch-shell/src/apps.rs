// SPDX-License-Identifier: GPL-2.0-only
//! Installed applications, read from freedesktop `.desktop` files.

use std::collections::BTreeMap;
use std::path::PathBuf;

#[derive(Debug, Clone, PartialEq)]
pub struct App {
    pub name: String,
    pub exec: String,
    /// Icon name or absolute path from the `Icon` key.
    pub icon: String,
}

/// Parse one `.desktop` file. `None` when it should not appear on the home screen.
pub fn parse(text: &str) -> Option<App> {
    let (mut name, mut exec, mut kind, mut icon) = (None, None, None, String::new());
    let mut in_entry = false;
    for line in text.lines().map(str::trim) {
        if line.starts_with('[') {
            in_entry = line == "[Desktop Entry]";
            continue;
        }
        if !in_entry {
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        match (key.trim(), value.trim()) {
            ("Name", v) => name = Some(v.to_string()),
            ("Exec", v) => exec = Some(strip_field_codes(v)),
            ("Icon", v) => icon = v.to_string(),
            ("Type", v) => kind = Some(v.to_string()),
            // Terminal apps need a terminal wrapper, which the shell does not have yet.
            ("NoDisplay" | "Hidden" | "Terminal", "true") => return None,
            _ => {}
        }
    }
    if kind.as_deref() != Some("Application") {
        return None;
    }
    Some(App {
        name: name?,
        exec: exec.filter(|e| !e.is_empty())?,
        icon,
    })
}

/// Drop `%f`, `%U` and friends; `%%` is a literal percent.
fn strip_field_codes(exec: &str) -> String {
    let mut out = String::new();
    let mut chars = exec.chars();
    while let Some(c) = chars.next() {
        if c != '%' {
            out.push(c);
        } else if chars.next() == Some('%') {
            out.push('%');
        }
    }
    out.trim().to_string()
}

fn dirs() -> Vec<PathBuf> {
    let mut v = vec![
        PathBuf::from("/usr/share/applications"),
        PathBuf::from("/usr/local/share/applications"),
    ];
    if let Some(home) = std::env::var_os("HOME") {
        v.push(PathBuf::from(home).join(".local/share/applications"));
    }
    v
}

/// All visible apps sorted by name. A user file overrides a system file.
pub fn installed() -> Vec<App> {
    let mut by_file = BTreeMap::new();
    for dir in dirs() {
        let Ok(entries) = std::fs::read_dir(dir) else {
            continue;
        };
        for path in entries.flatten().map(|e| e.path()) {
            if path.extension().is_none_or(|x| x != "desktop") {
                continue;
            }
            if let (Some(file), Ok(text)) = (path.file_name(), std::fs::read_to_string(&path)) {
                by_file.insert(file.to_owned(), parse(&text));
            }
        }
    }
    let mut apps: Vec<App> = by_file.into_values().flatten().collect();
    apps.sort_by_key(|a| a.name.to_lowercase());
    apps
}

/// Find the image for an icon name in the usual theme folders.
pub fn icon_path(icon: &str) -> Option<PathBuf> {
    if icon.is_empty() {
        return None;
    }
    if icon.starts_with('/') {
        return Some(PathBuf::from(icon)).filter(|p| p.is_file());
    }
    let sizes = ["scalable", "256x256", "128x128", "96x96", "64x64", "48x48"];
    let themed = ["hicolor", "Adwaita"].iter().flat_map(|theme| {
        sizes.iter().flat_map(move |size| {
            ["svg", "png"]
                .iter()
                .map(move |ext| format!("/usr/share/icons/{theme}/{size}/apps/{icon}.{ext}"))
        })
    });
    themed
        .chain(
            ["svg", "png"]
                .iter()
                .map(|ext| format!("/usr/share/pixmaps/{icon}.{ext}")),
        )
        .map(PathBuf::from)
        .find(|p| p.is_file())
}

/// Start an app without blocking the UI, and reap it when it exits.
pub fn launch(app: &App) {
    match std::process::Command::new("sh")
        .arg("-c")
        .arg(&app.exec)
        .spawn()
    {
        Ok(mut child) => {
            std::thread::spawn(move || child.wait());
        }
        Err(e) => eprintln!("cannot start {}: {e}", app.name),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_an_application() {
        let a = parse("[Desktop Entry]\nType=Application\nName=Files\nExec=nautilus --new-window %U\n[Desktop Action x]\nName=Other\n").unwrap();
        assert_eq!(
            a,
            App {
                name: "Files".into(),
                exec: "nautilus --new-window".into(),
                icon: String::new()
            }
        );
    }

    #[test]
    fn hides_entries_that_should_not_show() {
        for extra in ["NoDisplay=true", "Hidden=true", "Terminal=true"] {
            assert!(parse(&format!(
                "[Desktop Entry]\nType=Application\nName=A\nExec=a\n{extra}\n"
            ))
            .is_none());
        }
        assert!(parse("[Desktop Entry]\nType=Link\nName=A\nExec=a\n").is_none());
    }

    #[test]
    fn keeps_literal_percent() {
        assert_eq!(strip_field_codes("echo 50%% %f"), "echo 50%");
    }
}
