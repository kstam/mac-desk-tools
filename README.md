# wd25-ddc

Control a Dell U4025QW through a Dell Pro Dock WD25 on Apple silicon, or switch the picture and USB peripherals between two Macs with one keyboard shortcut.

**[Set up two Macs with one monitor →](SETUP.md)**

**Installing ChordRunner from this checkout?** Follow the [local installer runbook](chordrunner/LOCAL_INSTALLER.md). It covers first setup and upgrades without an Apple Developer account. For tests only, a signed disk image or release packaging, [choose the matching workflow](chordrunner/README.md#install).

## Build from source

On each Mac, install Xcode Command Line Tools with `xcode-select --install` if needed, then clone the repository.

```sh
git clone https://github.com/kstam/wd25-ddc.git
cd wd25-ddc
```

For the two-Mac setup, [follow the setup guide](SETUP.md) from this directory. For just one component, open its directory and follow its README. Only the WD25 tool requires Rust.

## Choose what you need

| Component | What it does | When you need it |
|---|---|---|
| [wd25-ddc](wd25-ddc/README.md) | Sends DDC/CI commands through the dock over DisplayPort sideband | Control the monitor from the docked Mac |
| [WD25 Awake](wd25-awake/README.md) | Prevents system sleep while the WD25 and AC power are connected | A closed Mac needs a keypress to get video back after a switch |
| [ChordRunner](chordrunner/README.md) | Runs a trusted executable on a configurable USB Magic Keyboard shortcut, including during a locked login session | Run a script from a supported USB keyboard or use [Hyper Key](chordrunner/README.md#hyper-key) on built-in and external keyboards |
| [Setup scripts](setup/README.md) | Install the input switcher and configure BetterDisplay for a shared Dell | Switch inputs, disable lock dimming on either Mac or add controls on the docked Mac |

Each component contains its own source, documentation and tests.

## Check the repository

Run from the root on macOS with Xcode Command Line Tools and stable Rust including rustfmt and Clippy. Fetch the locked Rust dependencies once before working offline.

```sh
cargo fetch --locked --manifest-path wd25-ddc/Cargo.toml
./tools/check.sh
```

The checks exercise the sideband protocol with a simulated dock, build and verify ChordRunner and WD25 Awake, and test the setup scripts with disposable preferences and executables. They leave live services and display settings alone.
