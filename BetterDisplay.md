# Optional BetterDisplay integration

Check `"$HOME/.local/bin/wd25-ddc" --version` before enabling any control. Version 0.2.0 could briefly blank the screen on a read. Use 0.2.1 or later and check a single manual read before enabling callbacks. Leave polling off.

Use Control Integration on the docked Dell profile. Start with the predefined **Hardware Brightness** control. The CLI runs once per action. No daemon is needed.

## Prepare a stable binary

From the project directory, build the release and copy it to a location that survives `cargo clean`. Check for an existing installation before replacing it.

```sh
cargo build --release --locked
mkdir -p "$HOME/.local/bin"
install -m 755 target/release/wd25-ddc "$HOME/.local/bin/wd25-ddc"
"$HOME/.local/bin/wd25-ddc" --version
"$HOME/.local/bin/wd25-ddc" get brightness
```

Compare the number to the monitor's joystick menu. Save the current BetterDisplay preferences for that profile. Software dimming and the physical backlight can differ substantially. On the tested system the combined slider was at 30% while the panel was at 100%. Activating a controller with a stale value can change the image immediately.

## Configure the docked profile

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

## Other sliders and mute

Use the same 0–1 scale, 100 multiplier, `%.0f` outgoing format and 0.6 second starting interval. Paste each action into its own shell script field. The read command goes in the pull field.

| Slider | Action | Read |
|---|---|---|
| Contrast | `"$HOME/.local/bin/wd25-ddc" set contrast '[*:VALUE:*]'` | `"$HOME/.local/bin/wd25-ddc" get contrast` |
| Volume | `"$HOME/.local/bin/wd25-ddc" set volume '[*:VALUE:*]'` | `"$HOME/.local/bin/wd25-ddc" get volume` |
| Sharpness | `"$HOME/.local/bin/wd25-ddc" set sharpness '[*:VALUE:*]'` | `"$HOME/.local/bin/wd25-ddc" get sharpness` |

For volume, check the audio device association and controller precedence. For this Dell, use **Audio Device Configuration** and choose the volume-only mute and unmute methods. Use 0 as the minimum and verify that it actually silences the speakers. Leave native mute unassigned. BetterDisplay manages the previous level. The helper stores no state.

## Input actions

Under Configure Integration Controls, create separate **command** controls as needed. Custom controls require BetterDisplay Pro. These are one-shot actions with no startup restoration or polling.

| Action | Shell script |
|---|---|
| Show M4 | `"$HOME/.local/bin/wd25-ddc" set input dp` |
| Show M2 | `"$HOME/.local/bin/wd25-ddc" set input thunderbolt` |
| Show HDMI | `"$HOME/.local/bin/wd25-ddc" set input hdmi` |
| Toggle between the two Macs | `"$HOME/.local/bin/wd25-ddc" toggle input` |

The command runs on the M4. Once the Dell routes the keyboard to another computer, a shortcut on that keyboard may no longer reach the M4. Use the M4's own keyboard or the monitor joystick to return. Selecting a sleeping Mac can leave the panel black until you wake it. The helper does not wake it or switch back. To check the state separately use `"$HOME/.local/bin/wd25-ddc" get input --name`.

## One shortcut for both Macs

Use the same macOS shortcut on both Macs. The Mac receiving the keystroke checks for a direct Thunderbolt connection each time. If it finds the Dell, BetterDisplay selects DisplayPort (15). Otherwise, `wd25-ddc` verifies the dock and Dell before selecting Thunderbolt. You can move either cable between USB-C ports without changing the shortcut.

This assumes one U4025QW, one Mac on Thunderbolt and the other on the WD25's DisplayPort output. In the Dell's KVM settings, assign the dock's USB upstream cable to DisplayPort so the keyboard follows the picture. Keep both Macs awake and eject shared USB drives before switching.

1. On each Mac that may use either cable, install the helper as described [above](#prepare-a-stable-binary) and enable native DDC in BetterDisplay for the direct connection. You can skip the custom command controls for this shortcut.
2. In Apple's Shortcuts app, create **Switch Dell Input**. Add **Run Shell Script**, select **/bin/zsh** and paste the following script. If prompted, allow running scripts in Shortcuts settings.

   ```zsh
   devices=$(/usr/sbin/system_profiler SPThunderboltDataType) || exit 1
   if [[ "$devices" == *"Device Name: U4025QW"* ]]; then
       /Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay \
           set '-name=DELL U4025QW' -ddc -vcp=inputSelect -value=15
   else
       "$HOME/.local/bin/wd25-ddc" set input thunderbolt
   fi
   ```

3. On both Macs, clear any existing BetterDisplay binding for **Control–Option–Command–K**. In the shortcut's **Details → Add Keyboard Shortcut**, assign that combination. [Apple's shortcut instructions](https://support.apple.com/en-ie/guide/shortcuts-mac/-apd163eb9f95/mac) cover the keyboard binding.
4. Press the shortcut once, wait for the picture and keyboard to move, then press it again on the same keyboard to switch back. If the keyboard stays behind, use the Dell joystick to return and check the USB mapping.

## Undo

Remove the shortcut binding on both Macs and restore any previous BetterDisplay binding. Disable any added controls, restore the recorded profile settings and check the desired brightness on the monitor. Wait for pending commands to finish before removing the binary.

These are setup instructions for BetterDisplay 5.4.1. The integration has not been enabled or tested end to end.

[BetterDisplay Control Integration guide](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/control-integration/) · [Device Control Settings](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/settings/)

[BetterDisplay audio configuration and mute methods](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/volume-control/)
