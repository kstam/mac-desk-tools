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

### WD25 Mac

Install [stable Rust](https://rustup.rs/) with Cargo, then build and check the version. You can do this before docking.

```sh
cargo install --locked --path ./wd25-ddc --root "$HOME/.local"
"$HOME/.local/bin/wd25-ddc" --version
```

Expect **0.2.3** from this checkout. **Upgrade 0.2.0 before sending any monitor command.** That release could briefly blank the screen during a read. If Homebrew’s `rustup` is outside your PATH, run `export PATH="$(brew --prefix rustup)/bin:$PATH"` first.

With the dock connected and DisplayPort selected, check the detected hardware and brightness. Even these reads send requests over the display link and may disrupt the picture. Keep the monitor’s joystick accessible for recovery.

```sh
"$HOME/.local/bin/wd25-ddc" status
"$HOME/.local/bin/wd25-ddc" get brightness
```

### Direct Thunderbolt Mac

Install [BetterDisplay](https://betterdisplay.pro/) in `/Applications`. Enable **Settings → Displays → DELL U4025QW → Device Control → DDC Control**. If the Macs trade places, set up both tools on both Macs.

### Prevent dimming when the other Mac locks

If you use BetterDisplay, disable dimming and screen-off on lock or screen saver for the Dell on **each Mac**. A Mac can still see the Dell as its main display while you use the other input. Preview the [BetterDisplay setup](setup/docs/betterdisplay.md#automatic-setup) for the current connection. The WD25 preview also includes hardware sliders and input buttons.

| Connection | Preview from the repository root |
|---|---|
| WD25 DisplayPort | `./setup/betterdisplay.sh --dry-run` |
| Direct Thunderbolt | `./setup/betterdisplay.sh --thunderbolt --dry-run` |

## 3. Install a shortcut on both Macs

On each Mac, preview the [shared switching script](setup/README.md#install-the-shared-script).

```sh
./setup/install-switch.sh --dry-run
```

If the destination looks right, run `./setup/install-switch.sh --apply`. It installs `~/.local/bin/switch-dell-input` without switching inputs. It leaves customized copies alone.

**Choose one trigger per Mac.** Remove any duplicate key binding before testing. You can use different triggers on the two Macs.

| What you need | Trigger |
|---|---|
| Switching while unlocked with any keyboard | [Apple Shortcuts](setup/docs/shortcuts.md#apple-shortcuts-for-unlocked-sessions). After setup, go to step 4. |
| Switching while signed in and locked, or a dedicated script shortcut | [ChordRunner](#set-up-chordrunner) with a supported USB Magic Keyboard and macOS 14 or later |

### Set up ChordRunner

Connect the USB Magic Keyboard to the Mac you’re configuring. Check that the model is supported before installing.

```sh
./chordrunner/bin/chordrunner check
```

1. [Build and install locally](chordrunner/LOCAL_INSTALLER.md). Keep the installer and matching remover on that Mac. For an existing installation, see [Updates](chordrunner/README.md#updates).
2. [Allow background activity and Input Monitoring](chordrunner/README.md#permissions). The helper detects the keys and a separate agent runs the script as you.
3. Record **⌃⌥⌘J** or another unused shortcut. [Test with `/usr/bin/true`](chordrunner/README.md#test-the-shortcut) while unlocked. If you want locked switching, start a fresh test and verify a locked press too. Preserve any existing binding before testing.
4. Once the test passes, select `~/.local/bin/switch-dell-input` in **Script Shortcut** and click **Save**. Wait for **Listening**. Saving leaves the current input unchanged.

**Locked access lets anyone at the keyboard run the script as you while signed in and locked.** Test approval does not transfer to the real script. To enable locked switching, [review and approve the installed script](chordrunner/README.md#allow-while-mac-is-locked) on each Mac that needs it.

To configure the binding from Terminal instead, run this from the repository root. The [CLI](chordrunner/README.md#from-a-script) preserves approval for the same path and defaults to unlocked use for a new path.

```sh
./chordrunner/bin/chordrunner configure ctrl+opt+cmd+j "$HOME/.local/bin/switch-dell-input"
```

## 4. Test the return trip

**Eject shared USB drives first.** Keep the joystick and power button within reach. With both Macs awake and unlocked, press the shortcut once. Wait for the picture and keyboard to move. Press the shortcut on the receiving Mac to return and check both again. If you lose control, use the Dell joystick’s **Input Source** menu. Test one locked Mac at a time only after the unlocked round trip works.

The [hardware test](chordrunner/README.md#hardware-test) covered a harmless locked ChordRunner trigger on one Mac. The Dell switch script was configured afterward. A locked round trip with ChordRunner on two Macs still needs verification.

## Troubleshooting and optional controls

- If the picture or keyboard stays on the wrong Mac, see [switching and recovery](setup/docs/shortcuts.md#test-and-recover).
- To customize the key combination or executable, open **ChordRunner** or use its [CLI](chordrunner/README.md#from-a-script).
- To change only the lock settings by hand or undo setup on either connection, see the [BetterDisplay guide](setup/docs/betterdisplay.md).
