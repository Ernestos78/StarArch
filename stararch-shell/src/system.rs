// SPDX-License-Identifier: GPL-3.0-only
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
    run(bounded("busctl").args([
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

/// A command that is killed if it hangs, for example when its daemon is not running.
fn bounded(program: &str) -> Command {
    let seconds = match program {
        "wpctl" | "busctl" => "4",
        _ => "30",
    };
    let mut cmd = Command::new("timeout");
    cmd.args(["-k", "1", seconds, program]);
    cmd
}

fn run(cmd: &mut Command) {
    if let Ok(mut child) = cmd.spawn() {
        std::thread::spawn(move || child.wait());
    }
}

fn idle_file() -> PathBuf {
    crate::home().join(".config/stararch/idle")
}

/// Seconds without input before the screen goes off; 0 means never.
pub fn idle_seconds() -> u32 {
    read(idle_file()).and_then(|v| v.parse().ok()).unwrap_or(60)
}

/// Save the timeout and restart `stararch-power`, which the session starts again.
pub fn set_idle_seconds(seconds: u32) {
    let file = idle_file();
    if let Some(dir) = file.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    if std::fs::write(file, seconds.to_string()).is_ok() {
        run(Command::new("pkill").args(["-x", "stararch-power"]));
    }
}

/// Reboot or power off through logind.
pub fn power(off: bool) {
    run(Command::new("systemctl").arg(if off { "poweroff" } else { "reboot" }));
}

/// System name, kernel, memory and free space, for the About section.
pub fn about() -> [String; 4] {
    let name = read("/etc/os-release")
        .and_then(|t| {
            t.lines().find_map(|l| {
                Some(
                    l.strip_prefix("PRETTY_NAME=")?
                        .trim_matches('"')
                        .to_string(),
                )
            })
        })
        .unwrap_or_default();
    let kernel = read("/proc/sys/kernel/osrelease").unwrap_or_default();
    let memory = read("/proc/meminfo")
        .and_then(|t| gigabytes(&t))
        .unwrap_or_default();
    let free = output("df", &["-h", "--output=avail", "/"])
        .and_then(|t| Some(t.lines().nth(1)?.trim().to_string()))
        .unwrap_or_default();
    [name, kernel, memory, free]
}

fn gigabytes(meminfo: &str) -> Option<String> {
    let kb: f64 = meminfo
        .lines()
        .find_map(|l| l.strip_prefix("MemTotal:"))?
        .split_whitespace()
        .next()?
        .parse()
        .ok()?;
    Some(format!("{:.1} GB", kb / 1024.0 / 1024.0))
}

#[derive(Default)]
pub struct Wifi {
    pub on: bool,
    pub network: String,
    pub signal: i32,
}

fn nmcli(args: &[&str]) -> String {
    bounded("nmcli")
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
    run(bounded("nmcli").args(["radio", "wifi", if on { "on" } else { "off" }]));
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
    let mut cmd = bounded("nmcli");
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

fn output(program: &str, args: &[&str]) -> Option<String> {
    let o = bounded(program)
        .args(args)
        .env("LC_ALL", "C.UTF-8")
        .output()
        .ok()?;
    o.status
        .success()
        .then(|| String::from_utf8_lossy(&o.stdout).into_owned())
}

/// Volume in percent from PipeWire, `None` when there is no sound output.
pub fn volume() -> Option<i32> {
    parse_volume(&output("wpctl", &["get-volume", "@DEFAULT_AUDIO_SINK@"])?)
}

fn parse_volume(text: &str) -> Option<i32> {
    let v: f32 = text.split_whitespace().nth(1)?.parse().ok()?;
    Some((v * 100.0).round().clamp(0.0, 100.0) as i32)
}

pub fn set_volume(percent: i32) {
    let v = format!("{}%", percent.clamp(0, 100));
    run(bounded("wpctl").args(["set-volume", "@DEFAULT_AUDIO_SINK@", &v]));
}

/// `None` when there is no Bluetooth controller.
pub fn bluetooth_on() -> Option<bool> {
    let show = output("bluetoothctl", &["--timeout", "3", "show"])?;
    show.contains("Powered:")
        .then(|| show.contains("Powered: yes"))
}

pub fn set_bluetooth(on: bool) -> bool {
    output("bluetoothctl", &["power", if on { "on" } else { "off" }]).is_some()
}

/// Scan for a few seconds, then return `(address, name)` of known devices. Blocks.
pub fn bluetooth_devices() -> Vec<(String, String)> {
    let _ = output("bluetoothctl", &["--timeout", "8", "scan", "on"]);
    parse_devices(&output("bluetoothctl", &["devices"]).unwrap_or_default())
}

fn parse_devices(text: &str) -> Vec<(String, String)> {
    text.lines()
        .filter_map(|l| l.strip_prefix("Device ")?.split_once(' '))
        .map(|(a, n)| (a.to_string(), n.to_string()))
        .collect()
}

/// Pair without a PIN, trust and connect. Devices that need a PIN will fail. Blocks.
pub fn bluetooth_connect(address: &str) -> bool {
    let _ = output(
        "bluetoothctl",
        &[
            "--agent",
            "NoInputNoOutput",
            "--timeout",
            "20",
            "pair",
            address,
        ],
    );
    let _ = output("bluetoothctl", &["trust", address]);
    output("bluetoothctl", &["--timeout", "20", "connect", address]).is_some()
}

/// Mount the first microSD partition and return where it is. Blocks.
pub fn mount_sd() -> Option<PathBuf> {
    let device = ["/dev/mmcblk0p1", "/dev/mmcblk0"]
        .into_iter()
        .find(|d| Path::new(d).exists())?;
    // Already mounted?
    let mounts = std::fs::read_to_string("/proc/mounts").ok()?;
    if let Some(dir) = mount_point(&mounts, device) {
        return Some(dir);
    }
    output(
        "udisksctl",
        &["mount", "--no-user-interaction", "-b", device],
    )?;
    mount_point(&std::fs::read_to_string("/proc/mounts").ok()?, device)
}

fn mount_point(mounts: &str, device: &str) -> Option<PathBuf> {
    mounts.lines().find_map(|l| {
        let mut f = l.split(' ');
        (f.next()? == device).then(|| f.next().map(|d| PathBuf::from(d.replace("\\040", " "))))?
    })
}

#[cfg(test)]
mod tests {
    #[test]
    fn parses_tool_output() {
        assert_eq!(super::parse_volume("Volume: 0.45 [MUTED]\n"), Some(45));
        assert_eq!(
            super::parse_devices("Device AA:BB My Buds\nnoise\n"),
            [("AA:BB".into(), "My Buds".into())]
        );
        let m = "/dev/mmcblk0p1 /run/media/u/MY\\040SD vfat rw 0 0\n";
        assert_eq!(
            super::mount_point(m, "/dev/mmcblk0p1"),
            Some("/run/media/u/MY SD".into())
        );
    }

    #[test]
    fn reads_total_memory() {
        assert_eq!(
            super::gigabytes("MemTotal:  6291456 kB\n"),
            Some("6.0 GB".into())
        );
    }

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
