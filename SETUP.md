# Set up two Macs with one Dell U4025QW

Use one shortcut to switch the picture and the Dell’s shared USB devices. Set up each Mac separately so you can switch back. If you only need to control the monitor through a dock, follow the [wd25-ddc guide](wd25-ddc/README.md) instead.

Run the commands below **from the repository root**, the directory containing this guide. Use your normal login account. Install Xcode Command Line Tools with `xcode-select --install` if needed.

## 1. Connect the monitor

| Connection | Software on that Mac | The shared shortcut selects |
|---|---|---|
| Mac → WD25 → Dell DisplayPort | `wd25-ddc` | Thunderbolt |
| Mac → Dell Thunderbolt upstream | BetterDisplay native DDC | DisplayPort |

Enable **Others → DDC/CI** in the Dell’s joystick menu. For USB switching, connect a USB upstream cable from the Dell to the WD25 as well as the DisplayPort cable. Assign that upstream port to **DisplayPort** in the Dell’s KVM settings. Plug the shared keyboard and other peripherals into the Dell.

## 2. Set up each connection

**WD25 Mac** — Install [stable Rust](https://rustup.rs/) with Cargo, then build and check the version. You can do this before docking.

```sh
cargo install --locked --path ./wd25-ddc --root "$HOME/.local"
"$HOME/.local/bin/wd25-ddc" --version
```

Expect **0.2.3** from this checkout. **Upgrade 0.2.0 before sending any monitor command.** That release could briefly blank the screen during a read. If Homebrew’s `rustup` is outside your PATH, run `export PATH="$(brew --prefix rustup)/bin:$PATH"` first.

With the dock connected and DisplayPort selected, check the detected hardware and brightness. These commands leave monitor settings unchanged.

```sh
"$HOME/.local/bin/wd25-ddc" status
"$HOME/.local/bin/wd25-ddc" get brightness
```

**Direct Thunderbolt Mac** — Install [BetterDisplay](https://betterdisplay.pro/) in `/Applications`. Enable **Settings → Displays → DELL U4025QW → Device Control → DDC Control**. If the Macs trade places, set up both tools on both Macs.

## 3. Install a shortcut on both Macs

On **each Mac**, install the [shared switching script](setup/README.md#install-the-shared-script). The installer leaves customized copies alone and never switches the monitor.

```sh
./setup/install-switch.sh --apply
```

Connect the USB Magic Keyboard to the Mac you’re setting up. Check that ChordRunner can see the supported model before installing.

```sh
./chordrunner/bin/chordrunner check
```

For other keyboards, use [Apple Shortcuts while unlocked](setup/docs/shortcuts.md#apple-shortcuts-for-unlocked-sessions) and continue to step 4.

ChordRunner requires macOS 14 or later and uses a system helper with Input Monitoring. A separate agent runs the script as you. **Anyone at the keyboard can trigger it while you’re signed in and locked.** Review [how it works](chordrunner/README.md#scope) before granting access. For an existing installation, see [updates](chordrunner/README.md#updates). You can also [install from a signed disk image](chordrunner/README.md#from-a-disk-image) instead of building ChordRunner on this Mac.

```sh
./chordrunner/bin/chordrunner install
```

Approve the macOS administrator prompt. Allow **ChordRunner** under **System Settings → General → Login Items & Extensions → App Background Activity**, then enable **ChordRunnerHelper** in **System Settings → Privacy & Security → Input Monitoring**. Start with a harmless command.

```sh
./chordrunner/bin/chordrunner configure ctrl+opt+cmd+j /usr/bin/true
```

Press **⌃⌥⌘J** and run `./chordrunner/bin/chordrunner status`. Look for `Last script exit 0`. To test while locked, repeat the configure command to clear the previous result, lock with **⌃⌘Q**, press **⌃⌥⌘J**, wait five seconds, then unlock and check status again.

Once both Macs pass, open **ChordRunner** in Applications or use the command below on each Mac. Saving the shortcut leaves the current input unchanged.

```sh
./chordrunner/bin/chordrunner configure ctrl+opt+cmd+j "$HOME/.local/bin/switch-dell-input"
```

## 4. Test the return trip

**Eject shared USB drives first.** Keep both Macs awake and unlocked. Press the configured shortcut once, wait for the keyboard to move, then press it on the receiving Mac to return. Use the Dell joystick’s **Input Source** menu if you lose control. Test one locked Mac at a time only after the unlocked round trip works.

The [hardware test](chordrunner/README.md#hardware-test) covered a harmless locked ChordRunner trigger on one Mac. The Dell switch script was configured afterward. A locked round trip with ChordRunner on two Macs still needs verification.

## Troubleshooting and optional controls

- If the picture or keyboard stays on the wrong Mac, see [switching and recovery](setup/docs/shortcuts.md#test-and-recover).
- To customize the key combination or executable, open **ChordRunner** or use its [CLI](chordrunner/README.md#from-a-script).
- To add hardware sliders and input buttons on the docked Mac, follow the [BetterDisplay guide](setup/docs/betterdisplay.md). Both preview and apply require the WD25 connection.
