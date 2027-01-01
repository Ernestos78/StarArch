// SPDX-License-Identifier: GPL-3.0-only
//! Code shared by the StarArch shell and its apps.

pub mod apps;
pub mod background;
pub mod files;
pub mod system;
pub mod toplevels;

pub fn home() -> std::path::PathBuf {
    std::env::var_os("HOME").map_or_else(|| "/".into(), std::path::PathBuf::from)
}

/// Put a background choice on any window that has the two background properties.
#[macro_export]
macro_rules! apply_background {
    ($ui:expr, $value:expr) => {
        if let Some((index, picture)) = $crate::background::load($value) {
            $ui.set_picture(picture);
            $ui.set_background_index(index);
        }
    };
}
