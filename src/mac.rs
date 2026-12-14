//! Apple silicon transport. Keep private IOKit ABI assumptions in this module.
use crate::{
    Command,
    protocol::{self, Aux},
};
use anyhow::{Context, Result, ensure};
use std::{
    ffi::{CStr, c_void},
    fs::{self, File, OpenOptions},
    os::{
        fd::AsRawFd,
        unix::fs::{DirBuilderExt, OpenOptionsExt},
    },
    path::PathBuf,
    process,
    ptr::{self, null},
    time::{Duration, Instant},
};
type Ref = *const c_void;
#[link(name = "IOKit", kind = "framework")]
unsafe extern "C" {
    fn IOServiceMatching(name: *const libc::c_char) -> Ref;
    fn IOServiceGetMatchingServices(main: u32, dict: Ref, iter: *mut u32) -> u32;
    fn IOIteratorNext(iter: u32) -> u32;
    fn IOObjectRelease(object: u32) -> u32;
    fn IORegistryEntryCreateCFProperty(entry: u32, key: Ref, alloc: Ref, options: u32) -> Ref;
}

#[link(name = "CoreFoundation", kind = "framework")]
unsafe extern "C" {
    fn CFStringCreateWithCString(alloc: Ref, bytes: *const libc::c_char, encoding: u32) -> Ref;
    fn CFEqual(a: Ref, b: Ref) -> u8;
    fn CFGetTypeID(value: Ref) -> usize;
    fn CFDataGetTypeID() -> usize;
    fn CFDataGetLength(data: Ref) -> isize;
    fn CFDataGetBytePtr(data: Ref) -> *const u8;
    fn CFRelease(value: Ref);
    static kCFBooleanTrue: Ref;
}

// Only wrap owned Create-rule references and iterator results.
struct Cf(Ref);
impl Drop for Cf {
    fn drop(&mut self) {
        unsafe { CFRelease(self.0) }
    }
}

impl Cf {
    fn string(name: &CStr) -> Result<Self> {
        let s = unsafe { CFStringCreateWithCString(null(), name.as_ptr(), 0x08000100) };
        ensure!(!s.is_null(), "CFString allocation failed");
        Ok(Self(s))
    }

    fn equals(&self, expected: &CStr) -> Result<bool> {
        let other = Self::string(expected)?;
        Ok(unsafe { CFEqual(self.0, other.0) != 0 })
    }

    fn dell_product(&self) -> Result<u16> {
        // The CF object owns this storage through the prefix validation.
        unsafe {
            ensure!(
                CFGetTypeID(self.0) == CFDataGetTypeID() && CFDataGetLength(self.0) >= 12,
                "missing or incomplete display EDID"
            );
            protocol::dell_product(std::slice::from_raw_parts(CFDataGetBytePtr(self.0), 12))
        }
    }
}

struct Service(u32);
impl Drop for Service {
    fn drop(&mut self) {
        unsafe {
            IOObjectRelease(self.0);
        }
    }
}

impl Service {
    fn property(&self, key: &CStr) -> Result<Cf> {
        let key = Cf::string(key)?;
        let p = unsafe { IORegistryEntryCreateCFProperty(self.0, key.0, null(), 0) };
        ensure!(!p.is_null(), "missing registry property");
        Ok(Cf(p))
    }

    fn single(class: &CStr, accept: impl Fn(&Self) -> Result<bool>) -> Result<Self> {
        let mut iter = 0;
        // IOServiceGetMatchingServices consumes the matching dictionary.
        let dict = unsafe { IOServiceMatching(class.as_ptr()) };
        ensure!(
            !dict.is_null() && unsafe { IOServiceGetMatchingServices(0, dict, &mut iter) } == 0,
            "registry match failed"
        );
        let iter = Service(iter);
        let mut matched = None;
        loop {
            let next = unsafe { IOIteratorNext(iter.0) };
            if next == 0 {
                break;
            }
            let entry = Service(next);
            if accept(&entry)? {
                ensure!(matched.is_none(), "ambiguous {class:?}");
                matched = Some(entry);
            }
        }
        matched.with_context(|| format!("no matching {class:?}"))
    }
}

type Create = unsafe extern "C" fn(Ref, u32) -> Ref;
type Read = unsafe extern "C" fn(Ref, u32, *mut u8, u32) -> u32;
type Write = unsafe extern "C" fn(Ref, u32, *const u8, u32) -> u32;
fn symbol(name: &CStr) -> Result<*mut c_void> {
    let p = unsafe { libc::dlsym(libc::RTLD_DEFAULT, name.as_ptr()) };
    ensure!(!p.is_null(), "missing IOKit symbol {name:?}");
    Ok(p)
}

struct Device {
    product: u16,
    handle: Cf,
    read: Read,
    write: Write,
}

impl Device {
    fn open() -> Result<Self> {
        let os = process::Command::new("/usr/bin/sw_vers")
            .arg("-productVersion")
            .output()?;
        ensure!(
            os.status.success() && String::from_utf8(os.stdout)?.trim() == "27.0.1",
            "private IOKit API only verified on macOS 27.0.1"
        );
        let display = Service::single(c"IOPortTransportStateDisplayPort", |s| {
            let active = s.property(c"Active")?;
            Ok(unsafe { CFEqual(active.0, kCFBooleanTrue) != 0 })
        })?;
        ensure!(
            display.property(c"ProductName")?.equals(c"DELL U4025QW")?,
            "expected U4025QW on DisplayPort"
        );
        let product = display.property(c"EDID")?.dell_product()?;
        let proxy = Service::single(c"DCPDPDeviceProxy", |s| {
            s.property(c"Location")?.equals(c"External")
        })?;
        // Private symbols are absent from the SDK stubs. The function signatures
        // match the tested arm64 ABI only. Keep the framework linked for their lifetime.
        unsafe {
            let create =
                std::mem::transmute::<*mut c_void, Create>(symbol(c"IODPDeviceCreateWithService")?);
            let read = std::mem::transmute::<*mut c_void, Read>(symbol(c"IODPDeviceReadDPCD")?);
            let write = std::mem::transmute::<*mut c_void, Write>(symbol(c"IODPDeviceWriteDPCD")?);
            let h = create(null(), proxy.0);
            ensure!(!h.is_null(), "could not open DP device");
            Ok(Self {
                product,
                handle: Cf(h),
                read,
                write,
            })
        }
    }
}

impl Aux for Device {
    fn local_product(&self) -> u16 {
        self.product
    }

    fn read(&self, address: u32, buf: &mut [u8]) -> Result<()> {
        ensure!((1..=16).contains(&buf.len()), "invalid AUX size");
        let status =
            unsafe { (self.read)(self.handle.0, address, buf.as_mut_ptr(), buf.len() as u32) };
        ensure!(status == 0, "DPCD read {address:#x} failed: {status:#x}");
        Ok(())
    }

    fn write(&self, address: u32, data: &[u8]) -> Result<()> {
        ensure!(protocol::allowed_write(address, data), "refused DPCD write");
        let status =
            unsafe { (self.write)(self.handle.0, address, data.as_ptr(), data.len() as u32) };
        ensure!(status == 0, "DPCD write {address:#x} failed: {status:#x}");
        Ok(())
    }
}

fn lock() -> Result<File> {
    let folder = PathBuf::from(std::env::var_os("HOME").context("missing HOME")?)
        .join("Library/Caches/local.wd25-brightness");
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&folder)?;
    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .custom_flags(libc::O_NOFOLLOW)
        .mode(0o600)
        .open(folder.join("sideband.lock"))?;
    let start = Instant::now();
    while unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
        let err = std::io::Error::last_os_error();
        if err.kind() != std::io::ErrorKind::WouldBlock {
            return Err(err.into());
        }
        ensure!(
            start.elapsed() < Duration::from_secs(2),
            "another WD25 operation is in progress"
        );
        std::thread::sleep(Duration::from_millis(25));
    }
    Ok(file)
}

struct Signals(libc::sigset_t);
impl Signals {
    fn defer() -> Result<Self> {
        unsafe {
            let mut set = 0;
            let mut old = 0;
            libc::sigemptyset(&mut set);
            for sig in [libc::SIGINT, libc::SIGTERM, libc::SIGHUP] {
                libc::sigaddset(&mut set, sig);
            }
            ensure!(
                libc::pthread_sigmask(libc::SIG_BLOCK, &set, &mut old) == 0,
                "cannot block signals"
            );
            Ok(Self(old))
        }
    }
}

impl Drop for Signals {
    fn drop(&mut self) {
        unsafe {
            libc::pthread_sigmask(libc::SIG_SETMASK, &self.0, ptr::null_mut());
        }
    }
}

pub fn execute(cmd: Command) -> Result<Option<String>> {
    let _lock = lock()?;
    let device = Device::open()?;
    let _signals = Signals::defer()?;
    protocol::run(&device, cmd)
}
