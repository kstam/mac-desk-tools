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
    for byte in 0..=255 {
        assert!(!allowed_write(CTRL, &[byte]));
    }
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

// Captured from the original WD25, independent of the production matcher.
const TEST_BRANCH: [u8; 12] = [
    0x90, 0xcc, 0x24, 0x53, 0x59, 0x4e, 0x41, 0x84, 0x31, 0x10, 0x09, 0x04,
];

#[derive(Default)]
struct Dock {
    branch: Option<[u8; 12]>,
    after_request: Option<[u8; 12]>,
    mst_cap: Option<u8>,
    ctrl: Cell<u8>,
    queue: RefCell<VecDeque<Vec<u8>>>,
    level: Cell<u8>,
    caps: &'static str,
    offset: Cell<usize>,
    vcp_writes: RefCell<Vec<(u8, u8)>>,
    input: Cell<u8>,
    feature: Cell<u8>,
    input_reads: Cell<usize>,
    bad_edid: bool,
    local: Option<Vec<u8>>,
    remote: Option<u16>,
    bad_ack: bool,
    corrupt: bool,
    change_ctrl_after_request: Option<u8>,
    requests: Cell<usize>,
    irq: u8,
    writes: RefCell<Vec<u8>>,
}

impl Aux for Dock {
    fn local_edid(&self) -> &[u8] {
        self.local
            .as_deref()
            .unwrap_or(&[0, 255, 255, 255, 255, 255, 255, 0, 0x10, 0xac, 0x10, 0x43])
    }
    fn wait(&self, _: u64) {}
    fn read(&self, addr: u32, out: &mut [u8]) -> Result<()> {
        match addr {
            0x500 => {
                let initial = self.branch.unwrap_or(TEST_BRANCH);
                let branch = if self.requests.get() == 0 {
                    initial
                } else {
                    self.after_request.unwrap_or(initial)
                };
                out.copy_from_slice(&branch);
            }
            0x21 => out[0] = self.mst_cap.unwrap_or(0x21),
            CTRL => out[0] = self.ctrl.get(),
            ESI => {
                out[0] = if self.queue.borrow().is_empty() {
                    0
                } else {
                    0x10
                }
            }
            IRQ => out[0] = self.irq,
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
            ESI => {
                self.queue.borrow_mut().pop_front();
            }
            REQ => {
                self.requests.set(self.requests.get() + 1);
                if let Some(value) = self.change_ctrl_after_request {
                    self.ctrl.set(value);
                }
                let body = &data[3..data.len() - 1];
                let seq = (data[2] >> 4) & 1;
                let reply = match body {
                    [1] => topology(),
                    [0x22, 0x21, ..] => {
                        let mut id = vec![0x22, 2, 12];
                        id.extend([0, 255, 255, 255, 255, 255, 255, 0, 0x10, 0xac]);
                        id.extend(self.remote.unwrap_or(0x4310).to_le_bytes());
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
                    [0x23, _, _, 7, _, _, _, 0x60, 0, n, _] => {
                        self.input.set(*n);
                        self.writes.borrow_mut().push(*n);
                        vec![0x23, if self.bad_ack { 1 } else { 2 }]
                    }
                    [0x23, _, _, 6, 0x51, 0x83, 0xf3, hi, lo, _] => {
                        self.offset.set(usize::from(u16::from_be_bytes([*hi, *lo])));
                        vec![0x23, 2]
                    }
                    [0x22, 0x20, 0x37, 38] => {
                        let i = self.offset.get();
                        let data = &self.caps.as_bytes()[i..self.caps.len().min(i + 17)];
                        let mut b = vec![
                            0x22,
                            2,
                            38,
                            0x6e,
                            0x83 + data.len() as u8,
                            0xe3,
                            (i >> 8) as u8,
                            i as u8,
                        ];
                        b.extend_from_slice(data);
                        b.push(xor(&b[3..], 0x50));
                        b.resize(41, 0);
                        b
                    }
                    [0x23, _, _, 7, _, _, _, code, 0, n, _] => {
                        self.vcp_writes.borrow_mut().push((*code, *n));
                        self.level.set(*n);
                        vec![0x23, 2]
                    }
                    [0x23, _, _, 5, _, _, _, f, _] => {
                        if *f == 0x60 {
                            self.input_reads.set(self.input_reads.get() + 1);
                        }
                        self.feature.set(*f);
                        vec![0x23, 2]
                    }
                    [0x22, 0x20, 0x37, 11] if self.feature.get() == 0x60 => {
                        let mut b = vec![
                            0x22,
                            2,
                            11,
                            0x6e,
                            0x88,
                            2,
                            0,
                            0x60,
                            0,
                            0x19,
                            0x19,
                            0x0f,
                            self.input.get(),
                        ];
                        b.push(xor(&b[3..], 0x50));
                        b
                    }
                    [0x22, 0x20, 0x37, 11] => {
                        let mut b = vec![0x22, 2, 11];
                        let mut reply = ddc(self.level.get());
                        reply[4] = self.feature.get();
                        reply[10] = xor(&reply[..10], 0x50);
                        b.extend(reply);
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
    assert_eq!(run(&d, Command::Test).unwrap(), Some("100".into()));
    assert_eq!(*d.writes.borrow(), [90, 100]);
    assert_eq!(d.ctrl.get(), 0);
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
fn brightness_read_leaves_mode_alone() {
    let d = Dock::default();
    d.level.set(75);
    assert_eq!(
        run(&d, Command::Get(Feature::Brightness))
            .unwrap()
            .as_deref(),
        Some("75")
    );
    assert_eq!(d.requests.get(), 4);
    assert!(d.writes.borrow().is_empty());
    assert_eq!(d.ctrl.get(), 0);
}

#[test]
fn accepts_new_revisions_and_different_optional_capabilities() {
    for (revision, caps) in [
        ([0x10, 0x09, 0x05], 0x21),
        ([0x20, 0x0a, 0x00], 0x01),
        ([0x11, 0x09, 0x04], 0x23),
    ] {
        let mut branch = TEST_BRANCH;
        branch[9..].copy_from_slice(&revision);
        let d = Dock {
            branch: Some(branch),
            mst_cap: Some(caps),
            ..Default::default()
        };
        assert_eq!(
            run(&d, Command::Set(Feature::Brightness, 65))
                .unwrap()
                .as_deref(),
            Some("65")
        );
        assert_eq!(*d.writes.borrow(), [65]);
    }
}

#[test]
fn rejects_other_controllers_and_missing_capability_before_sideband() {
    for i in 0..9 {
        let mut branch = TEST_BRANCH;
        branch[i] ^= 1;
        let d = Dock {
            branch: Some(branch),
            ..Default::default()
        };
        assert!(run(&d, Command::SetInput(Input::Thunderbolt)).is_err());
        assert_eq!(d.requests.get(), 0);
    }
    for caps in [0x00, 0x02, 0x20, 0xff] {
        let d = Dock {
            mst_cap: Some(caps),
            ..Default::default()
        };
        assert!(run(&d, Command::SetInput(Input::Thunderbolt)).is_err());
        assert_eq!(d.requests.get(), 0);
    }
}

#[test]
fn revision_must_stay_stable_within_one_command() {
    let mut branch = TEST_BRANCH;
    branch[11] += 1;
    let d = Dock {
        after_request: Some(branch),
        ..Default::default()
    };
    let err = run(&d, Command::Get(Feature::Brightness)).unwrap_err();
    assert!(err.to_string().contains("dock revision changed"));
    assert_eq!(d.requests.get(), 4);
}

#[test]
fn busy_dock_never_receives_a_request() {
    for (ctrl, irq) in [(1, 0), (6, 0), (0, 0x10), (0, 0x20)] {
        let d = Dock {
            irq,
            ..Default::default()
        };
        d.ctrl.set(ctrl);
        assert!(run(&d, Command::Get(Feature::Brightness)).is_err());
        assert_eq!(d.requests.get(), 0);
        assert_eq!(d.ctrl.get(), ctrl);
    }
}

#[test]
fn external_change_stops_further_requests_and_is_never_overwritten() {
    let d = Dock {
        change_ctrl_after_request: Some(6),
        ..Default::default()
    };
    let error = run(&d, Command::Set(Feature::Brightness, 50)).unwrap_err();
    assert!(
        error
            .to_string()
            .contains("sideband busy or control changed")
    );
    assert!(error.to_string().contains("dock did not verify idle"));
    assert_eq!(d.ctrl.get(), 6);
    assert_eq!(d.requests.get(), 1);
    assert!(d.writes.borrow().is_empty());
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

#[test]
fn only_three_inputs_can_pass_both_write_checks() {
    for n in 0..=255 {
        let allowed = matches!(n, 0x0f | 0x11 | 0x19);
        let mut b = vec![0x23, 0x20, 0x37, 7, 0x51, 0x84, 3, 0x60, 0, n];
        b.push(xor(&b[4..], 0x6e));
        assert_eq!(vcp(2, Feature::Input, Some(n)).is_ok(), allowed);
        assert_eq!(allowed_write(REQ, &frame(&b, 0)), allowed);
        b[8] = 1;
        b[10] = xor(&b[4..10], 0x6e);
        assert!(!allowed_write(REQ, &frame(&b, 0)));
    }
}

#[test]
fn input_selection_only_writes_once_even_if_already_selected() {
    let d = Dock::default();
    d.input.set(15);
    assert_eq!(
        run(&d, Command::SetInput(Input::DisplayPort)).unwrap(),
        None
    );
    assert_eq!(*d.writes.borrow(), [15]);
    assert_eq!(d.input_reads.get(), 0);
    assert_eq!(d.ctrl.get(), 0);
}

#[test]
fn toggle_reads_once_and_only_switches_known_sources() {
    let d = Dock::default();
    d.input.set(0x11);
    assert!(run(&d, Command::ToggleInput).is_err());
    assert!(d.writes.borrow().is_empty());
    d.input.set(0x19);
    assert_eq!(run(&d, Command::ToggleInput).unwrap(), None);
    assert_eq!(run(&d, Command::ToggleInput).unwrap(), None);
    assert_eq!(*d.writes.borrow(), [15, 25]);
    assert_eq!(d.input_reads.get(), 3);
    assert_eq!(
        run(&d, Command::Get(Feature::Input)).unwrap(),
        Some("3865".into())
    );
    assert_eq!(d.ctrl.get(), 0);
}

#[test]
fn lost_input_ack_never_replays_or_reverts() {
    let d = Dock {
        bad_ack: true,
        ..Default::default()
    };
    assert!(run(&d, Command::SetInput(Input::Thunderbolt)).is_err());
    assert_eq!(*d.writes.borrow(), [25]);
    assert_eq!(d.input_reads.get(), 0);
    assert_eq!(d.ctrl.get(), 0);
}

#[test]
fn bad_monitor_cannot_be_switched() {
    let d = Dock {
        bad_edid: true,
        ..Default::default()
    };
    assert!(run(&d, Command::SetInput(Input::Thunderbolt)).is_err());
    assert_eq!(d.ctrl.get(), 0);
    assert!(d.writes.borrow().is_empty());
}

const DELL_CAPS: &str = "(model(U4025QW)vcp(02 10 12 14(01 04 05 06 08 0B 0C) 16 18 1A 60(19 0F 11 ) 62 66(00F2) 87 D6(01 04 05) E8 E9(00 01 02 21 22 24 27 28 29 2A )))";

#[test]
fn pages_and_advertised_controls() {
    let d = Dock {
        caps: DELL_CAPS,
        ..Default::default()
    };
    assert_eq!(
        run(&d, Command::RawCapabilities).unwrap().as_deref(),
        Some(DELL_CAPS)
    );
    let report = run(&d, Command::Capabilities).unwrap().unwrap();
    assert!(report.contains("0xD6  on off"));
    assert!(report.contains("0x8D  not advertised"));
    assert!(report.contains("0x60  dp hdmi thunderbolt"));
    assert!(report.contains("0xE9  off 50:50"));
    assert_eq!(d.ctrl.get(), 0);
}

#[test]
fn unsupported_standby_and_mute_never_change_settings() {
    for caps in [
        DELL_CAPS,
        "(model(U4025QW)vcp(02 14(01 02) D6(01 04)",
        "(model(U4025QW)vcp(8D(01 02) 8D D6(01 02)))",
    ] {
        let d = Dock {
            caps,
            ..Default::default()
        };
        for cmd in [
            Command::Set(Feature::Mute, 1),
            Command::Set(Feature::Mute, 2),
            Command::Set(Feature::Power, 2),
        ] {
            assert!(run(&d, cmd).is_err());
            assert!(d.vcp_writes.borrow().is_empty());
            assert_eq!(d.ctrl.get(), 0);
        }
    }
    let d = Dock {
        caps: "(model(U4025QW)vcp(8D(01 02) D6(01 02 04)))",
        ..Default::default()
    };
    for (f, v) in [(Feature::Mute, 1), (Feature::Mute, 2), (Feature::Power, 2)] {
        assert_eq!(run(&d, Command::Set(f, v)).unwrap(), None);
    }
    assert_eq!(*d.vcp_writes.borrow(), [(0x8d, 1), (0x8d, 2), (0xd6, 2)]);
}

#[test]
fn cli_to_wire() {
    for (name, value, code, n) in [
        ("sharpness", "50", 0x87, 50),
        ("red", "100", 0x16, 100),
        ("blue", "33", 0x1a, 33),
        ("green", "0", 0x18, 0),
        ("preset", "6500k", 0x14, 5),
        ("pbp", "75:25", 0xe9, 42),
        ("sub-input", "hdmi", 0xe8, 17),
        ("power", "off", 0xd6, 4),
    ] {
        let d = Dock::default();
        let cmd = crate::parse(&["set".into(), name.into(), value.into()]).unwrap();
        let out = run(&d, cmd).unwrap();
        assert_eq!(
            out,
            Feature::parse(name)
                .unwrap()
                .is_level()
                .then(|| n.to_string())
        );
        assert_eq!(*d.vcp_writes.borrow(), [(code, n)]);
        assert_eq!(d.ctrl.get(), 0);
    }
    let d = Dock::default();
    run(&d, Command::SetInput(Input::Hdmi)).unwrap();
    assert_eq!(*d.writes.borrow(), [17]);
    assert_eq!(
        run(&d, Command::GetName(Feature::Input))
            .unwrap()
            .as_deref(),
        Some("hdmi")
    );
    assert!(run(&d, Command::ToggleInput).is_err());
    assert_eq!(*d.writes.borrow(), [17]);
}

#[test]
fn write_allowlists_agree_and_deny_unlisted_codes() {
    for feature in [
        Feature::Power,
        Feature::Pbp,
        Feature::Preset,
        Feature::Mute,
        Feature::Sharpness,
        Feature::Red,
        Feature::Green,
        Feature::Blue,
        Feature::SubInput,
    ] {
        for n in 0..=255 {
            let mut b = vec![0x23, 0x20, 0x37, 7, 0x51, 0x84, 3, feature as u8, 0, n];
            b.push(xor(&b[4..], 0x6e));
            assert_eq!(
                vcp(2, feature, Some(n)).is_ok(),
                allowed_write(REQ, &frame(&b, 0))
            );
        }
    }
    for (code, value) in [
        (0xd6, 5),
        (0xe9, 1),
        (0xe8, 0),
        (0x14, 7),
        (0x8d, 0),
        (0x04, 1),
    ] {
        let mut b = vec![0x23, 0x20, 0x37, 7, 0x51, 0x84, 3, code, 0, value];
        b.push(xor(&b[4..], 0x6e));
        assert!(!allowed_write(REQ, &frame(&b, 0)));
    }
}

#[test]
fn malformed_mute_and_unknown_named_values_fail() {
    let d = Dock::default();
    assert!(run(&d, Command::GetName(Feature::Mute)).is_err());
    assert!(Feature::Input.name(0x1219).is_err());
    assert!(Feature::Pbp.name(0x21).is_err());
    assert_eq!(Feature::Input.name(0x0f19).unwrap(), "thunderbolt");
    assert_eq!(Feature::Input.name(0x0f0f).unwrap(), "dp");
}

fn edid_prefix(product: u16) -> Vec<u8> {
    let mut edid = vec![0, 255, 255, 255, 255, 255, 255, 0, 0x10, 0xac];
    edid.extend(product.to_le_bytes());
    edid
}

fn named_edid(product: u16, offset: usize, name: &[u8; 13]) -> Vec<u8> {
    let mut edid = edid_prefix(product);
    edid.resize(128, 0);
    edid[offset..offset + 5].copy_from_slice(&[0, 0, 0, 0xfc, 0]);
    edid[offset + 5..offset + 18].copy_from_slice(name);
    edid[127] = edid.iter().copied().fold(0u8, u8::wrapping_sub);
    edid
}

#[test]
fn new_product_requires_the_named_model_and_a_matching_dock_reply() {
    for offset in [54, 72, 90, 108] {
        let mut edid = named_edid(0x43ab, offset, b"DELL U4025QW\n");
        edid.extend([0xff; 128]); // Extensions are outside the base checksum.
        let mut d = Dock {
            local: Some(edid),
            remote: Some(0x4310),
            ..Default::default()
        };
        let cmd = Command::SetInput(Input::Thunderbolt);
        assert!(run(&d, cmd).is_err());
        assert!(d.writes.borrow().is_empty());
        assert_eq!(d.requests.get(), 2);
        d.remote = Some(0x43ab);
        assert_eq!(run(&d, cmd).unwrap(), None);
        assert_eq!(*d.writes.borrow(), [0x19]);
    }
}

#[test]
fn invalid_local_identity_never_sends_sideband_requests() {
    let valid = named_edid(0x43ab, 90, b"DELL U4025QW\n");
    let mut corrupt = valid.clone();
    corrupt[20] ^= 1;
    let mut other_vendor = valid.clone();
    other_vendor[8] += 1;
    other_vendor[127] = other_vendor[127].wrapping_sub(1);
    for edid in [
        corrupt,
        other_vendor,
        valid[..127].to_vec(),
        valid[..11].to_vec(),
        named_edid(0x43ab, 90, b"DELL U4025QX\n"),
        named_edid(0x4308, 90, b"DELL U4025QX\n"),
        named_edid(0x43ab, 91, b"DELL U4025QW\n"),
    ] {
        let d = Dock {
            local: Some(edid),
            ..Default::default()
        };
        assert!(run(&d, Command::SetInput(Input::DisplayPort)).is_err());
        assert_eq!(d.requests.get(), 0);
    }
}

#[test]
fn thunderbolt_product_does_not_bypass_the_dock_check() {
    let d = Dock {
        local: Some(named_edid(0x4308, 90, b"DELL U4025QW\n")),
        branch: Some([0; 12]),
        ..Default::default()
    };
    let error = run(&d, Command::Status).unwrap_err();
    assert!(error.to_string().contains("expected WD25"));
    assert_eq!(d.requests.get(), 0);
}

#[test]
fn known_edid_prefixes_still_require_matching_downstream_products() {
    for product in [
        0x4308, 0x4310, 0x4312, 0x4313, 0x4314, 0x4315, 0x4316, 0x4318,
    ] {
        let d = Dock {
            local: Some(edid_prefix(product)),
            remote: Some(product),
            ..Default::default()
        };
        let status = run(&d, Command::Status).unwrap().unwrap();
        assert!(status.contains(&format!("edid=DEL{product:04X}")));
        assert_eq!(run(&d, Command::Set(Feature::Pbp, 0)).unwrap(), None);
        assert_eq!(*d.vcp_writes.borrow(), [(0xe9, 0)]);
        assert_eq!(d.ctrl.get(), 0);
    }
    for (local, remote) in [
        (0x4308, 0x4310),
        (0x4310, 0x4316),
        (0x4316, 0x4310),
        (0x4311, 0x4311),
        (0x43ff, 0x43ff),
    ] {
        let d = Dock {
            local: Some(edid_prefix(local)),
            remote: Some(remote),
            ..Default::default()
        };
        assert!(run(&d, Command::Set(Feature::Pbp, 0)).is_err());
        assert!(d.vcp_writes.borrow().is_empty());
        assert_eq!(d.ctrl.get(), 0);
    }
}
