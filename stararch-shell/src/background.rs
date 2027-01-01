// SPDX-License-Identifier: GPL-3.0-only
//! The background choice shared by all StarArch apps: a preset number or a picture path.

use std::path::Path;

fn config() -> std::path::PathBuf {
    crate::home().join(".config/stararch-shell.background")
}

pub fn saved() -> String {
    std::fs::read_to_string(config()).map_or_else(|_| "0".into(), |s| s.trim().to_string())
}

/// `(preset index, picture)`; index -1 means the picture is used.
pub fn load(value: &str) -> Option<(i32, slint::Image)> {
    if let Ok(index) = value.parse::<i32>() {
        return Some((index.clamp(0, 3), slint::Image::default()));
    }
    Some((-1, slint::Image::load_from_path(Path::new(value)).ok()?))
}

pub fn save(value: &str) {
    let path = config();
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    if let Err(e) = std::fs::write(path, value) {
        eprintln!("cannot save background: {e}");
    }
}
