# wd25-ddc

Control a Dell U4025QW from an Apple silicon Mac connected through a Dell Pro Dock WD25 over DisplayPort. The CLI sends DDC/CI commands through the dock and exits. It runs as your login user without a background service or kernel extension.

[Install](#install) · [Check the connection](#check-the-connection) · [Commands](docs/controls.md) · [BetterDisplay sliders](../setup/docs/betterdisplay.md) · [Two-Mac shortcut](../SETUP.md)

**Experimental transport.** Even a read sends requests over the display link and can disrupt the picture. Keep the monitor joystick within reach. The CLI uses private macOS IOKit APIs that can change after an update. Check [hardware support](docs/transport.md#hardware-support) before using it.

## Install

Use a native Apple silicon terminal, Xcode Command Line Tools (`xcode-select --install`) and [stable Rust](https://rustup.rs/). Run the commands in this guide **from the directory containing `Cargo.toml`**. You can install before connecting the dock.

```sh
cargo install --locked --path . --root "$HOME/.local"
export PATH="$HOME/.local/bin:$PATH"
wd25-ddc --version
```

This checkout builds **0.2.3**. Upgrade 0.2.0 before issuing monitor commands. That version could briefly blank the display during a read.

## Check the connection

Connect the Mac to the WD25 and the dock’s DisplayPort output to the Dell. Select DisplayPort and enable **Others → DDC/CI** with the monitor joystick. Run `status` first. It checks the dock, matches the downstream Dell to the Mac’s display identity and reads the current input.

```sh
wd25-ddc status
```

Look for `monitor=DELL U4025QW`, `ddc=reachable` and the selected `input`. Then try `wd25-ddc get brightness`. It should print a single integer. If detection fails, check the cable, selected input and [hardware requirements](docs/transport.md#hardware-support). For a direct Thunderbolt connection, use [BetterDisplay’s native DDC](../setup/README.md#requirements).

## Use the controls

Read the [command reference](docs/controls.md) for brightness, contrast, volume, color, picture-by-picture, input selection and power. **Before changing inputs, layout or power**, eject shared drives and confirm you can restore the picture with the joystick or power button.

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

First remove any shortcuts or [BetterDisplay actions](../setup/docs/betterdisplay.md#undo-automatic-setup) that call the executable. Then uninstall it.

```sh
cargo uninstall --root "$HOME/.local" wd25-ddc
```
