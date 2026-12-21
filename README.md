# Mac Desk Tools

Share a Dell U4025QW between two Macs, control the monitor through a WD25 dock, or turn Caps Lock into a Hyper Key. Install just the tools you need.

**[Set up two Macs with one monitor →](SETUP.md)**

## One shortcut in both directions

Press the shortcut on the Mac you’re using. The Dell switches the picture and moves the keyboard, mouse and other shared USB devices to the other Mac. Press the same shortcut there to switch back.

The Dell’s built-in KVM handles USB switching. Plug shared devices into the monitor and [map its USB upstream ports](SETUP.md#1-connect-the-monitor) to the video inputs. Install the [same switching script](setup/README.md#install-the-shared-script) on both Macs. It picks the destination by checking which cable is connected.

| Mac receiving the shortcut | How it switches the Dell |
| --- | --- |
| Connected through a WD25 dock over DisplayPort | `wd25-ddc` selects Thunderbolt |
| Connected directly over Thunderbolt | BetterDisplay selects DisplayPort |

Use [Apple Shortcuts](setup/docs/shortcuts.md#apple-shortcuts-for-unlocked-sessions) while unlocked, or [ChordRunner](chordrunner/README.md) with a supported USB Magic Keyboard. To switch while locked, [approve the script](chordrunner/README.md#allow-while-mac-is-locked) on each Mac. Anyone at the keyboard can then trigger it while you’re signed in and locked.

**Eject shared USB drives before switching.** Test both directions with both Macs unlocked first. If you lose control, use the Dell’s joystick to select the input. [Testing and recovery →](setup/docs/shortcuts.md#test-and-recover)

## Pick a tool

| I want to… | Start here |
| --- | --- |
| Change brightness, volume or input through the dock | [wd25-ddc](wd25-ddc/README.md) sends DDC/CI commands through the WD25 on Apple silicon. It runs on demand. |
| Add hardware sliders or stop the other Mac from dimming the display when it locks | [BetterDisplay setup](setup/docs/betterdisplay.md) configures lock behavior on either connection and adds hardware controls on the WD25 side. |
| Switch back to a closed MacBook without pressing keys to wake it | [WD25 Awake](wd25-awake/README.md) disables system sleep for all users while exactly one WD25 and AC power are connected. It leaves screen locking unchanged. |
| Run a script with a keyboard shortcut | [ChordRunner · Script Shortcut](chordrunner/README.md) runs a trusted executable as you when you press a shortcut on a supported USB Magic Keyboard. |
| Use Caps Lock or a modifier on either side of the keyboard as ⌃⌥⌘⇧ | [ChordRunner · Hyper Key](chordrunner/README.md#hyper-key) works on built-in and external keyboards. It pauses while locked or during Secure Input. |

**Just here for ChordRunner?** Neither feature requires Dell hardware. [Build and install locally](chordrunner/LOCAL_INSTALLER.md) without an Apple Developer account, or [install from a signed disk image](chordrunner/README.md#from-a-disk-image).

## Get the source

Install Xcode Command Line Tools with `xcode-select --install` if needed. Only the Rust CLI and the full repository checks require [Rust](https://rustup.rs/).

```sh
git clone https://github.com/kstam/mac-desk-tools.git
cd mac-desk-tools
```

Follow the [two-Mac guide](SETUP.md) or the individual tool’s README. You can build and test ChordRunner alone with `./chordrunner/build.sh`.

### Update an existing clone

If you cloned this repository under its original name, keep your checkout and point `origin` at the new URL. For HTTPS, run the following from the repository root.

```sh
git remote set-url origin https://github.com/kstam/mac-desk-tools.git
```

For SSH, use `git@github.com:kstam/mac-desk-tools.git`. The Rust CLI and its directory are still named `wd25-ddc`. Existing scripts and BetterDisplay controls need no changes.

## Check the repository

On macOS, install stable Rust with rustfmt and Clippy. Fetch the locked dependencies once, then run the offline checks from the repository root.

```sh
cargo fetch --locked --manifest-path wd25-ddc/Cargo.toml
./tools/check.sh
```

The suite simulates the dock, builds and verifies both macOS utilities, and tests the setup scripts with disposable preferences and executables. It leaves live services and display settings alone.
