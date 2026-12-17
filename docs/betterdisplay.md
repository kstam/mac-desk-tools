# Optional BetterDisplay integration

For installation and one input shortcut on both Macs, follow the [quick setup](../README.md#quick-setup).

Use `wd25-ddc` 0.2.1 or later. Version 0.2.0 could briefly blank the screen during a read. Leave polling off.

## Automatic setup

**Both `--dry-run` and `--apply` require the Mac you're configuring to be connected to the WD25, with the Dell on the dock's DisplayPort output.** Run setup once per Mac you plan to dock. A Mac that always connects directly over Thunderbolt can skip this installer and use native BetterDisplay DDC.

**Before docking**, you can install BetterDisplay, install the helper at `~/.local/bin/wd25-ddc` and create the shared keyboard shortcut. Custom controls require BetterDisplay Pro. The installer uses Python 3 from Xcode Command Line Tools and the preference layout observed in BetterDisplay 5.4.1. Check the preview after app updates because these preference keys are internal.

**Once docked**, open BetterDisplay so it saves the docked display profile. Leave the Mac and Dell connected throughout setup. Run the preview from the repository root.

```sh
./scripts/setup-betterdisplay.sh --dry-run
```

The preview is also the default. It checks the helper version, USB dock, active DisplayPort branch and the Dell's full EDID in macOS's IORegistry. It sends no monitor commands and writes no preferences or backups. The EDID must match one saved profile. A direct Thunderbolt connection, multiple active DisplayPort paths or a shared profile will stop setup.

**If the preview reports zero changes, you're done.** Otherwise review the profile and proposed changes, quit BetterDisplay, keep the cables connected and run the following from the repository root.

```sh
./scripts/setup-betterdisplay.sh --apply
```

Reopen BetterDisplay after verification. The installer reads the monitor to initialize new sliders for brightness, contrast, volume and sharpness. It adds **Show WD25**, **Show Thunderbolt** and **Switch Input**. It enables Control Integration and disables native DDC, Combined Brightness and software adjustments on this profile. Visible brightness can change on relaunch if software dimming was active. The script leaves other display profiles and keyboard bindings alone. BetterDisplay remembers the controls for that profile. No background service is installed.

### Undo automatic setup

You can preview and apply an uninstall while undocked. It uses the saved installation record and BetterDisplay profile.

```sh
./scripts/setup-betterdisplay.sh --uninstall --dry-run
# Quit BetterDisplay before applying.
./scripts/setup-betterdisplay.sh --uninstall --apply
```

Reopen BetterDisplay afterward. Uninstall restores only preferences changed by the installer. It leaves an existing matching manual setup alone. If a managed action was edited or another display started using a shared definition, review the conflict before proceeding. The script manages one installation per user and keeps private backups under `~/Library/Application Support/wd25-ddc/betterdisplay/`. These contain app preferences and should stay local.

## Manual setup

Use this option to configure individual controls. Follow the [installation instructions](../README.md#quick-setup) first. With this Mac on the WD25 and the Dell on DisplayPort, check the hardware brightness.

```sh
"$HOME/.local/bin/wd25-ddc" get brightness
```

Compare the number to the monitor's joystick menu. Save the current BetterDisplay preferences for that profile. Software dimming and the physical backlight can differ substantially. On the tested system the combined slider was at 30% while the panel was at 100%. Activating a controller with a stale value can change the image immediately.

### Configure the docked profile

1. In BetterDisplay settings select the docked **DELL U4025QW** under Displays. Leave the direct Thunderbolt profile alone.
2. In Device Control, add **Control Integration** under Add or Remove Controllers. Choose Configure Integration Controls → Add Control → **Hardware Brightness**. Keep it disabled while editing.
3. Choose **Run shell script** and use the following action. Preserve the quotes around the value token.

   ```sh
   "$HOME/.local/bin/wd25-ddc" set brightness '[*:VALUE:*]'
   ```

4. Enable **Define action to get/pull data** and enter the read command.

   ```sh
   "$HOME/.local/bin/wd25-ddc" get brightness
   ```

5. Set minimum 0, maximum 1, multiplier 100 and format `%.0f`. Leave the return regex empty. Start with a minimum interval of 0.6 seconds, redundancy filtering at zero and periodic polling off.
6. Prefer reading the device on connection. Enable the integration and prefer hardware brightness. Disable a conflicting DDC brightness assignment if necessary. For direct 0–100 control, turn off Combined Brightness and bring software brightness to 100% when ready for a possible jump in visible brightness.
7. Try one brightness key on the Dell and run the read command again. Confirm the hardware changed. The panel may retain the setting when switching computers.

### Other sliders and mute

Use the same 0–1 scale, 100 multiplier, `%.0f` outgoing format and 0.6 second starting interval. Paste each action into its own shell script field. The read command goes in the pull field.

| Slider | Action | Read |
|---|---|---|
| Contrast | `"$HOME/.local/bin/wd25-ddc" set contrast '[*:VALUE:*]'` | `"$HOME/.local/bin/wd25-ddc" get contrast` |
| Volume | `"$HOME/.local/bin/wd25-ddc" set volume '[*:VALUE:*]'` | `"$HOME/.local/bin/wd25-ddc" get volume` |
| Sharpness | `"$HOME/.local/bin/wd25-ddc" set sharpness '[*:VALUE:*]'` | `"$HOME/.local/bin/wd25-ddc" get sharpness` |

For volume, check the audio device association and controller precedence. For this Dell, use **Audio Device Configuration** and choose the volume-only mute and unmute methods. Use 0 as the minimum and verify that it actually silences the speakers. Leave native mute unassigned. BetterDisplay manages the previous level. The helper stores no state.

### Input actions

Under Configure Integration Controls, create separate **command** controls as needed. Custom controls require BetterDisplay Pro. These are one-shot actions with no startup restoration or polling.

| Action | Shell script |
|---|---|
| Show WD25 | `"$HOME/.local/bin/wd25-ddc" set input dp` |
| Show Thunderbolt | `"$HOME/.local/bin/wd25-ddc" set input thunderbolt` |
| Show HDMI | `"$HOME/.local/bin/wd25-ddc" set input hdmi` |
| Switch Input | `"$HOME/.local/bin/wd25-ddc" toggle input` |

These buttons run on the docked Mac. **Switch Input** reads the current source and toggles it. The [shared keyboard shortcut](shortcuts.md) selects the other connection directly. Eject shared drives first. To check the state separately use `"$HOME/.local/bin/wd25-ddc" get input --name`.

### Undo manual setup

Disable the controls you added, restore the recorded profile settings and check the brightness on the monitor. Keep the helper installed if the shared keyboard shortcut still uses it.

[BetterDisplay Control Integration guide](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/control-integration/) · [Device Control Settings](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/settings/)

[BetterDisplay audio configuration and mute methods](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/volume-control/)
