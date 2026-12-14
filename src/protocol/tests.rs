use super::*;
use std::{
    cell::{Cell, RefCell},
    collections::VecDeque,
};

#[test]
fn known_wire_vectors() {
    assert_eq!(frame(&[1], 0), [0x10, 2, 0xcb, 1, 0xd5]);
    assert_eq!(
        frame(&vcp(2, Feature::Brightness, None).unwrap(), 1),
        [
            0x10, 0xa, 0xd6, 0x23, 0x20, 0x37, 5, 0x51, 0x82, 1, 0x10, 0xac, 0xac
        ]
    );
    assert_eq!(
        frame(&vcp(2, Feature::Brightness, Some(90)).unwrap(), 1),
        [
            0x10, 0xc, 0xdb, 0x23, 0x20, 0x37, 7, 0x51, 0x84, 3, 0x10, 0, 90, 0xf2, 0x7a
        ]
    );
}

#[test]
fn write_boundary() {
    assert!(!allowed_write(CTRL, &[7]));
    assert!(!allowed_write(IRQ, &[0x30]));
    assert!(!allowed_write(0x500, &[0]));
    assert!(vcp(2, Feature::Input, Some(1)).is_err());
    for f in [Feature::Brightness, Feature::Contrast, Feature::Volume] {
        for n in 0..=100 {
            assert!(allowed_write(REQ, &frame(&vcp(2, f, Some(n)).unwrap(), 1)))
        }
    }
    let mut b = vcp(2, Feature::Brightness, Some(10)).unwrap();
    for code in [0x60, 0xd6] {
        b[7] = code;
        b[10] = xor(&b[4..10], 0x6e);
        assert!(!allowed_write(REQ, &frame(&b, 0)));
    }
}

fn topology() -> Vec<u8> {
    let mut b = vec![1];
    b.extend([0; 16]);
    b.extend([3, 0x90, 0x40, 0x32, 0x40]);
    b.extend([0; 18]);
    b.extend([3]);
    b.extend([0; 19]);
    b
}

#[test]
fn ambiguous_or_truncated_topology() {
    let mut t = topology();
    assert_eq!(output(&t).unwrap(), 2);
    for len in 0..t.len() {
        assert!(output(&t[..len]).is_err())
    }
    t[40] = 0x33;
    t[41] = 0x40;
    assert!(output(&t).is_err());
    t[40] = 0x32;
    t[41] = 0;
    assert!(output(&t).is_err());
}

fn ddc(level: u8) -> Vec<u8> {
    let mut b = vec![0x6e, 0x88, 2, 0, 0x10, 0, 0, 100, 0, level];
    b.push(xor(&b, 0x50));
    b
}

#[test]
fn ddc_validation() {
    let mut b = ddc(75);
    assert_eq!(decode(Feature::Brightness, &b).unwrap(), 75);
    assert!(decode(Feature::Volume, &b).is_err());
    assert!(decode(Feature::Brightness, &ddc(101)).is_err());
    b[10] ^= 1;
    assert!(decode(Feature::Brightness, &b).is_err());
    b[3] = 1;
    assert!(decode(Feature::Brightness, &b).is_err());
    assert!(payload(&[0x22, 1, 1, 0], 2, 1).is_err());
}

#[derive(Default)]
struct Dock {
    ctrl: Cell<u8>,
    queue: RefCell<VecDeque<Vec<u8>>>,
    level: Cell<u8>,
    bad_edid: bool,
    bad_ack: bool,
    corrupt: bool,
    stuck: bool,
    writes: RefCell<Vec<u8>>,
    ctrl_writes: RefCell<Vec<u8>>,
}

impl Aux for Dock {
    fn wait(&self, _: u64) {}
    fn read(&self, addr: u32, out: &mut [u8]) -> Result<()> {
        match addr {
            0x500 => out.copy_from_slice(&BRANCH),
            0x21 => out[0] = 0x21,
            CTRL => out[0] = self.ctrl.get(),
            ESI => {
                out[0] = if self.queue.borrow().is_empty() {
                    0
                } else {
                    0x10
                }
            }
            IRQ => out[0] = 0,
            REP..=0x1430 => {
                let i = (addr - REP) as usize;
                out.copy_from_slice(&self.queue.borrow().front().unwrap()[i..i + out.len()])
            }
            _ => panic!("unexpected register {addr:x}"),
        }
        Ok(())
    }

    fn write(&self, addr: u32, data: &[u8]) -> Result<()> {
        assert!(allowed_write(addr, data));
        match addr {
            CTRL => {
                self.ctrl_writes.borrow_mut().push(data[0]);
                if data[0] != 0 || !self.stuck {
                    self.ctrl.set(data[0])
                }
            }
            ESI => {
                self.queue.borrow_mut().pop_front();
            }
            REQ => {
                let body = &data[3..data.len() - 1];
                let seq = (data[2] >> 4) & 1;
                let reply = match body {
                    [1] => topology(),
                    [0x22, 0x21, ..] => {
                        let mut id = vec![0x22, 2, 12];
                        id.extend(EDID);
                        if self.bad_edid {
                            id[14] ^= 1
                        }
                        id
                    }
                    [0x23, _, _, 7, _, _, _, 0x10, 0, n, _] => {
                        self.level.set(*n);
                        self.writes.borrow_mut().push(*n);
                        vec![0x23, if self.bad_ack && *n == 90 { 1 } else { 2 }]
                    }
                    [0x23, _, _, 5, ..] => vec![0x23, 2],
                    [0x22, 0x20, 0x37, 11] => {
                        let mut b = vec![0x22, 2, 11];
                        b.extend(ddc(self.level.get()));
                        b
                    }
                    _ => panic!("unexpected message"),
                };
                let chunks = reply.chunks(36);
                let count = chunks.len();
                for (i, chunk) in chunks.enumerate() {
                    let mut b = frame(chunk, seq);
                    b[2] &= 0x10;
                    if i == 0 {
                        b[2] |= 128
                    }
                    if i + 1 == count {
                        b[2] |= 64
                    }
                    b[2] |= crc(&b[..3], 0x13);
                    if self.corrupt {
                        b[3] ^= 1
                    }
                    self.queue.borrow_mut().push_back(b)
                }
            }
            _ => panic!("unexpected write"),
        }
        Ok(())
    }
}

#[test]
fn full_transaction() {
    let d = Dock::default();
    d.level.set(100);
    assert_eq!(run(&d, Command::Test).unwrap(), 100);
    assert_eq!(*d.writes.borrow(), [90, 100]);
    assert_eq!(*d.ctrl_writes.borrow(), [6, 0]);
}

#[test]
fn lost_ack_still_restores_brightness() {
    let d = Dock {
        bad_ack: true,
        ..Dock::default()
    };
    d.level.set(100);
    assert!(run(&d, Command::Test).is_err());
    assert_eq!(*d.writes.borrow(), [90, 100]);
    assert_eq!(d.ctrl.get(), 0)
}

#[test]
fn no_change_from_unexpected_baseline() {
    let d = Dock::default();
    d.level.set(40);
    assert!(run(&d, Command::Test).is_err());
    assert!(d.writes.borrow().is_empty());
    assert_eq!(d.ctrl.get(), 0)
}

#[test]
fn invalid_link_or_identity() {
    for d in [
        Dock {
            bad_edid: true,
            ..Dock::default()
        },
        Dock {
            corrupt: true,
            ..Dock::default()
        },
    ] {
        assert!(run(&d, Command::Set(Feature::Brightness, 50)).is_err());
        assert!(d.writes.borrow().is_empty());
        assert_eq!(d.ctrl.get(), 0)
    }
}

#[test]
fn busy_or_failed_restoration() {
    let d = Dock {
        stuck: true,
        ..Dock::default()
    };
    d.ctrl.set(1);
    let get = Command::Get(Feature::Brightness);
    assert!(run(&d, get).is_err());
    assert!(d.ctrl_writes.borrow().is_empty());
    d.ctrl.set(0);
    assert!(
        run(&d, get)
            .unwrap_err()
            .to_string()
            .contains("restoration")
    );
}

#[test]
fn unwinding_restores_control() {
    let dock = Dock::default();
    dock.ctrl.set(6);
    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let _session = Session {
            aux: &dock,
            seq: 0,
            armed: true,
        };
        panic!("simulated transaction panic");
    }));
    assert!(result.is_err());
    assert_eq!(*dock.ctrl_writes.borrow(), [0]);
}

#[test]
fn do_not_overwrite_external_change() {
    let dock = Dock::default();
    dock.ctrl.set(7);
    let mut session = Session {
        aux: &dock,
        seq: 0,
        armed: true,
    };
    assert!(session.restore().is_err());
    drop(session);
    assert!(dock.ctrl_writes.borrow().is_empty());
}

#[test]
fn report_both_errors() {
    let result = finish::<(), ()>(
        Err(anyhow::anyhow!("bad reply")),
        Err(anyhow::anyhow!("bad restore")),
    );
    let message = result.unwrap_err().to_string();
    assert!(message.contains("bad reply") && message.contains("bad restore"));
}
