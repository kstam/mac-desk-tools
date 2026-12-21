# wd25-ddc

A command-line tool for controlling a Dell U4025QW through a Dell Pro Dock WD25 on Apple silicon. It sends DDC/CI commands over DisplayPort sideband using macOS IOKit. It runs on demand in your login account. No kernel extension, background service or keyboard software is required.

**Experimental transport.** The CLI uses private macOS IOKit APIs that can change after a macOS update. Even reads send requests over the display link and can disrupt the picture. Check the [hardware requirements and limits](docs/transport.md#hardware-support) and keep the monitor joystick accessible for recovery.

## Install

Use a native Apple silicon terminal, Xcode Command Line Tools (`xcode-select --install`) and [stable Rust](https://rustup.rs/). Run the commands in this guide **from the directory containing `Cargo.toml`**. You can install before connecting the dock.

```sh
cargo install --locked --path . --root "$HOME/.local"
export PATH="$HOME/.local/bin:$PATH"
wd25-ddc --version
```

This checkout builds **0.2.3**. Upgrade 0.2.0 before issuing monitor commands. That version could briefly blank the display during a read.

## Check the connection

Connect the Mac to the WD25 and the dock’s DisplayPort output to the Dell. Select DisplayPort and enable **Others → DDC/CI** with the monitor joystick. Start with these checks, which leave monitor settings unchanged.

```sh
wd25-ddc status
wd25-ddc get brightness
```

The tool checks the dock and monitor identity before issuing commands. If detection fails, check the cable, active display path and [hardware requirements](docs/transport.md#hardware-support). Direct Thunderbolt connections use a different DDC path.

## Use the controls

Read the [command reference](docs/controls.md) for brightness, contrast, volume, color, picture-by-picture, input selection and power. Before changing inputs, eject shared drives and make sure you can restore the picture with the joystick.

## Test without hardware

```sh
cargo fetch --locked
cargo fmt --check
cargo clippy --offline --all-targets --locked -- -D warnings
cargo test --offline --locked
cargo test --offline --locked --release
```

Only the initial dependency fetch needs network access. The [simulated dock tests](src/protocol/tests.rs) exercise the protocol without sending display commands. See [transport and safeguards](docs/transport.md) and [physical hardware results](docs/hardware-tests.md) for details.

## Remove

```sh
cargo uninstall --root "$HOME/.local" wd25-ddc
```

Remove any shortcuts or BetterDisplay actions that call the executable before uninstalling it.
