# Dell setup scripts

Use these scripts to switch a Dell U4025QW between two Macs or to add hardware controls to BetterDisplay. The two installers work independently. Run all examples from the **setup directory** containing `install-switch.sh` as your normal login user.

## Requirements

| Connection | Software needed on that Mac |
|---|---|
| WD25 → DisplayPort | `wd25-ddc` installed at `~/.local/bin/wd25-ddc` |
| Direct Thunderbolt | [BetterDisplay](https://betterdisplay.pro/) in `/Applications` with native DDC enabled for the Dell |

Enable **Others → DDC/CI** on the monitor. For USB switching, connect the dock to a Dell USB upstream port, assign it to DisplayPort in the KVM settings and plug the shared peripherals into the monitor. If a Mac may use either cable, install both tools on it.

## Install the shared script

Run this on both Macs, including the one you switch back from. You can install before docking.

```sh
./install-switch.sh --dry-run
./install-switch.sh --apply
```

This installs [switch-dell-input](switch-dell-input) as `~/.local/bin/switch-dell-input`. The installer sends no monitor commands, leaves an identical executable alone and refuses to replace a customized file or symbolic link.

Choose that executable in ChordRunner or follow the [Apple Shortcuts instructions](docs/shortcuts.md#apple-shortcuts-for-unlocked-sessions) for unlocked sessions. **Running the executable changes the monitor input.** Eject shared drives and test the return trip with both Macs awake and unlocked. See [cable detection and recovery](docs/shortcuts.md#what-a-keypress-does).

To remove it, first disable any shortcut that calls it. Remove `~/.local/bin/switch-dell-input` after checking that it is still the installed copy.

## Optional BetterDisplay controls

On each Mac, open BetterDisplay once with the Dell connected to save its profile. The script uses Python from Xcode Command Line Tools. Choose the preview for the cable you’re using.

| Connection | Preview | Changes |
|---|---|---|
| WD25 DisplayPort | `./betterdisplay.sh --dry-run` | Disable lock dimming and screen-off, install hardware sliders and input buttons through the WD25 helper (BetterDisplay Pro) |
| Direct Thunderbolt | `./betterdisplay.sh --thunderbolt --dry-run` | Disable lock dimming and screen-off only, preserving native DDC and manual controls |

Review the preview before applying. See [BetterDisplay setup and rollback](docs/betterdisplay.md) for the apply command, profile checks and manual alternatives.

## Test without hardware

```sh
/usr/bin/python3 -B -m unittest discover -s tests -v
```

The [tests](tests/) use disposable homes, temporary preferences and stand-ins for hardware commands. They run without ChordRunner, Rust, BetterDisplay or a connected monitor.
