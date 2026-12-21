# Optional BetterDisplay integration

Check the [connection requirements](../README.md#requirements) first. Run commands from the setup directory containing `betterdisplay.sh`.

## Automatic setup

A Mac can still treat the Dell as its main display while you’re using the other input. Configure the Dell profile on **each Mac** to prevent BetterDisplay from dimming or turning off the shared screen when the Mac locks or starts its screen saver. The script disables those two actions if enabled. It preserves the dim percentage, skip options, keyboard bindings and other displays. It never switches inputs or starts a background service.

Open BetterDisplay once with the Dell connected to save a profile. Choose the row for the current cable. Preview is the default. **Review the changes, then quit BetterDisplay before applying.** Keep the connection unchanged and reopen BetterDisplay after verification.

| Connection | Preview | Apply | What else changes |
|---|---|---|---|
| WD25 with DisplayPort selected | `./betterdisplay.sh --dry-run` | `./betterdisplay.sh --apply` | Installs WD25 controls |
| Direct Thunderbolt | `./betterdisplay.sh --thunderbolt --dry-run` | `./betterdisplay.sh --thunderbolt --apply` | Nothing else |

Both modes require one active display path and one saved profile matching the complete Dell EDID. Preview sends no monitor commands and writes no preferences or backups. Zero changes means no apply is needed. If a profile is shared across identities, separate it in BetterDisplay first. The script uses Python from Xcode Command Line Tools and internal preference names from BetterDisplay 5.4.1. Review the preview again after app updates.

**WD25** requires the WD25 DisplayPort branch even for preview, BetterDisplay Pro for custom controls and `~/.local/bin/wd25-ddc` version 0.2.1 or later. Version 0.2.0 could briefly blank the screen during a read. Apply initializes new brightness, contrast, volume and sharpness sliders from hardware. It adds **Show WD25**, **Show Thunderbolt** and **Switch Input**, enables Control Integration and disables native DDC, Combined Brightness and software adjustments on this profile. Visible brightness can change on relaunch if software dimming was active. Leave periodic polling off. An existing managed setup can add the lock settings without reinstalling its controls if those are the only new changes.

**Direct Thunderbolt** requires a U4025QW in the Mac’s Thunderbolt device list and an active tunneled DisplayPort connection to the Dell. This mode needs no WD25 helper and sends no monitor commands, even on apply. It leaves native DDC and existing controls alone. For the switching shortcut, check that **Device Control → DDC Control** is enabled on the Dell.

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

Use this option to configure individual controls. With this Mac on the WD25 and the Dell on DisplayPort, check the hardware brightness.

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
