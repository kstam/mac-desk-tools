//! One locked operation per invocation. Keep stdout suitable for BetterDisplay.
use anyhow::{Result, bail, ensure};
#[cfg(all(target_os = "macos", target_arch = "aarch64"))]
mod mac;
mod protocol;

mod controls;
use controls::{Feature, Input};

const USAGE: &str = "wd25-ddc status | capabilities [--raw]
wd25-ddc get brightness|contrast|volume|sharpness|red|green|blue
wd25-ddc set brightness|contrast|volume|sharpness|red|green|blue 0..100
wd25-ddc get input|power|preset|pbp|sub-input|mute [--name]
wd25-ddc set input|sub-input dp|thunderbolt|hdmi
wd25-ddc toggle input  (DP and Thunderbolt only)
wd25-ddc set power on|standby|off
wd25-ddc set mute on|off
wd25-ddc set preset srgb|5000k|6500k|7500k|9300k|user1|user2
wd25-ddc set pbp off|50:50|80:20|20:80|75:25|25:75
wd25-ddc test brightness  (temporarily change 100 -> 90 -> 100)

Native mute and standby require advertised support. Input selection never wakes a Mac.";

#[derive(Debug, PartialEq, Clone, Copy)]
enum Command {
    Status,
    Capabilities,
    RawCapabilities,
    Get(Feature),
    GetName(Feature),
    Set(Feature, u8),
    SetInput(Input),
    ToggleInput,
    Test,
}

fn parse(args: &[String]) -> Result<Command> {
    let words: Vec<_> = args.iter().map(String::as_str).collect();
    match words.as_slice() {
        ["status"] => Ok(Command::Status),
        ["capabilities", "--raw"] => Ok(Command::RawCapabilities),
        ["capabilities"] => Ok(Command::Capabilities),
        ["toggle", "input"] => Ok(Command::ToggleInput),
        ["test", "brightness"] => Ok(Command::Test),
        ["get", name] => Ok(Command::Get(Feature::parse(name)?)),
        ["get", name, "--name"] => {
            let feature = Feature::parse(name)?;
            ensure!(!feature.is_level(), "level controls are numeric");
            Ok(Command::GetName(feature))
        }
        ["set", "input", source] => Ok(Command::SetInput(Input::parse(source)?)),
        ["set", name, value] => {
            let feature = Feature::parse(name)?;
            Ok(Command::Set(feature, feature.parse_value(value)?))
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
    if matches!(&args[..],[s] if s=="--version") {
        println!("wd25-ddc {}", env!("CARGO_PKG_VERSION"));
        return Ok(());
    }
    let cmd = parse(&args)?;
    #[cfg(all(target_os = "macos", target_arch = "aarch64"))]
    {
        let value = mac::execute(cmd)?;
        if cmd == Command::Test {
            eprintln!("Verified brightness 100 -> 90 -> 100 with MSTM_CTRL unchanged at 0x00");
        }
        if let Some(value) = value {
            println!("{value}");
        }
        Ok(())
    }
    #[cfg(not(all(target_os = "macos", target_arch = "aarch64")))]
    bail!("{cmd:?} requires a native arm64 build on Apple silicon macOS")
}

#[test]
fn rejects_unsafe_commands() {
    for args in [
        "set brightness -1",
        "set brightness +1",
        "set volume 101",
        "set input 1",
        "set input 25",
        "set input auto",
        "set input 0x0F",
        "test contrast",
        "toggle brightness",
        "toggle input dp",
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

#[test]
fn named_input_commands() {
    for (name, target) in [
        ("dp", Input::DisplayPort),
        ("hdmi", Input::Hdmi),
        ("thunderbolt", Input::Thunderbolt),
    ] {
        assert_eq!(
            parse(&["set".into(), "input".into(), name.into()]).unwrap(),
            Command::SetInput(target)
        );
    }
    assert_eq!(
        parse(&["toggle".into(), "input".into()]).unwrap(),
        Command::ToggleInput
    );
}
