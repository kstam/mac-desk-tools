# Dell setup scripts

Use these scripts to switch a Dell U4025QW between two Macs or to add hardware controls to BetterDisplay. For the full workflow, start with [Set up two Macs](../SETUP.md). You can install the shortcut without adding sliders or changing BetterDisplay preferences. Run all examples from the **setup directory** containing `install-switch.sh` as your normal login user.

## Requirements

| Connection | Software needed on that Mac |
|---|---|
| WD25 → DisplayPort | [wd25-ddc](../wd25-ddc/README.md#install) installed at `~/.local/bin/wd25-ddc` |
| Direct Thunderbolt | [BetterDisplay](https://betterdisplay.pro/) in `/Applications` with native DDC enabled for the Dell |

Enable **Others → DDC/CI** on the monitor. For USB switching, connect the dock to a Dell USB upstream port, assign it to DisplayPort in the KVM settings and plug the shared peripherals into the monitor. If a Mac may use either cable, install both tools on it.

## Install the shared script

Preview on each Mac, even before docking. The installer never sends monitor commands.

```sh
./install-switch.sh --dry-run
```

| Result | Next step |
|---|---|
| `Would install` | Check the destination, then run `./install-switch.sh --apply`. |
| `Already installed` | The file is executable and matches [the source](switch-dell-input). Continue to shortcut setup. |
| `Review the existing file` | The installer left a different file or symlink untouched. Inspect it and preserve custom changes before replacing anything. |

Choose `~/.local/bin/switch-dell-input` in [ChordRunner](docs/shortcuts.md#chordrunner) or [Apple Shortcuts](docs/shortcuts.md#apple-shortcuts-for-unlocked-sessions). **Running this file changes the monitor input.** Eject shared drives and follow [Test and recover](docs/shortcuts.md#test-and-recover) before trying it.

To remove it, first disable any shortcut that calls it. Remove `~/.local/bin/switch-dell-input` after checking that it is still the installed copy.

## Optional BetterDisplay controls

On each Mac, open BetterDisplay once with the Dell connected to save its profile. The script uses Python from Xcode Command Line Tools. Choose the preview for the cable you’re using.

| Connection | Preview | Changes |
|---|---|---|
| WD25 DisplayPort | `./betterdisplay.sh --dry-run` | Disable lock dimming and screen-off, install hardware sliders and input buttons through the `wd25-ddc` (BetterDisplay Pro) |
| Direct Thunderbolt | `./betterdisplay.sh --thunderbolt --dry-run` | Disable lock dimming and screen-off only, preserving native DDC and manual controls |

Review the preview before applying. See [BetterDisplay setup and rollback](docs/betterdisplay.md) for the apply command, profile checks and manual alternatives.

## Test without hardware

```sh
/usr/bin/python3 -B -m unittest discover -s tests -v
```

The [tests](tests/) use disposable homes, temporary preferences and stand-ins for hardware commands. They run without ChordRunner, Rust, BetterDisplay or a connected monitor.
