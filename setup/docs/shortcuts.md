# Switch the Dell with a keyboard shortcut

[Install the shared script](../README.md#install-the-shared-script) on both Macs. Choose one trigger per Mac. These examples use **⌃⌥⌘J**. Check **System Settings → Keyboard → Keyboard Shortcuts** and remove any duplicate binding before switching between ChordRunner and Apple Shortcuts.

## ChordRunner

Use [ChordRunner](../../SETUP.md#set-up-chordrunner) with a supported USB Magic Keyboard. In **Script Shortcut**, choose `~/.local/bin/switch-dell-input`, record your shortcut, click **Save** and wait for **Listening**.

For locked switching, [approve the executable](../../chordrunner/README.md#allow-while-mac-is-locked) separately on each Mac. Anyone at that keyboard can then run it while you’re signed in and locked. If the approved file changes, ChordRunner blocks it even while unlocked until you review the new version or turn locked access off and save.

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
- Otherwise, if the USB device list contains `Dell Pro Dock WD25`, the script calls `wd25-ddc set input thunderbolt`. The CLI validates the dock and monitor.
- If neither is present or the Thunderbolt check fails, the script exits without selecting an input.

The separate `wd25-ddc toggle input` command reads the monitor’s current input. The keyboard shortcut chooses the destination from the cable connection, so pressing it twice on the same laptop selects the same source twice.

## Test and recover

**Eject shared drives and keep the joystick and power button within reach.** Start with both Macs awake and unlocked.

1. Press the shortcut once. Wait for the picture and shared keyboard to move.
2. Press it once on the receiving Mac. Confirm both picture and USB return.
3. If you enabled locked access, repeat with one Mac locked at a time.

If the command reports an error, check the selected input on the monitor. The Dell can switch even if the acknowledgement is lost. Do not repeat the command automatically.

| Symptom | What to check |
|---|---|
| The picture is black | Wake the selected Mac with its own keyboard or the shared keyboard once it moves. The script never switches back automatically. |
| DisplayPort needs a wake key only with the lid closed | Check for `Clamshell Sleep` in `pmset -g log` on the docked Mac. See [WD25 Awake](../../wd25-awake/README.md) for optional sleep protection. |
| The keyboard stayed behind | Check the Dell’s USB upstream assignment for DisplayPort and the USB cable between the WD25 and Dell. |
| You can switch away but can’t return | Unlock the receiving Mac and check its local script and active shortcut. If needed, select **Thunderbolt** or **DisplayPort** with the Dell joystick. |
| The docked Mac can’t switch | Check the [WD25 connection](../../wd25-ddc/README.md#check-the-connection). Even a read can interrupt video. |
| The Thunderbolt Mac can’t switch | Check that BetterDisplay is in `/Applications` and native DDC is on for the Dell. |
