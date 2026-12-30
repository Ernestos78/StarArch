// SPDX-License-Identifier: GPL-2.0-only
//! Battery, brightness and Wi-Fi, through sysfs, logind and NetworkManager.

use std::path::{Path, PathBuf};
use std::process::Command;

fn read(path: impl AsRef<Path>) -> Option<String> {
    Some(std::fs::read_to_string(path).ok()?.trim().to_string())
}

fn read_i32(path: impl AsRef<Path>) -> Option<i32> {
    read(path)?.parse().ok()
}

/// Capacity and state of the first supply of type "Battery".
pub fn battery() -> Option<(i32, &'static str)> {
    for entry in std::fs::read_dir("/sys/class/power_supply").ok()?.flatten() {
        let base = entry.path();
        if read(base.join("type")).as_deref() != Some("Battery") {
            continue;
        }
        let state = match read(base.join("status")).as_deref() {
            Some("Charging") => "Se încarcă",
            Some("Discharging") => "Pe baterie",
            Some("Full") => "Încărcată",
            Some("Not charging") => "Nu se încarcă",
            _ => "Necunoscut",
        };
        return Some((read_i32(base.join("capacity"))?, state));
    }
    None
}

fn backlight() -> Option<(PathBuf, i32)> {
    let base = std::fs::read_dir("/sys/class/backlight")
        .ok()?
        .flatten()
        .next()?
        .path();
    let max = read_i32(base.join("max_brightness")).filter(|m| *m > 0)?;
    Some((base, max))
}

pub fn brightness() -> Option<i32> {
    let (base, max) = backlight()?;
    let now = read_i32(base.join("brightness"))?;
    Some((now as i64 * 100 / max as i64).clamp(0, 100) as i32)
}

/// Ask logind to set the level, so the shell does not need root.
pub fn set_brightness(percent: i32) {
    let Some((base, max)) = backlight() else {
        return;
    };
    let Some(name) = base.file_name().and_then(|n| n.to_str()) else {
        return;
    };
    let raw = (max as i64 * percent.clamp(5, 100) as i64 / 100).to_string();
    run(Command::new("busctl").args([
        "call",
        "org.freedesktop.login1",
        "/org/freedesktop/login1/session/auto",
        "org.freedesktop.login1.Session",
        "SetBrightness",
        "ssu",
        "backlight",
        name,
        &raw,
    ]));
}

fn run(cmd: &mut Command) {
    if let Ok(mut child) = cmd.spawn() {
        std::thread::spawn(move || child.wait());
    }
}

#[derive(Default)]
pub struct Wifi {
    pub on: bool,
    pub network: String,
    pub signal: i32,
}

fn nmcli(args: &[&str]) -> String {
    Command::new("nmcli")
        .args(args)
        .env("LC_ALL", "C.UTF-8")
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).into_owned())
        .unwrap_or_default()
}

pub fn wifi() -> Wifi {
    let on = nmcli(&["radio", "wifi"]).trim() == "enabled";
    let list = nmcli(&[
        "-t",
        "-f",
        "ACTIVE,SIGNAL,SSID",
        "dev",
        "wifi",
        "list",
        "--rescan",
        "no",
    ]);
    let (signal, network) = active(&list).unwrap_or_default();
    Wifi {
        on,
        network,
        signal,
    }
}

/// Signal and name of the connected network in `nmcli -t` output.
fn active(list: &str) -> Option<(i32, String)> {
    let line = list.lines().find_map(|l| l.strip_prefix("yes:"))?;
    let (signal, ssid) = line.split_once(':')?;
    Some((signal.parse().ok()?, ssid.replace("\\:", ":")))
}

pub fn set_wifi(on: bool) {
    run(Command::new("nmcli").args(["radio", "wifi", if on { "on" } else { "off" }]));
}

/// Visible network names, strongest first, each once.
pub fn networks() -> Vec<String> {
    names(&nmcli(&["-t", "-f", "SSID", "dev", "wifi", "list"]))
}

fn names(list: &str) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for name in list.lines().map(|l| l.replace("\\:", ":")) {
        if !name.is_empty() && !out.contains(&name) {
            out.push(name);
        }
    }
    out
}

/// Connect, giving the password on stdin so it never appears in the process list.
/// An empty password reuses a saved connection or joins an open network.
pub fn connect(ssid: &str, password: &str) -> bool {
    use std::io::Write;
    let mut cmd = Command::new("nmcli");
    cmd.args(["--wait", "20"]);
    if !password.is_empty() {
        cmd.arg("--ask");
    }
    let Ok(mut child) = cmd
        .args(["device", "wifi", "connect", ssid])
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::null())
        .spawn()
    else {
        return false;
    };
    if let Some(mut stdin) = child.stdin.take() {
        let _ = writeln!(stdin, "{password}");
    }
    child.wait().is_ok_and(|s| s.success())
}

#[cfg(test)]
mod tests {
    #[test]
    fn lists_each_network_once() {
        assert_eq!(super::names("A\nHome\\:5G\n\nA\n"), ["A", "Home:5G"]);
    }

    #[test]
    fn finds_the_connected_network() {
        let list = "no:40:Other\nyes:72:Home\\:5G\n";
        assert_eq!(super::active(list), Some((72, "Home:5G".to_string())));
        assert_eq!(super::active("no:40:Other\n"), None);
    }
}
