//! DDC/CI capabilities requests are paged by byte offset, with up to 32
//! characters in each response. Short pages can occur before the end.
use super::*;

fn request(port: u8, offset: u16) -> Vec<u8> {
    let [hi, lo] = offset.to_be_bytes();
    let mut b = vec![0x23, port << 4, 0x37, 6, 0x51, 0x83, 0xf3, hi, lo];
    b.push(xor(&b[4..], 0x6e));
    b
}

fn page(data: &[u8], offset: u16) -> Result<&[u8]> {
    ensure!(
        data.len() == 38 && data[0] == 0x6e && data[1] & 0x80 != 0 && data[2] == 0xe3,
        "bad capabilities header"
    );
    let len = usize::from(data[1] & 0x7f) + 3;
    ensure!(
        (6..=38).contains(&len)
            && data[3..5] == offset.to_be_bytes()
            && xor(&data[..len], 0x50) == 0,
        "invalid capabilities length, offset or checksum"
    );
    let bytes = &data[5..len - 1];
    ensure!(
        bytes.iter().all(|c| c.is_ascii_graphic() || *c == b' '),
        "invalid capabilities text"
    );
    Ok(bytes)
}

fn complete(bytes: &[u8]) -> Result<bool> {
    ensure!(bytes.first() == Some(&b'('), "missing capabilities list");
    let mut depth = 0usize;
    for (i, c) in bytes.iter().enumerate() {
        match c {
            b'(' => depth += 1,
            b')' => {
                depth = depth
                    .checked_sub(1)
                    .context("invalid capabilities nesting")?;
                ensure!(
                    depth != 0 || i + 1 == bytes.len(),
                    "trailing capabilities data"
                );
            }
            _ => (),
        }
    }
    Ok(depth == 0)
}

// Match complete VCP codes and their immediate enumerated values. A code
// appearing in another feature's value list does not advertise that feature.
fn features(caps: &str) -> Result<std::collections::BTreeMap<u8, &str>> {
    let (_, mut rest) = caps.split_once("vcp(").context("missing VCP list")?;
    let mut map = std::collections::BTreeMap::new();
    loop {
        rest = rest.trim_start();
        if rest.starts_with(')') {
            return Ok(map);
        }
        let code = u8::from_str_radix(rest.get(..2).context("missing VCP code")?, 16)?;
        rest = &rest[2..];
        let values = if let Some(list) = rest.strip_prefix('(') {
            let (values, end) = list.split_once(')').context("incomplete values")?;
            ensure!(
                !values.trim().is_empty()
                    && values
                        .split_ascii_whitespace()
                        .all(|v| v.bytes().all(|c| c.is_ascii_hexdigit())),
                "malformed values"
            );
            rest = end;
            values
        } else {
            ""
        };
        ensure!(
            rest.starts_with([' ', ')']) && map.insert(code, values).is_none(),
            "malformed or duplicate VCP entry"
        );
    }
}

fn includes(code: u8, values: &str, value: u8) -> bool {
    // Bare 8D is binary. A power mode must appear explicitly in D6.
    (values.is_empty() && code == Feature::Mute as u8)
        || values
            .split_ascii_whitespace()
            .any(|s| s.len() == 2 && u8::from_str_radix(s, 16) == Ok(value))
}

pub(super) fn supports(caps: &str, code: u8, value: u8) -> bool {
    features(caps).is_ok_and(|m| m.get(&code).is_some_and(|v| includes(code, v, value)))
}

pub(super) fn summary(caps: &str) -> Result<String> {
    let map = features(caps)?;
    let mut lines = vec!["DELL U4025QW — advertised controls understood by wd25-ddc".to_string()];
    for name in [
        "brightness",
        "contrast",
        "volume",
        "sharpness",
        "red",
        "green",
        "blue",
        "preset",
        "input",
        "sub-input",
        "pbp",
        "power",
        "mute",
    ] {
        let f = Feature::parse(name)?;
        let code = f as u8;
        let detail = match map.get(&code) {
            None => "not advertised".to_owned(),
            Some(_) if f.is_level() => "0–100".to_owned(),
            Some(values) => {
                let choices = f
                    .choices()
                    .iter()
                    .filter_map(|&(label, n)| includes(code, values, n).then_some(label))
                    .collect::<Vec<_>>()
                    .join(" ");
                if choices.is_empty() {
                    "no named values advertised".to_owned()
                } else {
                    choices
                }
            }
        };
        lines.push(format!("{name:<11} 0x{code:02X}  {detail}"));
    }
    Ok(lines.join("\n"))
}

impl<A: Aux> Monitor<'_, '_, A> {
    pub(super) fn capabilities(&mut self) -> Result<String> {
        let mut buf = Vec::new();
        for _ in 0..40 {
            let offset = buf.len() as u16;
            let ack = self.session.request(&request(self.port, offset))?;
            ensure!(
                ack == [0x23, self.port],
                "wrong capabilities acknowledgement"
            );
            self.session.aux.wait(90);
            let reply = self.session.request(&[0x22, self.port << 4, 0x37, 38])?;
            let bytes = page(payload(&reply, self.port, 38)?, offset)?;
            ensure!(!bytes.is_empty(), "truncated capabilities");
            buf.extend_from_slice(bytes);
            if complete(&buf)? {
                let text = String::from_utf8(buf)?;
                ensure!(
                    text.contains("model(U4025QW)") && text.contains("vcp("),
                    "unexpected monitor capabilities"
                );
                return Ok(text);
            }
            self.session.aux.wait(50);
        }
        bail!("capabilities exceeded page limit")
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn feature_values_are_scoped() {
        let text = "(model(U4025QW)vcp(02 14(01 02 8D) 60(19 0F 11 ) D6(01 04 05) DF))";
        assert!(supports(text, 0xd6, 4));
        assert!(!supports(text, 0xd6, 2));
        assert!(!supports(text, 0x8d, 1));
        assert!(supports("(vcp(8D D6(01 02)))", 0x8d, 1));
        assert!(!supports("(vcp(8D(02)))", 0x8d, 1));
        assert!(supports("(vcp(8D(01 02)))", 0x8d, 1));
        assert!(!supports("(vcp(8D(01 02)", 0x8d, 1));
    }
    #[test]
    fn page_integrity() {
        let mut data = [0; 38];
        data[..8].copy_from_slice(&[0x6e, 0x86, 0xe3, 0, 26, b'(', b'a', b')']);
        data[8] = xor(&data[..8], 0x50);
        assert_eq!(page(&data, 26).unwrap(), b"(a)");
        assert!(page(&data, 25).is_err());
        data[8] ^= 1;
        assert!(page(&data, 26).is_err());
        data[1] = 0xff;
        assert!(page(&data, 26).is_err());
        assert!(!complete(b"(abc(x)").unwrap());
        assert!(complete(b"(abc(x))").unwrap());
        assert!(complete(b"(abc))").is_err());
    }
}
