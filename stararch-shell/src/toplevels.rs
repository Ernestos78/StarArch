// SPDX-License-Identifier: GPL-2.0-only
//! One-shot access to the open windows (wlr-foreign-toplevel) for the recents app.

use wayland_client::{
    event_created_child,
    globals::{registry_queue_init, GlobalListContents},
    protocol::{wl_registry, wl_seat},
    Connection, Dispatch, EventQueue, Proxy, QueueHandle,
};
use wayland_protocols_wlr::foreign_toplevel::v1::client::{
    zwlr_foreign_toplevel_handle_v1::{self as handle, ZwlrForeignToplevelHandleV1 as Handle},
    zwlr_foreign_toplevel_manager_v1::{self as manager, ZwlrForeignToplevelManagerV1 as Manager},
};

pub struct Window {
    handle: Handle,
    pub app_id: String,
    pub title: String,
}

#[derive(Default)]
pub struct List {
    pub windows: Vec<Window>,
}

pub struct Toplevels {
    conn: Connection,
    queue: EventQueue<List>,
    seat: wl_seat::WlSeat,
    pub list: List,
}

impl Toplevels {
    pub fn connect() -> Result<Self, Box<dyn std::error::Error>> {
        let conn = Connection::connect_to_env()?;
        let (globals, queue) = registry_queue_init::<List>(&conn)?;
        let qh = queue.handle();
        let _: Manager = globals.bind(&qh, 1..=3, ())?;
        let seat = globals.bind(&qh, 1..=1, ())?;
        let mut this = Self {
            conn,
            queue,
            seat,
            list: List::default(),
        };
        this.sync()?;
        Ok(this)
    }

    pub fn sync(&mut self) -> Result<(), Box<dyn std::error::Error>> {
        // Two round trips: the handles first, then their titles.
        self.queue.roundtrip(&mut self.list)?;
        self.queue.roundtrip(&mut self.list)?;
        Ok(())
    }

    pub fn activate(&self, index: usize) {
        if let Some(w) = self.list.windows.get(index) {
            w.handle.unset_minimized();
            w.handle.activate(&self.seat);
            let _ = self.conn.flush();
        }
    }

    pub fn close(&self, index: usize) {
        if let Some(w) = self.list.windows.get(index) {
            w.handle.close();
            let _ = self.conn.flush();
        }
    }
}

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for List {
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

impl Dispatch<wl_seat::WlSeat, ()> for List {
    fn event(
        _: &mut Self,
        _: &wl_seat::WlSeat,
        _: wl_seat::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
    }
}

impl Dispatch<Manager, ()> for List {
    fn event(
        list: &mut Self,
        _: &Manager,
        event: manager::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let manager::Event::Toplevel { toplevel } = event {
            list.windows.push(Window {
                handle: toplevel,
                app_id: String::new(),
                title: String::new(),
            });
        }
    }
    event_created_child!(List, Manager, [
        manager::EVT_TOPLEVEL_OPCODE => (Handle, ()),
    ]);
}

impl Dispatch<Handle, ()> for List {
    fn event(
        list: &mut Self,
        proxy: &Handle,
        event: handle::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let handle::Event::Closed = event {
            list.windows.retain(|w| w.handle.id() != proxy.id());
            proxy.destroy();
            return;
        }
        if let Some(w) = list
            .windows
            .iter_mut()
            .find(|w| w.handle.id() == proxy.id())
        {
            match event {
                handle::Event::Title { title } => w.title = title,
                handle::Event::AppId { app_id } => w.app_id = app_id,
                _ => {}
            }
        }
    }
}
