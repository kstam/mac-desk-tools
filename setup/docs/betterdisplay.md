# Optional BetterDisplay integration

A Mac can still dim the Dell when it locks, even while the monitor shows the other computer. Configure the Dell profile on **each Mac**. For lock settings alone, you can [change two options by hand](#lock-settings-on-either-connection). To add sliders through the WD25, use [automatic setup](#automatic-setup) or [configure individual controls](#wd25-hardware-controls).

Check the [connection requirements](../README.md#requirements). Run commands from `setup/` as your login user. The script uses Python from Xcode Command Line Tools and preference names from BetterDisplay 5.4.1. Review the preview again after app updates.

## Automatic setup

Both modes disable dimming and screen-off on lock or screen saver for the Dell. They preserve the dim percentage, skip options, keyboard bindings and other displays. Neither switches inputs or installs a background service.

- **WD25.** Select DisplayPort and connect one WD25. Install [wd25-ddc](../../wd25-ddc/README.md#install) 0.2.1 or newer in `~/.local/bin`. Custom controls require BetterDisplay Pro.
- **Direct Thunderbolt.** The U4025QW must appear in the Thunderbolt device list with one active tunneled DisplayPort connection. This mode keeps native DDC and manual controls. Check **Device Control → DDC Control** for the [shortcut](shortcuts.md). No WD25 CLI is required.

On the WD25 profile only, the script enables Control Integration and disables native DDC, Combined Brightness and software adjustments. It adds brightness, contrast, volume and sharpness sliders plus **Show WD25**, **Show Thunderbolt** and **Switch Input**.

### Preview and apply

1. Open BetterDisplay with the Dell connected so it saves the profile. Even for preview, the script needs one active display path and one profile matching the Dell’s complete display identity (EDID). Separate shared profiles in BetterDisplay first.
2. Choose the preview for the current cable. It sends no monitor commands and writes no preferences or backups. If it reports zero changes, stop here.
3. Review the changes and **quit BetterDisplay before applying**. Keep the same cable and input selected. On WD25, apply reads the monitor to initialize new sliders. Even reads can disrupt video. Keep the joystick accessible. Thunderbolt mode sends no monitor commands.
4. Run the corresponding apply command. Wait for verification and reopen BetterDisplay. If you used software dimming, the picture may brighten. Check the hardware levels and leave periodic polling off.

| Connection | Preview (default) | Apply after review |
|---|---|---|
| WD25 | `./betterdisplay.sh --dry-run` | `./betterdisplay.sh --apply` |
| Direct Thunderbolt | `./betterdisplay.sh --thunderbolt --dry-run` | `./betterdisplay.sh --thunderbolt --apply` |

### Undo automatic setup

Choose the same connection option you used during setup. Undo uses the saved profile and works while disconnected. Quit BetterDisplay before applying and reopen it after verification.

| Connection | Preview undo | Apply undo |
|---|---|---|
| WD25 | `./betterdisplay.sh --uninstall` | `./betterdisplay.sh --uninstall --apply` |
| Direct Thunderbolt | `./betterdisplay.sh --thunderbolt --uninstall` | `./betterdisplay.sh --thunderbolt --uninstall --apply` |

Each connection has its own installation record. Undo restores only preferences the script changed and leaves a matching manual setup alone. If you edited a managed action or another display uses a shared definition, review the conflict before proceeding. Private backups under `~/Library/Application Support/wd25-ddc/betterdisplay/` contain app preferences and should stay local.

## Manual setup

### Lock settings on either connection

To change just the lock behavior without installing controls, select **Settings → Displays → DELL U4025QW** on each Mac. Under **Image Adjustments**, turn off **Dim display brightness on screen saver or lock**. Under **Device Control → Device Control Settings**, turn off **Turn off (non-main) screen on screen saver or lock** if available. Leave the built-in display configured as you prefer.

### WD25 hardware controls

With this Mac on the WD25 and the Dell on DisplayPort, [check the connection](../../wd25-ddc/README.md#check-the-connection) first. Keep the joystick accessible. Even a read can interrupt the picture. Check the hardware brightness.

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

For volume, check the audio device association and controller precedence. For this Dell, use **Audio Device Configuration** and choose the volume-only mute and unmute methods. Use 0 as the minimum and verify that it actually silences the speakers. Leave native mute unassigned. BetterDisplay manages the previous level. `wd25-ddc` stores no volume history.

### Input actions

**Eject shared drives and keep the joystick and power button within reach before testing.** Under Configure Integration Controls, create separate **command** controls as needed. Custom controls require BetterDisplay Pro. These are one-shot actions with no startup restoration or polling.

| Action | Shell script |
|---|---|
| Show WD25 | `"$HOME/.local/bin/wd25-ddc" set input dp` |
| Show Thunderbolt | `"$HOME/.local/bin/wd25-ddc" set input thunderbolt` |
| Show HDMI | `"$HOME/.local/bin/wd25-ddc" set input hdmi` |
| Switch Input | `"$HOME/.local/bin/wd25-ddc" toggle input` |

These buttons run on the docked Mac. **Switch Input** reads the current source and toggles it. The [shared keyboard shortcut](shortcuts.md) selects the other connection directly. To check the state separately use `"$HOME/.local/bin/wd25-ddc" get input --name`.

### Undo manual setup

Disable the controls you added, restore the recorded profile settings and check the brightness on the monitor. Keep `wd25-ddc` installed if the shared keyboard shortcut still uses it.

[BetterDisplay Control Integration guide](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/control-integration/) · [Device Control Settings](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/settings/)

[BetterDisplay audio configuration and mute methods](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/volume-control/)
