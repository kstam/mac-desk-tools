# Optional BetterDisplay integration

For installation and one input shortcut on both Macs, follow the [quick setup](README.md#quick-setup).

Use `wd25-ddc` 0.2.1 or later. Version 0.2.0 could briefly blank the screen during a read. Leave polling off.

## Automatic setup

Run this once on each Mac you plan to use with the WD25, while that Mac is docked. Install the helper at `~/.local/bin/wd25-ddc` and open BetterDisplay with the Dell connected so it saves the display identity. Custom controls require BetterDisplay Pro. The script uses Python 3 from Xcode Command Line Tools and the preference layout observed in BetterDisplay 5.4.1. Check the preview after app updates because these preference keys are internal.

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

```sh
./scripts/setup-betterdisplay.sh --uninstall --dry-run
# Quit BetterDisplay before applying.
./scripts/setup-betterdisplay.sh --uninstall --apply
```

Reopen BetterDisplay afterward. Uninstall restores only preferences changed by the installer. It leaves an existing matching manual setup alone. If a managed action was edited or another display started using a shared definition, review the conflict before proceeding. The script manages one installation per user and keeps private backups under `~/Library/Application Support/wd25-ddc/betterdisplay/`. These contain app preferences and should stay local.

For offline tests on macOS, run `/usr/bin/python3 -B -m unittest discover -s scripts -v`. The tests use temporary preferences and simulated monitor responses.

## Manual setup

For individual controls, start with the predefined **Hardware Brightness** control on the docked Dell profile.

### Prepare a stable binary

From the project directory, build the release and copy it to a location that survives `cargo clean`. Check for an existing installation before replacing it.

```sh
cargo build --release --locked
mkdir -p "$HOME/.local/bin"
install -m 755 target/release/wd25-ddc "$HOME/.local/bin/wd25-ddc"
"$HOME/.local/bin/wd25-ddc" --version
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

The command runs on the M4. Once the Dell routes the keyboard to another computer, a shortcut on that keyboard may no longer reach the M4. Use the M4's own keyboard or the monitor joystick to return. Selecting a sleeping Mac can leave the panel black until you wake it. The helper does not wake it or switch back. To check the state separately use `"$HOME/.local/bin/wd25-ddc" get input --name`.

### Undo manual setup

Remove the shortcut binding on both Macs and restore any previous BetterDisplay binding. Disable any added controls, restore the recorded profile settings and check the desired brightness on the monitor. Wait for pending commands to finish before removing the binary.

[BetterDisplay Control Integration guide](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/control-integration/) · [Device Control Settings](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/settings/)

[BetterDisplay audio configuration and mute methods](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/volume-control/)
