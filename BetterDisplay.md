# Optional BetterDisplay integration

Use BetterDisplay's predefined **Hardware Brightness** control on the docked Dell profile. The CLI runs once per action. No daemon is needed.

## Prepare a stable binary

From the project directory, build the release and copy it to a location that survives `cargo clean`. Check for an existing installation before replacing it.

```sh
cargo build --release --locked
mkdir -p "$HOME/.local/bin"
cp -n target/release/wd25-ddc "$HOME/.local/bin/wd25-ddc"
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

To undo, disable the added control, restore the recorded profile settings and check the desired brightness on the monitor. Wait for pending commands to finish before removing the binary.

These are setup instructions for BetterDisplay 5.4.1. The integration has not been enabled or tested end to end.

[BetterDisplay Control Integration guide](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/control-integration/) · [Device Control Settings](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/settings/)
