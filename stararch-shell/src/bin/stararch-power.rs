// SPDX-License-Identifier: GPL-3.0-only
//! Power button and idle timeout turn the screen off and on.
//! logind is told to ignore the key (see install.sh), so it never powers off.

use std::io::Read;
use std::sync::{Arc, Mutex};

use wayland_client::{
    delegate_noop,
    globals::{registry_queue_init, GlobalListContents},
    protocol::{wl_output::WlOutput, wl_registry, wl_seat::WlSeat},
    Connection, Dispatch, QueueHandle,
};
use wayland_protocols::ext::idle_notify::v1::client::{
    ext_idle_notification_v1::{self as idle, ExtIdleNotificationV1},
    ext_idle_notifier_v1::ExtIdleNotifierV1,
};
use wayland_protocols_wlr::output_power_management::v1::client::{
    zwlr_output_power_manager_v1::ZwlrOutputPowerManagerV1,
    zwlr_output_power_v1::{self as power, ZwlrOutputPowerV1},
};

const KEY_POWER: u16 = 116;

#[derive(Default)]
struct Screen {
    outputs: Vec<ZwlrOutputPowerV1>,
    off: bool,
    /// Off because of inactivity, so activity turns it back on.
    idle: bool,
}

impl Screen {
    fn set(&mut self, off: bool) {
        self.off = off;
        let mode = if off {
            power::Mode::Off
        } else {
            power::Mode::On
        };
        for output in &self.outputs {
            output.set_mode(mode);
        }
    }
}

struct State(Arc<Mutex<Screen>>);

/// True for the press (not release or repeat) of the power key.
fn is_power_press(event: &[u8; 24]) -> bool {
    // struct input_event on 64-bit: timeval (16 bytes), type, code, value.
    u16::from_ne_bytes([event[16], event[17]]) == 1
        && u16::from_ne_bytes([event[18], event[19]]) == KEY_POWER
        && i32::from_ne_bytes([event[20], event[21], event[22], event[23]]) == 1
}

fn watch_keys(conn: &Connection, screen: &Arc<Mutex<Screen>>) {
    let dir = std::env::var("STARARCH_INPUT_DIR").unwrap_or_else(|_| "/dev/input".into());
    for entry in std::fs::read_dir(dir).into_iter().flatten().flatten() {
        if !entry.file_name().to_string_lossy().starts_with("event") {
            continue;
        }
        let (conn, screen) = (conn.clone(), screen.clone());
        std::thread::spawn(move || {
            let Ok(mut file) = std::fs::File::open(entry.path()) else {
                return;
            };
            let mut event = [0; 24];
            while file.read_exact(&mut event).is_ok() {
                if !is_power_press(&event) {
                    continue;
                }
                if let Ok(mut s) = screen.lock() {
                    s.idle = false;
                    let off = !s.off;
                    s.set(off);
                }
                let _ = conn.flush();
            }
        });
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let conn = Connection::connect_to_env()?;
    let (globals, mut queue) = registry_queue_init::<State>(&conn)?;
    let qh = queue.handle();
    let manager: ZwlrOutputPowerManagerV1 = globals.bind(&qh, 1..=1, ())?;
    let notifier: ExtIdleNotifierV1 = globals.bind(&qh, 1..=1, ())?;
    let seat: WlSeat = globals.bind(&qh, 1..=1, ())?;

    let screen = Arc::new(Mutex::new(Screen::default()));
    for global in globals.contents().clone_list() {
        if global.interface == "wl_output" {
            let output: WlOutput = globals.registry().bind(global.name, 1, &qh, ());
            let control = manager.get_output_power(&output, &qh, ());
            if let Ok(mut s) = screen.lock() {
                s.outputs.push(control);
            }
        }
    }
    // Seconds without input before the screen goes off; 0 disables.
    let seconds: u32 = std::env::var("STARARCH_IDLE_SECS")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or_else(stararch_shell::system::idle_seconds);
    if seconds > 0 {
        notifier.get_idle_notification(seconds.saturating_mul(1000), &seat, &qh, ());
    }
    // If a previous run died with the screen off, bring it back.
    if let Ok(mut s) = screen.lock() {
        s.set(false);
    }
    watch_keys(&conn, &screen);
    let mut state = State(screen);
    loop {
        queue.blocking_dispatch(&mut state)?;
    }
}

impl Dispatch<ExtIdleNotificationV1, ()> for State {
    fn event(
        state: &mut Self,
        _: &ExtIdleNotificationV1,
        event: idle::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        let Ok(mut s) = state.0.lock() else {
            return;
        };
        match event {
            idle::Event::Idled if !s.off => {
                s.idle = true;
                s.set(true);
            }
            idle::Event::Resumed if s.idle => {
                s.idle = false;
                s.set(false);
            }
            _ => {}
        }
    }
}

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for State {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

delegate_noop!(State: ignore WlOutput);
delegate_noop!(State: ignore WlSeat);
delegate_noop!(State: ignore ZwlrOutputPowerManagerV1);
delegate_noop!(State: ignore ZwlrOutputPowerV1);
delegate_noop!(State: ExtIdleNotifierV1);

#[cfg(test)]
mod tests {
    #[test]
    fn only_a_power_press_counts() {
        let mut e = [0u8; 24];
        e[16..18].copy_from_slice(&1u16.to_ne_bytes());
        e[18..20].copy_from_slice(&116u16.to_ne_bytes());
        e[20..24].copy_from_slice(&1i32.to_ne_bytes());
        assert!(super::is_power_press(&e));
        e[20..24].copy_from_slice(&0i32.to_ne_bytes());
        assert!(!super::is_power_press(&e), "release");
    }
}
