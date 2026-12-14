//! Single-hop DisplayPort sideband, with MST video disabled.
use crate::{Command, Feature};
use anyhow::{Context, Result, bail, ensure};
use std::time::{Duration, Instant};
// MSTM_CTRL 0x06 enables sideband handling with MST_EN (bit 0) clear.
const CTRL: u32 = 0x111;
const IRQ: u32 = 0x201;
const ESI: u32 = 0x2003;
const REQ: u32 = 0x1000;
const REP: u32 = 0x1400;
const BRANCH: [u8; 12] = [
    0x90, 0xcc, 0x24, 0x53, 0x59, 0x4e, 0x41, 0x84, 0x31, 0x10, 0x09, 0x04,
];
pub const EDID: [u8; 12] = [0, 255, 255, 255, 255, 255, 255, 0, 0x10, 0xac, 0x10, 0x43];

pub trait Aux {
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
        ensure!(n <= 100 && feature != Feature::Input, "invalid write");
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
        feature == Feature::Input || (max == 100 && value <= max),
        "unexpected {feature:?} range {value}/{max}"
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
    armed: bool,
}

impl<A: Aux> Drop for Session<'_, A> {
    fn drop(&mut self) {
        if self.armed {
            let _ = self.restore();
        }
    }
}

impl<A: Aux> Session<'_, A> {
    // Restore through the original handle even after a read failure. Never reopen
    // the device during cleanup, as a reconnect could select a different dock.
    fn restore(&mut self) -> Result<()> {
        self.armed = false;
        match self.aux.byte(CTRL) {
            Ok(0) => (),
            Ok(6) | Err(_) => self.aux.write(CTRL, &[0])?,
            Ok(n) => bail!("MSTM_CTRL changed externally to {n:#x}, refusing to overwrite"),
        }
        ensure!(
            self.aux.byte(CTRL)? == 0 && self.aux.bytes(0x500)? == BRANCH,
            "failed to verify dock restoration"
        );
        Ok(())
    }

    fn request(&mut self, body: &[u8]) -> Result<Vec<u8>> {
        let a = self.aux;
        ensure!(
            a.byte(CTRL)? == 6 && a.byte(ESI)? & 0x30 == 0,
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

    fn operate(&mut self, cmd: Command) -> Result<u16> {
        let p = output(&self.request(&[1])?)?;
        let id = self.request(&[0x22, p << 4 | 1, 0x50, 1, 0, 0x10, 0x50, 12])?;
        ensure!(
            payload(&id, p, 12)? == EDID,
            "downstream monitor is not DEL4310"
        );
        let mut monitor = Monitor {
            session: self,
            port: p,
        };
        match cmd {
            Command::Get(f) => monitor.get(f),
            Command::Set(f, n) => monitor.set(f, n),
            Command::Test => monitor.test(),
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

fn finish<T, U>(result: Result<T>, cleanup: Result<U>) -> Result<T> {
    match (result, cleanup) {
        (Err(err), Err(other)) => bail!("{err:#}. Cleanup also failed: {other:#}"),
        (_, Err(other)) => Err(other),
        (result, _) => result,
    }
}

pub fn run(a: &impl Aux, cmd: Command) -> Result<u16> {
    ensure!(
        a.bytes(0x500)? == BRANCH && a.byte(0x21)? == 0x21,
        "unrecognized WD25 revision"
    );
    ensure!(
        a.byte(CTRL)? == 0 && (a.byte(ESI)? | a.byte(IRQ)?) & 0x30 == 0,
        "dock busy or MST active"
    );
    let mut session = Session {
        aux: a,
        seq: 0,
        armed: true,
    };
    let result = (|| {
        a.write(CTRL, &[6])?;
        ensure!(a.byte(CTRL)? == 6, "sideband unavailable");
        session.operate(cmd)
    })();
    finish(
        result,
        session
            .restore()
            .context("could not verify MSTM_CTRL restoration"),
    )
}

// Independent allowlist at the IOKit boundary. No raw DPCD or arbitrary VCP writes.
pub fn allowed_write(address: u32, data: &[u8]) -> bool {
    match address {
        CTRL => matches!(data, [0] | [6]),
        ESI | IRQ => data == [0x10],
        REQ if (5..=15).contains(&data.len()) => {
            let body = &data[3..data.len() - 1];
            if data != frame(body, (data[2] >> 4) & 1) {
                return false;
            }
            match body {
                [1] => true,
                [0x22, 0x11 | 0x21 | 0x31 | 0x41, 0x50, 1, 0, 0x10, 0x50, 12] => true,
                [0x22, 0x10 | 0x20 | 0x30 | 0x40, 0x37, 11] => true,
                [
                    0x23,
                    0x10 | 0x20 | 0x30 | 0x40,
                    0x37,
                    5,
                    0x51,
                    0x82,
                    1,
                    0x10 | 0x12 | 0x62 | 0x60,
                    _,
                ]
                | [
                    0x23,
                    0x10 | 0x20 | 0x30 | 0x40,
                    0x37,
                    7,
                    0x51,
                    0x84,
                    3,
                    0x10 | 0x12 | 0x62,
                    0,
                    0..=100,
                    _,
                ] => xor(&body[4..], 0x6e) == 0,
                _ => false,
            }
        }
        _ => false,
    }
}

#[cfg(test)]
mod tests;
