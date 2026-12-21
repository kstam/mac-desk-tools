# Mac Desk Tools

Switch a Dell U4025QW between two Macs with one shortcut, or use each tool on its own.

<table>
  <tr>
    <td align="center" valign="top" width="33.33%">
      <a href="wd25-awake/README.md"><img src="docs/artwork/wd25-awake.svg" alt=""><br><strong>WD25&nbsp;Awake</strong></a><br>
      Keep your MacBook awake with the WD25 and AC power, even with the lid closed.
    </td>
    <td align="center" valign="top" width="33.33%">
      <a href="chordrunner/README.md"><img src="docs/artwork/chordrunner.svg" alt=""><br><strong>ChordRunner</strong></a><br>
      Run a script with a shortcut or turn Caps Lock into a <a href="chordrunner/README.md#hyper-key">Hyper&nbsp;Key</a>.
    </td>
    <td align="center" valign="top" width="33.33%">
      <a href="wd25-ddc/README.md"><img src="docs/artwork/wd25-ddc.svg" alt=""><br><strong>wd25-ddc</strong></a><br>
      Control your Dell from Terminal or add sliders to <a href="setup/docs/betterdisplay.md">BetterDisplay</a>.
    </td>
  </tr>
</table>

**[Set up two Macs with one monitor →](SETUP.md)**

## One shortcut in both directions

Press the shortcut on the Mac you’re using. The Dell switches the picture and moves the keyboard, mouse and other shared USB devices to the other Mac. Press the same shortcut there to switch back.

The Dell’s built-in KVM handles USB switching. Plug shared devices into the monitor and [map its USB upstream ports](SETUP.md#1-connect-the-monitor) to the video inputs. Install the [same switching script](setup/README.md#install-the-shared-script) on both Macs. It picks the destination by checking which cable is connected.

| Mac receiving the shortcut | How it switches the Dell |
| --- | --- |
| Connected through a WD25 dock over DisplayPort | `wd25-ddc` selects Thunderbolt |
| Connected directly over Thunderbolt | BetterDisplay selects DisplayPort |

Use [Apple Shortcuts](setup/docs/shortcuts.md#apple-shortcuts-for-unlocked-sessions) while unlocked, or [ChordRunner](chordrunner/README.md) with a supported USB Magic Keyboard. To switch while locked with ChordRunner, [approve the script](chordrunner/README.md#allow-while-mac-is-locked) on each Mac. Anyone at the keyboard can then trigger it while you’re signed in and locked.

**Eject shared USB drives before switching.** Test both directions with both Macs unlocked first. If you lose control, use the Dell’s joystick to select the input. [Testing and recovery →](setup/docs/shortcuts.md#test-and-recover)

**Just here for ChordRunner?** You can [build and install it locally](chordrunner/LOCAL_INSTALLER.md) without Dell hardware or an Apple Developer account.

## Compatibility and risks

The experimental `wd25-ddc` transport requires Apple silicon, a Dell WD25 dock and a Dell U4025QW connected over DisplayPort. It uses private macOS IOKit APIs whose behavior can change after an update. Mac models, macOS versions and dock firmware beyond the [documented hardware tests](wd25-ddc/docs/hardware-tests.md) are unverified. Even a read sends requests over the display link and can disrupt the picture. Keep the monitor’s joystick accessible for recovery.

ChordRunner and WD25 Awake require macOS 14 or later. ChordRunner’s Script Shortcut requires a supported USB Magic Keyboard and a signed-in session. WD25 Awake targets Apple silicon MacBooks and requires the WD25 and AC power to disable system sleep. Local installation of either utility needs administrator approval and may be blocked by managed-Mac policy. See the component guides above for details.

## Get the source

Build the tools you need from this checkout.

Install Xcode Command Line Tools with `xcode-select --install` if needed. Only the Rust CLI and the full repository checks require [Rust](https://rustup.rs/).

```sh
git clone https://github.com/kstam/mac-desk-tools.git
cd mac-desk-tools
```

Follow the [two-Mac guide](SETUP.md) or start with [WD25 Awake](wd25-awake/README.md#build-and-install-locally), [ChordRunner](chordrunner/README.md#install) or [wd25-ddc](wd25-ddc/README.md#install). To preview the switch script and BetterDisplay changes separately, see [Dell setup scripts](setup/README.md).

## Check the repository

On macOS, install stable Rust with rustfmt and Clippy. Fetch the locked dependencies once, then run the offline checks from the repository root.

```sh
cargo fetch --locked --manifest-path wd25-ddc/Cargo.toml
./tools/check.sh
```

The suite simulates the dock, builds and verifies both macOS utilities, and tests the setup scripts with disposable preferences and executables. It leaves live services and display settings alone.

## Project information

[MIT License](LICENSE) · [Contributing](CONTRIBUTING.md) · [Report a vulnerability privately](SECURITY.md)
