# Set up two Macs with one Dell U4025QW

Use one shortcut to switch the picture and the Dell’s shared USB devices. Set up each Mac separately so you can switch back. If you only need to control the monitor through a dock, follow the [wd25-ddc guide](wd25-ddc/README.md) instead.

Run the commands below **from the repository root**, the directory containing this guide. Use your normal login account. Install Xcode Command Line Tools with `xcode-select --install` if needed.

## 1. Connect the monitor

| Connection | Software on that Mac | The shared shortcut selects |
|---|---|---|
| Mac → WD25 → Dell DisplayPort | `wd25-ddc` | Thunderbolt |
| Mac → Dell Thunderbolt upstream | BetterDisplay native DDC | DisplayPort |

Enable **Others → DDC/CI** in the Dell’s joystick menu. For USB switching, connect a USB upstream cable from the Dell to the WD25 as well as the DisplayPort cable. Assign that upstream port to **DisplayPort** in the Dell’s KVM settings. Plug the shared keyboard and other peripherals into the Dell.

If a Mac with its lid closed needs a keypress to restore video on DisplayPort, consider [WD25 Awake](wd25-awake/README.md) on the docked Mac. It disables system sleep while the dock and AC power are present. The input shortcut works independently.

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

**Sharing the Dell** — If you use BetterDisplay, disable dimming and screen-off on lock or screen saver for the Dell on **each Mac**. A Mac can still see the Dell as its main display while you use the other input. Preview the [BetterDisplay setup](setup/docs/betterdisplay.md#automatic-setup) for the current connection. The WD25 preview also includes hardware sliders and input buttons.

| Connection | Preview from the repository root |
|---|---|
| WD25 DisplayPort | `./setup/betterdisplay.sh --dry-run` |
| Direct Thunderbolt | `./setup/betterdisplay.sh --thunderbolt --dry-run` |

## 3. Install a shortcut on both Macs

On **each Mac**, install the [shared switching script](setup/README.md#install-the-shared-script). The installer leaves customized copies alone and never switches the monitor. Use one shortcut handler per Mac. If moving from Apple Shortcuts to ChordRunner, remove the old key binding so a single press cannot launch both.

```sh
./setup/install-switch.sh --apply
```

Connect the USB Magic Keyboard to the Mac you’re setting up. Check that ChordRunner can see the supported model before installing.

```sh
./chordrunner/bin/chordrunner check
```

For other keyboards, use [Apple Shortcuts while unlocked](setup/docs/shortcuts.md#apple-shortcuts-for-unlocked-sessions) and continue to step 4.

ChordRunner requires macOS 14 or later and uses a system helper with Input Monitoring. A separate agent runs the script as you. If you allow locked access, **anyone at the keyboard can trigger it while you’re signed in and locked.** Review [how it works](chordrunner/README.md#scope) before granting access. For an existing installation, see [updates](chordrunner/README.md#updates).

If building from this checkout, follow the [local installer runbook](chordrunner/LOCAL_INSTALLER.md) separately on each Mac. Keep each local package pair on the Mac that built it. If you already have a signed release DMG, follow the [disk image instructions](chordrunner/README.md#from-a-disk-image). Return to the repository root before continuing below.

Follow the [permission prompts](chordrunner/README.md#permissions) for background activity and Input Monitoring. Record **⌃⌥⌘J** or another unused shortcut. Click **Use Test Script** and [test the shortcut](chordrunner/README.md#test-the-shortcut) both unlocked and locked before binding it to the monitor switch.

Once both Macs pass, select `~/.local/bin/switch-dell-input` in **ChordRunner** on each Mac. The test approval does not carry over. For locked switching, [review and approve the installed script](chordrunner/README.md#allow-while-mac-is-locked) on each Mac, or review it and run the command below with `--allow-locked` appended. The plain command preserves any existing approval for the same path. Saving the shortcut leaves the current input unchanged.

```sh
./chordrunner/bin/chordrunner configure ctrl+opt+cmd+j "$HOME/.local/bin/switch-dell-input"
```

## 4. Test the return trip

**Eject shared USB drives first.** Keep both Macs awake and unlocked. Press the configured shortcut once, wait for the keyboard to move, then press it on the receiving Mac to return. Use the Dell joystick’s **Input Source** menu if you lose control. Test one locked Mac at a time only after the unlocked round trip works.

The [hardware test](chordrunner/README.md#hardware-test) covered a harmless locked ChordRunner trigger on one Mac. The Dell switch script was configured afterward. A locked round trip with ChordRunner on two Macs still needs verification.

## Troubleshooting and optional controls

- If the picture or keyboard stays on the wrong Mac, see [switching and recovery](setup/docs/shortcuts.md#test-and-recover).
- To customize the key combination or executable, open **ChordRunner** or use its [CLI](chordrunner/README.md#from-a-script).
- To change only the lock settings by hand or undo setup on either connection, see the [BetterDisplay guide](setup/docs/betterdisplay.md).
