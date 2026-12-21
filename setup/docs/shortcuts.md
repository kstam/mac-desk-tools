# Switch the Dell with a keyboard shortcut

[Install the shared script](../README.md#install-the-shared-script) on each Mac first. Choose one trigger per Mac. With ChordRunner, choose the installed executable in the settings window. For locked switching, [allow locked access](../../chordrunner/README.md#allow-while-mac-is-locked) on each Mac. Review and approve any changed switch script before using it again. The examples use **⌃⌥⌘J**. Check for conflicting bindings under **System Settings → Keyboard → Keyboard Shortcuts**.

## Apple Shortcuts for unlocked sessions

Use this option if you only need to switch while unlocked.

1. Open **Shortcuts**. Create or edit **Switch Screen Input**.
2. Add **Run Shell Script**, select **/bin/zsh** and enter this one line.

   ```zsh
   exec "$HOME/.local/bin/switch-dell-input"
   ```

3. In **Details → Add Keyboard Shortcut**, assign **⌃⌥⌘J** (Control–Option–Command–J).

On the tested Mac, **Allow Running When Locked** was enabled but the keyboard shortcut didn’t fire at the lock screen.

## What a keypress does

The script checks the connection on the Mac receiving the keypress. It makes a single selection, even if the other Mac is asleep.

- If the Thunderbolt device list contains `U4025QW`, BetterDisplay selects DisplayPort (15). Other Thunderbolt devices alone do not match.
- Otherwise, if the USB device list contains `Dell Pro Dock WD25`, the script calls `wd25-ddc set input thunderbolt`. The helper validates the dock and monitor.
- If neither is present, the script exits with an error and sends no input command.

The separate `wd25-ddc toggle input` command reads the monitor’s current input. The keyboard shortcut chooses the destination from the cable connection, so pressing it twice on the same laptop selects the same source twice.

## Test and recover

Eject shared drives and keep the Dell joystick within reach. Verify a round trip while both Macs are unlocked before testing one locked Mac at a time. Wait for the keyboard to move before pressing the shortcut again.

| Symptom | What to check |
|---|---|
| The picture is black | Wake the selected Mac with its own keyboard or the shared keyboard once it moves. The script never switches back automatically. |
| DisplayPort needs a wake key only with the lid closed | Check for `Clamshell Sleep` in `pmset -g log` on the docked Mac. See [WD25 Awake](../../wd25-awake/README.md) for optional sleep protection. |
| The keyboard stayed behind | Check the Dell’s USB upstream assignment for DisplayPort and the USB cable between the WD25 and Dell. |
| You can switch away but can’t return | Unlock the receiving Mac and check its local script and active shortcut. If needed, select **Thunderbolt** or **DisplayPort** with the Dell joystick. |
| The docked Mac can’t switch | Run `"$HOME/.local/bin/wd25-ddc" status` on that Mac. On direct Thunderbolt, check BetterDisplay’s native DDC setting instead. |
