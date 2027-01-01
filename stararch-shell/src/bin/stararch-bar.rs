// SPDX-License-Identifier: GPL-3.0-only
//! Bars above apps (wlr-layer-shell). Bottom: close app, home, keyboard.
//! Top: clock and battery; a tap opens quick settings.

use smithay_client_toolkit::{
    compositor::{CompositorHandler, CompositorState},
    delegate_compositor, delegate_layer, delegate_output, delegate_pointer, delegate_registry,
    delegate_seat, delegate_shm, delegate_touch,
    output::{OutputHandler, OutputState},
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    seat::{
        pointer::{PointerEvent, PointerEventKind, PointerHandler},
        touch::TouchHandler,
        Capability, SeatHandler, SeatState,
    },
    shell::{
        wlr_layer::{
            Anchor, Layer, LayerShell, LayerShellHandler, LayerSurface, LayerSurfaceConfigure,
        },
        WaylandSurface,
    },
    shm::{slot::SlotPool, Shm, ShmHandler},
};
use wayland_client::{
    event_created_child,
    globals::registry_queue_init,
    protocol::{wl_callback, wl_output, wl_pointer, wl_seat, wl_shm, wl_surface, wl_touch},
    Connection, Dispatch, Proxy, QueueHandle,
};
use wayland_protocols_wlr::foreign_toplevel::v1::client::{
    zwlr_foreign_toplevel_handle_v1::{self as handle, ZwlrForeignToplevelHandleV1 as Handle},
    zwlr_foreign_toplevel_manager_v1::{self as manager, ZwlrForeignToplevelManagerV1 as Manager},
};

const HEIGHT: u32 = 56;
const SHELL: &str = "stararch-shell";
const TOP: u32 = 36;
const QUICK: &str = "stararch-quick";

/// 5x7 bitmap rows for the few characters the top bar shows.
fn glyph(c: char) -> [u8; 7] {
    match c {
        '0' => [14, 17, 19, 21, 25, 17, 14],
        '1' => [4, 12, 4, 4, 4, 4, 14],
        '2' => [14, 17, 1, 2, 4, 8, 31],
        '3' => [30, 1, 1, 14, 1, 1, 30],
        '4' => [2, 6, 10, 18, 31, 2, 2],
        '5' => [31, 16, 30, 1, 1, 17, 14],
        '6' => [6, 8, 16, 30, 17, 17, 14],
        '7' => [31, 1, 2, 4, 8, 8, 8],
        '8' => [14, 17, 17, 14, 17, 17, 14],
        '9' => [14, 17, 17, 15, 1, 2, 12],
        ':' => [0, 4, 4, 0, 4, 4, 0],
        '%' => [24, 25, 2, 4, 8, 19, 3],
        _ => [0; 7],
    }
}

/// Is this pixel part of `text` drawn with its top left corner at (left, 8)?
fn text_ink(text: &str, left: i32, x: i32, y: i32) -> bool {
    let (dx, dy) = (x - left, y - 8);
    if dx < 0 || !(0..21).contains(&dy) {
        return false;
    }
    let Some(c) = text.chars().nth(dx as usize / 18) else {
        return false;
    };
    let column = dx % 18 / 3;
    column < 5 && glyph(c)[dy as usize / 3] & (16 >> column) != 0
}

fn clock() -> String {
    std::process::Command::new("date")
        .arg("+%H:%M")
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_default()
}

struct Window {
    handle: Handle,
    app_id: String,
    active: bool,
}

struct Bar {
    registry: RegistryState,
    seats: SeatState,
    outputs: OutputState,
    shm: Shm,
    pool: SlotPool,
    layer: LayerSurface,
    top: LayerSurface,
    width: u32,
    top_width: u32,
    touch_top: bool,
    windows: Vec<Window>,
    keyboard: bool,
    /// Compositor time of the last press, in milliseconds.
    pressed: u32,
    touch_x: f64,
    pointer: Option<wl_pointer::WlPointer>,
    touch: Option<wl_touch::WlTouch>,
}

/// Is this pixel part of one of the three symbols?
fn ink(x: i32, y: i32, width: i32) -> bool {
    let mid = HEIGHT as i32 / 2;
    // Home handle in the middle.
    let home = (x - width / 2).abs() <= 90 && (y - mid).abs() <= 4;
    // Cross on the left.
    let (cx, cy) = (x - width / 8, y - mid);
    let close = cx.abs() <= 11 && cy.abs() <= 11 && (cx.abs() - cy.abs()).abs() <= 2;
    // Keyboard outline with keys on the right.
    let (kx, ky) = (x - width * 7 / 8, y - mid);
    let frame = kx.abs() <= 18 && ky.abs() <= 11 && (kx.abs() >= 16 || ky.abs() >= 9);
    let keys = kx.abs() <= 11 && (ky.abs() <= 6) && kx.rem_euclid(7) < 3 && ky.rem_euclid(7) < 3;
    home || close || frame || keys
}

impl Bar {
    fn draw(&mut self) {
        let (w, h) = (self.width as i32, HEIGHT as i32);
        let Ok((buffer, canvas)) = self
            .pool
            .create_buffer(w, h, w * 4, wl_shm::Format::Argb8888)
        else {
            return;
        };
        for (i, pixel) in canvas.chunks_exact_mut(4).enumerate() {
            let on = ink(i as i32 % w, i as i32 / w, w);
            let color: u32 = if on { 0xfff5_f6ff } else { 0xff00_0000 };
            pixel.copy_from_slice(&color.to_le_bytes());
        }
        let surface = self.layer.wl_surface();
        if buffer.attach_to(surface).is_ok() {
            surface.damage_buffer(0, 0, w, h);
            surface.commit();
        }
    }

    fn draw_top(&mut self) {
        let (w, h) = (self.top_width as i32, TOP as i32);
        let time = clock();
        let battery = stararch_shell::system::battery()
            .map(|(level, _)| format!("{level}%"))
            .unwrap_or_default();
        // 44 px keeps the text clear of the rounded screen corners.
        let right = w - 44 - battery.len() as i32 * 18;
        let Ok((buffer, canvas)) = self
            .pool
            .create_buffer(w, h, w * 4, wl_shm::Format::Argb8888)
        else {
            return;
        };
        for (i, pixel) in canvas.chunks_exact_mut(4).enumerate() {
            let (x, y) = (i as i32 % w, i as i32 / w);
            let on = text_ink(&time, 44, x, y) || text_ink(&battery, right, x, y);
            let color: u32 = if on { 0xfff5_f6ff } else { 0xff00_0000 };
            pixel.copy_from_slice(&color.to_le_bytes());
        }
        let surface = self.top.wl_surface();
        if buffer.attach_to(surface).is_ok() {
            surface.damage_buffer(0, 0, w, h);
            surface.commit();
        }
    }

    /// Bring quick settings forward, or start them.
    fn open_quick(&mut self) {
        let seat = self.seats.seats().next();
        if let (Some(w), Some(seat)) = (self.windows.iter().find(|w| w.app_id == QUICK), seat) {
            w.handle.unset_minimized();
            w.handle.activate(&seat);
        } else if let Ok(mut child) = std::process::Command::new(QUICK).spawn() {
            std::thread::spawn(move || child.wait());
        }
    }

    fn tap(&mut self, x: f64, held: u32) {
        let third = f64::from(self.width) / 3.0;
        // Holding the home handle opens the list of open apps.
        if held >= 500 && x >= third && x < third * 2.0 {
            if let Ok(mut child) = std::process::Command::new("stararch-recents").spawn() {
                std::thread::spawn(move || child.wait());
            }
            return;
        }
        if x < third {
            // The home screen itself is never closed.
            for w in self
                .windows
                .iter()
                .filter(|w| w.active && w.app_id != SHELL)
            {
                w.handle.close();
            }
        } else if x < third * 2.0 {
            let seat = self.seats.seats().next();
            for w in &self.windows {
                if w.app_id != SHELL {
                    w.handle.set_minimized();
                } else if let Some(seat) = &seat {
                    w.handle.unset_minimized();
                    w.handle.activate(seat);
                }
            }
        } else {
            self.keyboard = !self.keyboard;
            let visible = if self.keyboard { "true" } else { "false" };
            let call = ["--user", "call", "sm.puri.OSK0", "/sm/puri/OSK0"];
            if let Ok(mut child) = std::process::Command::new("busctl")
                .args(call)
                .args(["sm.puri.OSK0", "SetVisible", "b", visible])
                .spawn()
            {
                std::thread::spawn(move || child.wait());
            }
        }
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let conn = Connection::connect_to_env()?;
    let (globals, mut queue) = registry_queue_init(&conn)?;
    let qh = queue.handle();
    let compositor = CompositorState::bind(&globals, &qh)?;
    let layers = LayerShell::bind(&globals, &qh)?;
    let shm = Shm::bind(&globals, &qh)?;
    let _manager: Manager = globals.bind(&qh, 1..=3, ())?;

    let surface = compositor.create_surface(&qh);
    let layer = layers.create_layer_surface(&qh, surface, Layer::Top, Some("stararch-bar"), None);
    layer.set_anchor(Anchor::BOTTOM | Anchor::LEFT | Anchor::RIGHT);
    layer.set_size(0, HEIGHT);
    layer.set_exclusive_zone(HEIGHT as i32);
    layer.commit();

    let surface = compositor.create_surface(&qh);
    let top = layers.create_layer_surface(&qh, surface, Layer::Top, Some("stararch-top"), None);
    top.set_anchor(Anchor::TOP | Anchor::LEFT | Anchor::RIGHT);
    top.set_size(0, TOP);
    top.set_exclusive_zone(TOP as i32);
    top.commit();

    // A sync request every few seconds wakes the loop to redraw the clock.
    let (waker, handle) = (conn.clone(), qh.clone());
    std::thread::spawn(move || loop {
        std::thread::sleep(std::time::Duration::from_secs(5));
        waker.display().sync(&handle, ());
        if waker.flush().is_err() {
            break;
        }
    });

    let mut bar = Bar {
        registry: RegistryState::new(&globals),
        seats: SeatState::new(&globals, &qh),
        outputs: OutputState::new(&globals, &qh),
        pool: SlotPool::new(720 * HEIGHT as usize * 4, &shm)?,
        shm,
        layer,
        top,
        width: 720,
        top_width: 720,
        touch_top: false,
        windows: Vec::new(),
        keyboard: false,
        pressed: 0,
        touch_x: 0.0,
        pointer: None,
        touch: None,
    };
    loop {
        queue.blocking_dispatch(&mut bar)?;
    }
}

impl LayerShellHandler for Bar {
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &LayerSurface) {
        std::process::exit(0);
    }
    fn configure(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        layer: &LayerSurface,
        configure: LayerSurfaceConfigure,
        _: u32,
    ) {
        if layer.wl_surface() == self.top.wl_surface() {
            if configure.new_size.0 > 0 {
                self.top_width = configure.new_size.0;
            }
            self.draw_top();
            return;
        }
        if configure.new_size.0 > 0 {
            self.width = configure.new_size.0;
        }
        self.draw();
    }
}

impl SeatHandler for Bar {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seats
    }
    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
    fn new_capability(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        seat: wl_seat::WlSeat,
        capability: Capability,
    ) {
        if capability == Capability::Pointer && self.pointer.is_none() {
            self.pointer = self.seats.get_pointer(qh, &seat).ok();
        }
        if capability == Capability::Touch && self.touch.is_none() {
            self.touch = self.seats.get_touch(qh, &seat).ok();
        }
    }
    fn remove_capability(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: wl_seat::WlSeat,
        capability: Capability,
    ) {
        if capability == Capability::Pointer {
            self.pointer = None;
        }
        if capability == Capability::Touch {
            self.touch = None;
        }
    }
    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
}

impl PointerHandler for Bar {
    fn pointer_frame(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_pointer::WlPointer,
        events: &[PointerEvent],
    ) {
        for event in events {
            match event.kind {
                PointerEventKind::Press { time, .. } => self.pressed = time,
                PointerEventKind::Release { .. } if &event.surface == self.top.wl_surface() => {
                    self.open_quick();
                }
                PointerEventKind::Release { time, .. } => {
                    self.tap(event.position.0, time.saturating_sub(self.pressed));
                }
                _ => {}
            }
        }
    }
}

impl TouchHandler for Bar {
    fn down(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_touch::WlTouch,
        _: u32,
        time: u32,
        surface: wl_surface::WlSurface,
        _: i32,
        position: (f64, f64),
    ) {
        self.pressed = time;
        self.touch_x = position.0;
        self.touch_top = &surface == self.top.wl_surface();
    }
    fn up(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_touch::WlTouch,
        _: u32,
        time: u32,
        _: i32,
    ) {
        if self.touch_top {
            self.open_quick();
        } else {
            self.tap(self.touch_x, time.saturating_sub(self.pressed));
        }
    }
    fn motion(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_touch::WlTouch,
        _: u32,
        _: i32,
        _: (f64, f64),
    ) {
    }
    fn shape(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_touch::WlTouch,
        _: i32,
        _: f64,
        _: f64,
    ) {
    }
    fn orientation(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_touch::WlTouch,
        _: i32,
        _: f64,
    ) {
    }
    fn cancel(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_touch::WlTouch) {}
}

impl Dispatch<wl_callback::WlCallback, ()> for Bar {
    fn event(
        bar: &mut Self,
        _: &wl_callback::WlCallback,
        _: wl_callback::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        bar.draw_top();
    }
}

impl Dispatch<Manager, ()> for Bar {
    fn event(
        bar: &mut Self,
        _: &Manager,
        event: manager::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let manager::Event::Toplevel { toplevel } = event {
            bar.windows.push(Window {
                handle: toplevel,
                app_id: String::new(),
                active: false,
            });
        }
    }
    event_created_child!(Bar, Manager, [
        manager::EVT_TOPLEVEL_OPCODE => (Handle, ()),
    ]);
}

impl Dispatch<Handle, ()> for Bar {
    fn event(
        bar: &mut Self,
        proxy: &Handle,
        event: handle::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let handle::Event::Closed = event {
            bar.windows.retain(|w| w.handle.id() != proxy.id());
            proxy.destroy();
            return;
        }
        let Some(window) = bar.windows.iter_mut().find(|w| w.handle.id() == proxy.id()) else {
            return;
        };
        match event {
            handle::Event::AppId { app_id } => window.app_id = app_id,
            handle::Event::State { state } => {
                // An array of native-endian u32 values.
                window.active = state.chunks_exact(4).any(|c| {
                    u32::from_ne_bytes([c[0], c[1], c[2], c[3]]) == handle::State::Activated as u32
                });
            }
            _ => {}
        }
    }
}

impl CompositorHandler for Bar {
    fn scale_factor_changed(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: i32,
    ) {
    }
    fn transform_changed(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: wl_output::Transform,
    ) {
    }
    fn frame(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: u32) {}
    fn surface_enter(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: &wl_output::WlOutput,
    ) {
    }
    fn surface_leave(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: &wl_output::WlOutput,
    ) {
    }
}

impl OutputHandler for Bar {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.outputs
    }
    fn new_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
}

impl ShmHandler for Bar {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

impl ProvidesRegistryState for Bar {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry
    }
    registry_handlers![OutputState, SeatState];
}

delegate_compositor!(Bar);
delegate_output!(Bar);
delegate_seat!(Bar);
delegate_pointer!(Bar);
delegate_touch!(Bar);
delegate_shm!(Bar);
delegate_layer!(Bar);
delegate_registry!(Bar);

#[cfg(test)]
mod tests {
    #[test]
    fn symbols_are_where_the_taps_are() {
        assert!(super::ink(360, 28, 720), "home handle");
        assert!(super::ink(90, 28, 720), "cross");
        assert!(!super::ink(200, 4, 720));
        assert!(super::text_ink("1", 0, 6, 8), "top of the one");
        assert!(!super::text_ink("1", 0, 0, 8));
    }
}
