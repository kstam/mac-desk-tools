//! Named controls for the tested U4025QW. Numeric writes are only accepted for levels.
use anyhow::{Result, bail, ensure};

#[derive(Debug, PartialEq, Clone, Copy)]
#[repr(u8)]
pub enum Input {
    DisplayPort = 0x0f,
    Hdmi = 0x11,
    Thunderbolt = 0x19,
}

impl Input {
    pub fn parse(name: &str) -> Result<Self> {
        match name {
            "dp" => Ok(Self::DisplayPort),
            "thunderbolt" => Ok(Self::Thunderbolt),
            "hdmi" => Ok(Self::Hdmi),
            _ => bail!("expected dp, thunderbolt or hdmi"),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
#[repr(u8)]
pub enum Feature {
    Brightness = 0x10,
    Contrast = 0x12,
    Preset = 0x14,
    Red = 0x16,
    Green = 0x18,
    Blue = 0x1a,
    Input = 0x60,
    Volume = 0x62,
    Sharpness = 0x87,
    Mute = 0x8d,
    Power = 0xd6,
    SubInput = 0xe8,
    Pbp = 0xe9,
}

impl Feature {
    pub fn parse(name: &str) -> Result<Self> {
        Ok(match name {
            "brightness" => Self::Brightness,
            "contrast" => Self::Contrast,
            "volume" => Self::Volume,
            "sharpness" => Self::Sharpness,
            "red" => Self::Red,
            "green" => Self::Green,
            "blue" => Self::Blue,
            "input" => Self::Input,
            "sub-input" => Self::SubInput,
            "power" => Self::Power,
            "mute" => Self::Mute,
            "preset" => Self::Preset,
            "pbp" => Self::Pbp,
            _ => bail!("unknown control {name}, see --help"),
        })
    }

    pub fn choices(self) -> &'static [(&'static str, u8)] {
        match self {
            Self::Input | Self::SubInput => &[("dp", 15), ("hdmi", 17), ("thunderbolt", 25)],
            Self::Mute => &[("on", 1), ("off", 2)],
            Self::Power => &[("on", 1), ("standby", 2), ("off", 4)],
            Self::Preset => &[
                ("srgb", 1),
                ("5000k", 4),
                ("6500k", 5),
                ("7500k", 6),
                ("9300k", 8),
                ("user1", 11),
                ("user2", 12),
            ],
            Self::Pbp => &[
                ("off", 0),
                ("50:50", 36),
                ("80:20", 39),
                ("20:80", 40),
                ("25:75", 41),
                ("75:25", 42),
            ],
            Self::Brightness
            | Self::Contrast
            | Self::Volume
            | Self::Sharpness
            | Self::Red
            | Self::Green
            | Self::Blue => &[],
        }
    }

    pub fn is_level(self) -> bool {
        self.choices().is_empty()
    }

    pub fn permits(self, n: u8) -> bool {
        if self.is_level() {
            n <= 100
        } else {
            self.choices().iter().any(|&(_, v)| n == v)
        }
    }

    pub fn parse_value(self, s: &str) -> Result<u8> {
        if self.is_level() {
            ensure!(
                (1..=3).contains(&s.len()) && s.bytes().all(|b| b.is_ascii_digit()),
                "expected an integer from 0 to 100"
            );
            let n = s.parse::<u8>()?;
            ensure!(n <= 100, "value exceeds 100");
            return Ok(n);
        }
        self.choices()
            .iter()
            .find_map(|&(name, n)| (name == s).then_some(n))
            .ok_or_else(|| anyhow::anyhow!("invalid {self:?} value, see --help"))
    }

    pub fn name(self, raw: u16) -> Result<&'static str> {
        // DP sideband returns 0x0Fxx for input, while the sub-input is one byte.
        let value = if self == Self::Input && raw >> 8 == 0x0f {
            raw & 255
        } else {
            raw
        };
        self.choices()
            .iter()
            .find_map(|&(name, n)| (value == u16::from(n)).then_some(name))
            .ok_or_else(|| anyhow::anyhow!("unknown {self:?} value {raw:#06x}"))
    }
}
