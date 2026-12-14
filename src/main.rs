//! One transaction per invocation. Keep stdout suitable for BetterDisplay.
use anyhow::{Result, bail, ensure};
#[cfg(all(target_os = "macos", target_arch = "aarch64"))]
mod mac;
mod protocol;

const USAGE: &str = "wd25-ddc get brightness|contrast|volume|input
wd25-ddc set brightness|contrast|volume 0..100
wd25-ddc test brightness  (temporarily change 100 -> 90 -> 100)";

#[derive(Clone, Copy, Debug, PartialEq)]
#[repr(u8)]
enum Feature {
    Brightness = 0x10,
    Contrast = 0x12,
    Volume = 0x62,
    Input = 0x60,
}

#[derive(Debug, PartialEq, Clone, Copy)]
enum Command {
    Get(Feature),
    Set(Feature, u8),
    Test,
}

fn parse(args: &[String]) -> Result<Command> {
    let feature = match args.get(1).map(String::as_str) {
        Some("brightness") => Feature::Brightness,
        Some("contrast") => Feature::Contrast,
        Some("volume") => Feature::Volume,
        Some("input") => Feature::Input,
        _ => bail!("{USAGE}"),
    };
    match args {
        [op, _] if op == "get" => Ok(Command::Get(feature)),
        [op, _] if op == "test" && feature == Feature::Brightness => Ok(Command::Test),
        [op, _, raw] if op == "set" && feature != Feature::Input => {
            ensure!(
                (1..=3).contains(&raw.len()) && raw.bytes().all(|c| c.is_ascii_digit()),
                "expected an integer from 0 to 100"
            );
            let n = raw.parse::<u8>()?;
            ensure!(n <= 100, "value exceeds 100");
            Ok(Command::Set(feature, n))
        }
        _ => bail!("{USAGE}"),
    }
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args().skip(1).collect();
    if matches!(&args[..],[s] if s=="--help" || s=="-h") {
        println!("{USAGE}");
        return Ok(());
    }
    let cmd = parse(&args)?;
    #[cfg(all(target_os = "macos", target_arch = "aarch64"))]
    {
        let value = mac::execute(cmd)?;
        if cmd == Command::Test {
            eprintln!("Verified brightness 100 -> 90 -> 100 and restored MSTM_CTRL to 0x00");
        }
        println!("{value}");
        Ok(())
    }
    #[cfg(not(all(target_os = "macos", target_arch = "aarch64")))]
    bail!("{cmd:?} requires Apple silicon macOS 27.0.1")
}

#[test]
fn rejects_unsafe_commands() {
    for args in [
        "set brightness -1",
        "set brightness +1",
        "set volume 101",
        "set input 1",
        "test contrast",
        "set 0x10 2",
        "set brightness 1.0",
        "get brightness extra",
        "set brightness 10x",
        "set brightness 1000",
        "set brightness １",
    ] {
        assert!(
            parse(
                &args
                    .split_whitespace()
                    .map(String::from)
                    .collect::<Vec<_>>()
            )
            .is_err(),
            "{args}"
        );
    }
    assert_eq!(
        parse(&["set".into(), "brightness".into(), "0".into()]).unwrap(),
        Command::Set(Feature::Brightness, 0)
    );
}
