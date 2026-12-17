# Switch the Dell with ⌃⌥⌘K

[Quick setup](../README.md#quick-setup) covers the cables, Rust helper and BetterDisplay. Set up the shortcut **on each Mac**, including the one you switch back from. You can do this before docking.

Choose one trigger per Mac. If **⌃⌥⌘K** is already assigned, check the existing binding before adding a second one. An old Automator Quick Action may appear in **System Settings → Keyboard → Keyboard Shortcuts → Services → General**.

## Karabiner-Elements for locked sessions

This setup was tested on a signed-in, locked Mac connected over Thunderbolt. The [hardware notes](hardware-tests.md) describe the limits of that test. Set up and verify each Mac separately. A sleeping Mac must wake before it can run a command.

Install [Karabiner-Elements](https://karabiner-elements.pqrs.org/) and complete its setup prompts. macOS requires approval for background services, the virtual keyboard driver and keyboard access.

### Automatic setup

Select the profile you want to use in Karabiner. Run these commands from the repository root on each Mac. **No dock or monitor is required.** The installer needs Python 3 from Xcode Command Line Tools. You can leave BetterDisplay closed.

```sh
./scripts/setup-karabiner.sh --dry-run
```

Check the selected profile and proposed changes. A preview is the default and writes nothing. If the preview reports that the shortcut is already configured, you’re done. Otherwise apply the changes.

```sh
./scripts/setup-karabiner.sh --apply
```

The installer copies [the switching script](../scripts/switch-dell-input) to `~/.local/bin/switch-dell-input` and adds the [rule](../config/karabiner-switch-dell-input.json) directly to the selected profile in `~/.config/karabiner/karabiner.json`. It leaves other profiles, Apple Shortcuts and BetterDisplay alone. It never sends a monitor command.

- Look for **Switch Dell input (Control + Option + Command + K) [wd25-ddc]** under **Complex Modifications**. A matching manual rule keeps its original name.
- The installer stops if it finds a different switch script or an overlapping K binding in the selected profile’s complex modifications. Review the conflict before retrying. It cannot detect bindings owned by other apps.
- Before each profile edit it saves a private copy of the configuration under `~/Library/Application Support/wd25-ddc/karabiner/`. Keep these files local.

### Remove the managed rule

Select the same profile and preview removal. The shared executable remains available to Apple Shortcuts and other profiles. The installer leaves manual rules in place and refuses to remove an edited rule.

```sh
./scripts/setup-karabiner.sh --uninstall --dry-run
```

To confirm removal, run `./scripts/setup-karabiner.sh --uninstall --apply`.

### Manual alternative

1. [Install the shared script](#install-the-shared-script) if needed.
2. Copy the [predefined rule](../config/karabiner-switch-dell-input.json) into Karabiner’s rule library. This leaves your active profile unchanged until you enable the rule.

   ```sh
   rules="$HOME/.config/karabiner/assets/complex_modifications"
   mkdir -p "$rules"
   install -m 644 config/karabiner-switch-dell-input.json "$rules/"
   ```

3. In the profile you use, choose **Complex Modifications → Add predefined rule**. Find **Switch Dell input (Control + Option + Command + K)** and click **Enable**. If it’s already active, skip this step.

To undo a manual setup, remove the rule from **Complex Modifications**. The script can stay installed for Apple Shortcuts. See Karabiner’s [rule locations](https://karabiner-elements.pqrs.org/docs/json/location/) and [shell command reference](https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/to/shell-command/).

## Apple Shortcuts for unlocked sessions

[Install the shared script](#install-the-shared-script) first. If Karabiner already uses the same key combination, you can skip Apple Shortcuts.

1. Open **Shortcuts**. Create or edit **Switch Screen Input**.
2. Add **Run Shell Script**, select **/bin/zsh** and enter this one line.

   ```zsh
   exec "$HOME/.local/bin/switch-dell-input"
   ```

3. In **Details → Add Keyboard Shortcut**, assign **⌃⌥⌘K** (Control–Option–Command–K).

On the tested Mac, **Allow Running When Locked** was enabled but the keyboard shortcut didn’t fire at the lock screen.

## Install the shared script

Run from the repository root on both Macs. This copies [the switching script](../scripts/switch-dell-input) to a stable path. Repeating the command replaces the installed copy.

```sh
mkdir -p "$HOME/.local/bin"
install -m 755 scripts/switch-dell-input "$HOME/.local/bin/switch-dell-input"
```

## What a keypress does

The script checks the connection on the Mac receiving the keypress. It makes a single selection, even if the other Mac is asleep.

- If the Thunderbolt device list contains `U4025QW`, BetterDisplay selects DisplayPort (15). Other Thunderbolt devices alone do not match.
- Otherwise, if the USB device list contains `Dell Pro Dock WD25`, the script calls `wd25-ddc set input thunderbolt`. The helper validates the dock and monitor.
- If neither is present, the script exits with an error and sends no input command.

The separate [CLI toggle](controls.md#switch-inputs) reads the monitor’s current input. The keyboard shortcut chooses the destination from the cable connection, so pressing it twice on the same laptop selects the same source twice.

## Test and recover

Eject shared drives and keep the Dell joystick within reach. Verify a round trip while both Macs are unlocked before testing one locked Mac at a time. Wait for the keyboard to move before pressing the shortcut again.

| Symptom | What to check |
|---|---|
| The picture is black | Wake the selected Mac with its own keyboard or the shared keyboard once it moves. The script never switches back automatically. |
| The keyboard stayed behind | Check the Dell’s USB upstream assignment for DisplayPort and the USB cable between the WD25 and Dell. |
| You can switch away but can’t return | Unlock the receiving Mac and check its local script and active shortcut. If needed, select **Thunderbolt** or **DisplayPort** with the Dell joystick. |
| The docked Mac can’t switch | Run `"$HOME/.local/bin/wd25-ddc" status` on that Mac. On direct Thunderbolt, check BetterDisplay’s native DDC setting instead. |
