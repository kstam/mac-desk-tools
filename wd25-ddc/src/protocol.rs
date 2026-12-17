//! Single-hop DisplayPort sideband, with MST video disabled.
mod capabilities;
use crate::{Command, Feature, Input};
use anyhow::{Context, Result, bail, ensure};
use std::time::{Duration, Instant};
// This WD25 answers sideband requests at MSTM_CTRL=0. Writing 0x06 can
// reset HDCP and blank the picture even for a brightness query.
const CTRL: u32 = 0x111;
const IRQ: u32 = 0x201;
const ESI: u32 = 0x2003;
const REQ: u32 = 0x1000;
const REP: u32 = 0x1400;
// DPCD 0x500..0x508 contains the Synaptics OUI and six-byte VMM8431 ID.
// The next three bytes describe the hardware and firmware revisions.
const BRANCH_ID: &[u8; 9] = b"\x90\xcc\x24SYNA\x84\x31";
const MST_CAP: u8 = 1 << 0;

fn dell_product(edid: &[u8]) -> Result<u16> {
    let &[0, 255, 255, 255, 255, 255, 255, 0, 0x10, 0xac, lo, hi, ..] = edid else {
        bail!("invalid Dell EDID prefix")
    };
    Ok(u16::from_le_bytes([lo, hi]))
}

// The same U4025QW reports different product codes by input and layout.
// macOS provides the base block, while the dock returns just its prefix.
fn u4025qw_product(edid: &[u8]) -> Result<u16> {
    let product = dell_product(edid)?;
    let known = matches!(product, 0x4308 | 0x4310 | 0x4312..=0x4316 | 0x4318);
    if let Some(block) = edid.get(..128) {
        let mut named = false;
        for descriptor in block[54..126].as_chunks::<18>().0 {
            if let Some(name) = descriptor.strip_prefix(&[0, 0, 0, 0xfc, 0]) {
                ensure!(
                    name.trim_ascii_end() == b"DELL U4025QW",
                    "unexpected Dell monitor name"
                );
                named = true;
            }
        }
        if named {
            ensure!(
                block.iter().copied().fold(0u8, u8::wrapping_add) == 0,
                "invalid U4025QW EDID checksum"
            );
            return Ok(product);
        }
    }
    ensure!(
        known,
        "unrecognized Dell product DEL{product:04X} without a U4025QW name descriptor"
    );
    Ok(product)
}

pub trait Aux {
    fn local_edid(&self) -> &[u8];
    fn read(&self, address: u32, buf: &mut [u8]) -> Result<()>;
    fn write(&self, address: u32, data: &[u8]) -> Result<()>;
    fn wait(&self, ms: u64) {
        std::thread::sleep(Duration::from_millis(ms))
    }

    fn bytes<const N: usize>(&self, address: u32) -> Result<[u8; N]> {
        let mut buf = [0; N];
        self.read(address, &mut buf)?;
        Ok(buf)
    }

    fn byte(&self, address: u32) -> Result<u8> {
        Ok(self.bytes::<1>(address)?[0])
    }
}

// Polynomial long division, MSB first. Encode with zero padding, verify
// including the received checksum (remainder must be zero).
fn crc(data: &[u8], poly: u16) -> u8 {
    let top = poly.next_power_of_two() >> 1;
    let mut r = 0;
    for &byte in data {
        for shift in (0..8).rev() {
            r = (r << 1) | u16::from((byte >> shift) & 1);
            if r & top != 0 {
                r ^= poly
            }
        }
    }
    r as u8
}

fn frame(body: &[u8], seq: u8) -> Vec<u8> {
    let mut data = vec![0x10, body.len() as u8 + 1, 0xc0 | (seq << 4)];
    data[2] |= crc(&data, 0x13);
    data.extend_from_slice(body);
    data.push(0);
    *data.last_mut().unwrap() = crc(&data[3..], 0x1d5);
    data
}

// LINK_ADDRESS has a 16-byte branch GUID after the opcode. Input port
// descriptors occupy two bytes, output descriptors twenty.
fn output(body: &[u8]) -> Result<u8> {
    ensure!(body.len() >= 18 && body[0] == 1, "invalid LINK_ADDRESS");
    let mut remaining = &body[18..];
    let mut seen = 0u16;
    let mut port = None;
    for _ in 0..body[17] & 15 {
        let &[tag, flags, ..] = remaining else {
            bail!("truncated port descriptor")
        };
        let n = tag & 15;
        ensure!(seen & (1 << n) == 0, "duplicate port {n}");
        seen |= 1 << n;
        let input = tag & 128 != 0;
        remaining = remaining
            .get(if input { 2.. } else { 20.. })
            .context("short topology")?;
        if !input && flags & 0x60 != 0 {
            ensure!(port.is_none(), "multiple connected outputs");
            ensure!(
                (1..=4).contains(&n) && matches!(tag >> 4, 2 | 3),
                "unexpected output"
            );
            port = Some(n);
        }
    }
    ensure!(remaining.is_empty(), "trailing topology bytes");
    port.context("no connected output")
}

fn xor(data: &[u8], seed: u8) -> u8 {
    data.iter().fold(seed, |acc, b| acc ^ b)
}

fn vcp(port: u8, feature: Feature, value: Option<u8>) -> Result<Vec<u8>> {
    ensure!((1..=4).contains(&port), "invalid port");
    let mut body = vec![0x23, port << 4, 0x37];
    if let Some(n) = value {
        ensure!(feature.permits(n), "invalid write");
        body.extend([7, 0x51, 0x84, 3, feature as u8, 0, n]);
    } else {
        body.extend([5, 0x51, 0x82, 1, feature as u8]);
    }
    body.push(xor(&body[4..], 0x6e));
    Ok(body)
}

fn decode(feature: Feature, data: &[u8]) -> Result<u16> {
    ensure!(
        data.len() == 11
            && data[..3] == [0x6e, 0x88, 2]
            && data[4] == feature as u8
            && xor(data, 0x50) == 0,
        "invalid DDC reply"
    );
    ensure!(
        data[3] == 0,
        "display rejected {feature:?} (result {})",
        data[3]
    );
    let max = u16::from_be_bytes([data[6], data[7]]);
    let value = u16::from_be_bytes([data[8], data[9]]);
    ensure!(
        !feature.is_level() || (max == 100 && value <= max),
        "unexpected {feature:?} range {value}/{max}"
    );
    ensure!(
        feature != Feature::Mute || matches!(value, 1 | 2),
        "native mute state unavailable, use BetterDisplay volume-only mute"
    );
    Ok(value)
}

fn payload(data: &[u8], port: u8, len: u8) -> Result<&[u8]> {
    ensure!(
        data.len() == usize::from(len) + 3 && data[..3] == [0x22, port, len],
        "wrong I2C port or size"
    );
    Ok(&data[3..])
}

struct Session<'a, A: Aux> {
    aux: &'a A,
    seq: u8,
}

impl<A: Aux> Session<'_, A> {
    fn request(&mut self, body: &[u8]) -> Result<Vec<u8>> {
        let a = self.aux;
        ensure!(
            a.byte(CTRL)? == 0 && a.byte(ESI)? & 0x30 == 0,
            "sideband busy or control changed"
        );
        a.write(REQ, &frame(body, self.seq))?;
        let mut reply = Vec::new();
        let deadline = Instant::now() + Duration::from_secs(2);
        for index in 0..6 {
            while a.byte(ESI)? & 0x10 == 0 {
                ensure!(
                    Instant::now() < deadline,
                    "sideband timeout for {:#x}",
                    body[0]
                );
                a.wait(12);
            }
            let h = a.bytes::<3>(REP)?;
            let len = usize::from(h[1] & 63);
            ensure!(
                h[0] == 0x10 && (1..=45).contains(&len) && crc(&h, 0x13) == 0,
                "bad fragment header"
            );
            ensure!(
                (h[2] & 128 != 0) == (index == 0) && (h[2] >> 4) & 1 == self.seq,
                "unexpected fragment sequence"
            );
            let mut block = vec![0; len];
            for (i, chunk) in block.chunks_mut(16).enumerate() {
                a.read(REP + 3 + 16 * i as u32, chunk)?;
            }
            ensure!(crc(&block, 0x1d5) == 0, "bad fragment CRC");
            // Acknowledge only DOWN_REP_MSG_RDY. The next fragment may
            // already be ready by the time we check the legacy IRQ.
            a.write(ESI, &[0x10])?;
            if a.byte(IRQ)? & 0x10 != 0 && a.byte(ESI)? & 0x10 == 0 {
                a.write(IRQ, &[0x10])?
            }
            reply.extend_from_slice(&block[..len - 1]);
            if h[2] & 64 != 0 {
                self.seq ^= 1;
                ensure!(
                    !reply.is_empty() && reply[0] & 127 == body[0],
                    "wrong reply opcode"
                );
                ensure!(
                    reply[0] & 128 == 0,
                    "dock NAK for {:#x}, reason {:?}",
                    body[0],
                    reply.get(17)
                );
                return Ok(reply);
            }
        }
        bail!("too many fragments")
    }

    fn operate(&mut self, cmd: Command, local_product: u16) -> Result<Option<String>> {
        let p = output(&self.request(&[1])?)?;
        let id = self.request(&[0x22, p << 4 | 1, 0x50, 1, 0, 0x10, 0x50, 12])?;
        let product = dell_product(payload(&id, p, 12)?)?;
        ensure!(
            product == local_product,
            "local DEL{local_product:04X} and downstream DEL{product:04X} differ"
        );
        let mut monitor = Monitor {
            session: self,
            port: p,
        };
        match cmd {
            Command::Status => {
                let raw = monitor.get(Feature::Input)?;
                let name = Feature::Input.name(raw).unwrap_or("unknown");
                Ok(Some(format!(
                    "monitor=DELL U4025QW\nedid=DEL{product:04X}\ntransport=WD25 DisplayPort sideband\nport={p}\nddc=reachable\ninput={name}\ninput_raw={raw:#06x}"
                )))
            }
            Command::RawCapabilities => monitor.capabilities().map(Some),
            Command::Capabilities => Ok(Some(capabilities::summary(&monitor.capabilities()?)?)),
            Command::GetName(f) => Ok(Some(f.name(monitor.get(f)?)?.into())),
            Command::Get(f) => monitor.get(f).map(|v| Some(v.to_string())),
            Command::Set(f, n) => {
                ensure!(f != Feature::Input, "input requires a named source");
                if f.is_level() {
                    return monitor.set(f, n).map(|v| Some(v.to_string()));
                }
                if f == Feature::Mute || (f == Feature::Power && n == 2) {
                    let caps = monitor.capabilities()?;
                    ensure!(
                        capabilities::supports(&caps, f as u8, n),
                        "monitor does not advertise {f:?} value {n:#04x}, no setting changed"
                    );
                    monitor.session.aux.wait(60);
                }
                // Power and layout changes can take the link down.
                monitor.send(f, Some(n))?;
                Ok(None)
            }
            Command::SetInput(target) => monitor.select(target),
            Command::ToggleInput => {
                // The low byte tracks the selected source on this U4025QW.
                let target = match monitor.get(Feature::Input)? {
                    0x0f19 => Input::DisplayPort,
                    0x0f0f => Input::Thunderbolt,
                    raw => bail!("unknown input {raw:#06x}, refusing to toggle"),
                };
                monitor.session.aux.wait(60);
                monitor.select(target)
            }
            Command::Test => monitor.test().map(|v| Some(v.to_string())),
        }
    }
}

struct Monitor<'a, 'b, A: Aux> {
    session: &'a mut Session<'b, A>,
    port: u8,
}

impl<A: Aux> Monitor<'_, '_, A> {
    fn send(&mut self, f: Feature, n: Option<u8>) -> Result<()> {
        let ack = self.session.request(&vcp(self.port, f, n)?)?;
        ensure!(ack == [0x23, self.port], "wrong I2C acknowledgement");
        Ok(())
    }

    fn get(&mut self, f: Feature) -> Result<u16> {
        self.send(f, None)?;
        self.session.aux.wait(85);
        let data = self.session.request(&[0x22, self.port << 4, 0x37, 11])?;
        decode(f, payload(&data, self.port, 11)?)
    }

    // The target may be asleep. Send one selection and leave wake-up to
    // the user. An I2C acknowledgement is not a measured input value.
    fn select(&mut self, target: Input) -> Result<Option<String>> {
        self.send(Feature::Input, Some(target as u8))?;
        Ok(None)
    }

    fn set(&mut self, f: Feature, n: u8) -> Result<u16> {
        self.send(f, Some(n))?;
        self.session.aux.wait(125);
        let value = self.get(f)?;
        ensure!(
            value == u16::from(n),
            "{f:?} readback was {value}, expected {n}"
        );
        Ok(value)
    }

    fn test(&mut self) -> Result<u16> {
        let f = Feature::Brightness;
        ensure!(
            self.get(f)? == 100,
            "test requires brightness 100, leaving it unchanged"
        );
        self.session.aux.wait(100);
        let changed = self.set(f, 90);
        // A lost acknowledgement can follow a successful write.
        self.session
            .aux
            .wait(if changed.is_ok() { 940 } else { 140 });
        let restored = self
            .set(f, 100)
            .context("could not verify brightness restoration");
        finish(changed, restored)?;
        Ok(100)
    }
}

fn finish<T, U>(result: Result<T>, verification: Result<U>) -> Result<T> {
    match (result, verification) {
        (Err(err), Err(other)) => bail!("{err:#}. Verification also failed: {other:#}"),
        (_, Err(other)) => Err(other),
        (result, _) => result,
    }
}

fn verify_idle(a: &impl Aux) -> Result<[u8; 12]> {
    let branch = a.bytes::<12>(0x500)?;
    ensure!(
        branch.starts_with(BRANCH_ID),
        "expected WD25 Synaptics VMM8431, got branch {branch:02x?}"
    );
    let caps = a.byte(0x21)?;
    ensure!(
        caps != 0xff && caps & MST_CAP != 0,
        "missing or invalid WD25 branch capability (MSTM_CAP={caps:#04x})"
    );
    ensure!(
        a.byte(CTRL)? == 0 && (a.byte(ESI)? | a.byte(IRQ)?) & 0x30 == 0,
        "dock busy or MST active"
    );
    Ok(branch)
}

pub fn run(a: &impl Aux, cmd: Command) -> Result<Option<String>> {
    let product = u4025qw_product(a.local_edid())?;
    let branch = verify_idle(a)?;
    let result = Session { aux: a, seq: 0 }.operate(cmd, product);
    // Observe the original device even on failure. Never try to change its mode.
    let verification = verify_idle(a)
        .context("dock did not verify idle after operation")
        .and_then(|current| {
            ensure!(current == branch, "dock revision changed during operation");
            Ok(())
        });
    finish(result, verification)
}

// Independent allowlist at the IOKit boundary. No raw DPCD or arbitrary VCP writes.
pub fn allowed_write(address: u32, data: &[u8]) -> bool {
    match address {
        ESI | IRQ => data == [0x10],
        REQ if (5..=15).contains(&data.len()) => {
            let body = &data[3..data.len() - 1];
            if data != frame(body, (data[2] >> 4) & 1) {
                return false;
            }
            match body {
                [1] => true,
                [0x22, 0x11 | 0x21 | 0x31 | 0x41, 0x50, 1, 0, 0x10, 0x50, 12] => true,
                [0x22, 0x10 | 0x20 | 0x30 | 0x40, 0x37, 11 | 38] => true,
                [0x23, 0x10 | 0x20 | 0x30 | 0x40, 0x37, size, packet @ ..]
                    if packet.len() == usize::from(*size) && xor(packet, 0x6e) == 0 =>
                {
                    match packet {
                        [0x51, 0x83, 0xf3, _, _, _] => true,
                        [
                            0x51,
                            0x82,
                            1,
                            0x10 | 0x12 | 0x14 | 0x16 | 0x18 | 0x1a | 0x60 | 0x62 | 0x87 | 0x8d
                            | 0xd6 | 0xe8 | 0xe9,
                            _,
                        ] => true,
                        [0x51, 0x84, 3, code, 0, value, _] => match code {
                            0x10 | 0x12 | 0x16 | 0x18 | 0x1a | 0x62 | 0x87 => *value <= 100,
                            0x60 | 0xe8 => matches!(value, 0x0f | 0x11 | 0x19),
                            0x8d => matches!(value, 1 | 2),
                            0xd6 => matches!(value, 1 | 2 | 4),
                            0x14 => matches!(value, 1 | 4 | 5 | 6 | 8 | 11 | 12),
                            0xe9 => matches!(value, 0 | 36 | 39..=42),
                            _ => false,
                        },
                        _ => false,
                    }
                }
                _ => false,
            }
        }
        _ => false,
    }
}

#[cfg(test)]
mod tests;
