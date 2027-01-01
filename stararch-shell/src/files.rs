// SPDX-License-Identifier: GPL-3.0-only
//! File manager operations. Nothing here overwrites, and symlinks are never followed.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone)]
pub struct Entry {
    pub name: String,
    pub path: PathBuf,
    pub is_dir: bool,
    pub size: u64,
}

/// Folders first, then by name. Hidden files are left out.
pub fn list(dir: &Path) -> io::Result<Vec<Entry>> {
    let mut out: Vec<Entry> = fs::read_dir(dir)?
        .flatten()
        .filter_map(|e| {
            let name = e.file_name().to_string_lossy().into_owned();
            let meta = fs::metadata(e.path()).or_else(|_| e.metadata()).ok()?;
            (!name.starts_with('.')).then(|| Entry {
                name,
                path: e.path(),
                is_dir: meta.is_dir(),
                size: meta.len(),
            })
        })
        .collect();
    out.sort_by_key(|e| (!e.is_dir, e.name.to_lowercase()));
    Ok(out)
}

pub fn human_size(bytes: u64) -> String {
    match bytes {
        0..1024 => format!("{bytes} B"),
        1024..1_048_576 => format!("{} KB", bytes / 1024),
        1_048_576..1_073_741_824 => format!("{:.1} MB", bytes as f64 / 1_048_576.0),
        _ => format!("{:.1} GB", bytes as f64 / 1_073_741_824.0),
    }
}

pub fn is_image(path: &Path) -> bool {
    path.extension()
        .and_then(|x| x.to_str())
        .is_some_and(|x| ["png", "jpg", "jpeg", "svg"].contains(&x.to_lowercase().as_str()))
}

/// A plain file name: no path separators, not `.` or `..`.
fn valid_name(name: &str) -> io::Result<&str> {
    let name = name.trim();
    if name.is_empty() || name == "." || name == ".." || name.contains('/') {
        return Err(io::Error::from(io::ErrorKind::InvalidInput));
    }
    Ok(name)
}

pub fn new_folder(dir: &Path, name: &str) -> io::Result<()> {
    fs::create_dir(dir.join(valid_name(name)?))
}

pub fn rename(path: &Path, name: &str) -> io::Result<()> {
    let to = path.with_file_name(valid_name(name)?);
    if fs::symlink_metadata(&to).is_ok() {
        return Err(io::Error::from(io::ErrorKind::AlreadyExists));
    }
    fs::rename(path, to)
}

pub fn delete(path: &Path) -> io::Result<()> {
    if fs::symlink_metadata(path)?.is_dir() {
        fs::remove_dir_all(path)
    } else {
        fs::remove_file(path)
    }
}

fn copy_tree(from: &Path, to: &Path) -> io::Result<()> {
    let kind = fs::symlink_metadata(from)?.file_type();
    if kind.is_symlink() {
        std::os::unix::fs::symlink(fs::read_link(from)?, to)
    } else if kind.is_dir() {
        fs::create_dir(to)?;
        for entry in fs::read_dir(from)? {
            let entry = entry?;
            copy_tree(&entry.path(), &to.join(entry.file_name()))?;
        }
        Ok(())
    } else if kind.is_file() {
        let mut src = fs::File::open(from)?;
        let mut dst = fs::File::create_new(to)?;
        io::copy(&mut src, &mut dst).map(drop)
    } else {
        Err(io::Error::other("special file"))
    }
}

/// Copy or move `from` into the folder `dir`.
pub fn paste(from: &Path, dir: &Path, cut: bool) -> io::Result<()> {
    let name = from
        .file_name()
        .ok_or_else(|| io::Error::other("no name"))?;
    let to = dir.join(name);
    if fs::symlink_metadata(&to).is_ok() {
        return Err(io::Error::from(io::ErrorKind::AlreadyExists));
    }
    if dir.canonicalize()?.starts_with(from.canonicalize()?) {
        return Err(io::Error::other("folder into itself"));
    }
    if cut && fs::rename(from, &to).is_ok() {
        return Ok(());
    }
    // The original is removed only after the whole copy succeeded.
    copy_tree(from, &to)?;
    if cut {
        delete(from)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn paste_and_delete_are_safe() {
        let root = std::env::temp_dir().join(format!("stararch-files-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(root.join("a/sub")).unwrap();
        fs::create_dir_all(root.join("b")).unwrap();
        fs::write(root.join("a/sub/f"), "x").unwrap();
        paste(&root.join("a"), &root.join("b"), false).unwrap();
        assert!(root.join("b/a/sub/f").exists() && root.join("a/sub/f").exists());
        assert!(
            paste(&root.join("a"), &root.join("b"), true).is_err(),
            "no overwrite"
        );
        assert!(
            paste(&root.join("a"), &root.join("a/sub"), false).is_err(),
            "into itself"
        );
        std::os::unix::fs::symlink(root.join("a"), root.join("link")).unwrap();
        delete(&root.join("link")).unwrap();
        assert!(root.join("a/sub/f").exists(), "link target kept");
        new_folder(&root, "nou").unwrap();
        assert!(new_folder(&root, "../x").is_err());
        assert!(rename(&root.join("nou"), "b").is_err(), "no overwrite");
        rename(&root.join("nou"), "alt").unwrap();
        assert!(root.join("alt").is_dir());
        fs::remove_dir_all(root).unwrap();
    }
}
