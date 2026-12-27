mod apps;
mod failure;
mod input;
mod pairing;
mod phone;
mod ports;
mod screen;
mod support;

use failure::{Failure, Result};
use input::Point;
use pairing::Host;
use phone::Phone;
use std::{
    ffi::{CStr, c_char},
    panic::{AssertUnwindSafe, catch_unwind},
    path::Path,
    ptr, slice,
    time::Duration,
};

#[repr(C)]
pub struct Bytes {
    start: *mut u8,
    count: usize,
}

impl From<Vec<u8>> for Bytes {
    fn from(bytes: Vec<u8>) -> Self {
        let bytes = Box::leak(bytes.into_boxed_slice());
        Self {
            start: bytes.as_mut_ptr(),
            count: bytes.len(),
        }
    }
}

fn report(work: impl FnOnce() -> Result<()>) -> i32 {
    match catch_unwind(AssertUnwindSafe(work)) {
        Ok(Ok(())) => 0,
        Ok(Err(failure)) => failure as i32,
        Err(_) => Failure::Lost as i32,
    }
}

unsafe fn text<'a>(text: *const c_char) -> Result<&'a str> {
    unsafe { CStr::from_ptr(text) }
        .to_str()
        .map_err(|_| Failure::Invalid)
}

#[unsafe(no_mangle)]
unsafe extern "C" fn dc_bytes_free(bytes: Bytes) {
    if !bytes.start.is_null() {
        drop(unsafe { Box::from_raw(ptr::slice_from_raw_parts_mut(bytes.start, bytes.count)) });
    }
}

#[unsafe(no_mangle)]
extern "C" fn dc_host_new() -> *mut Host {
    Box::into_raw(Box::new(Host::new()))
}

#[unsafe(no_mangle)]
unsafe extern "C" fn dc_host_advertisement(host: &Host) -> Bytes {
    host.advertisement().into_bytes().into()
}

#[unsafe(no_mangle)]
unsafe extern "C" fn dc_host_accept(host: *mut Host, socket: i32, record: &mut Bytes) -> i32 {
    report(|| {
        let host = unsafe { Box::from_raw(host) };
        *record = host.accept(socket)?.into();
        Ok(())
    })
}

#[unsafe(no_mangle)]
unsafe extern "C" fn dc_host_free(host: *mut Host) {
    drop(unsafe { Box::from_raw(host) });
}

#[unsafe(no_mangle)]
extern "C" fn dc_phone_new() -> *mut Phone {
    Phone::new().map_or(ptr::null_mut(), |phone| Box::into_raw(Box::new(phone)))
}

#[unsafe(no_mangle)]
extern "C" fn dc_find_port(phone: &Phone, port: &mut u16) -> i32 {
    report(|| {
        *port = phone.search(Duration::from_secs(30), ports::find_pairing_service())?;
        Ok(())
    })
}

#[unsafe(no_mangle)]
unsafe extern "C" fn dc_connect(phone: &Phone, port: u16, pairing: *const u8, count: usize) -> i32 {
    report(|| phone.connect(port, unsafe { slice::from_raw_parts(pairing, count) }))
}

#[unsafe(no_mangle)]
extern "C" fn dc_disconnect(phone: &Phone) {
    phone.disconnect();
}

#[unsafe(no_mangle)]
extern "C" fn dc_interrupt(phone: &Phone) {
    phone.interrupt();
}

#[unsafe(no_mangle)]
extern "C" fn dc_support_is_active(phone: &Phone, active: &mut bool) -> i32 {
    report(|| {
        *active = support::is_active(phone)?;
        Ok(())
    })
}

#[unsafe(no_mangle)]
unsafe extern "C" fn dc_support_ticket_request(
    phone: &Phone,
    directory: *const c_char,
    request: &mut Bytes,
) -> i32 {
    report(|| {
        let directory = Path::new(unsafe { text(directory) }?);
        if let Some(xml) = support::ticket_request(phone, directory)? {
            *request = xml.into();
        }
        Ok(())
    })
}

#[unsafe(no_mangle)]
unsafe extern "C" fn dc_support_install(
    phone: &Phone,
    directory: *const c_char,
    ticket: *const u8,
    count: usize,
) -> i32 {
    report(|| {
        let directory = Path::new(unsafe { text(directory) }?);
        support::install(phone, directory, unsafe {
            slice::from_raw_parts(ticket, count)
        })
    })
}

#[unsafe(no_mangle)]
extern "C" fn dc_screen(phone: &Phone, png: &mut Bytes) -> i32 {
    report(|| {
        *png = screen::capture(phone)?.into();
        Ok(())
    })
}

#[unsafe(no_mangle)]
extern "C" fn dc_touch(
    phone: &Phone,
    from_x: f64,
    from_y: f64,
    to_x: f64,
    to_y: f64,
    milliseconds: u32,
) -> i32 {
    report(|| {
        input::touch(
            phone,
            Point {
                x: from_x,
                y: from_y,
            },
            Point { x: to_x, y: to_y },
            Duration::from_millis(u64::from(milliseconds)),
        )
    })
}

#[unsafe(no_mangle)]
extern "C" fn dc_press(phone: &Phone, key: u16, with_command: bool) -> i32 {
    report(|| input::press(phone, key, with_command.then_some(input::COMMAND)))
}

#[unsafe(no_mangle)]
unsafe extern "C" fn dc_paste(phone: &Phone, words: *const c_char) -> i32 {
    report(|| input::paste(phone, unsafe { text(words) }?))
}

#[unsafe(no_mangle)]
extern "C" fn dc_apps(phone: &Phone, json: &mut Bytes) -> i32 {
    report(|| {
        *json = apps::list(phone)?.into_bytes().into();
        Ok(())
    })
}

#[unsafe(no_mangle)]
unsafe extern "C" fn dc_open(phone: &Phone, bundle_id: *const c_char, url: *const c_char) -> i32 {
    report(|| {
        let url = if url.is_null() {
            None
        } else {
            Some(unsafe { text(url) }?)
        };
        apps::open(phone, unsafe { text(bundle_id) }?, url)
    })
}
