# wd25-ddc

Control a Dell U4025QW through a Dell Pro Dock WD25 on Apple silicon. The Rust CLI sends DDC/CI commands over DisplayPort sideband. Use it on its own for brightness, volume and other controls, or set up **⌃⌥⌘K** on two Macs to switch the Dell’s picture and shared USB devices together.

| How this Mac connects | What controls the Dell | What ⌃⌥⌘K selects |
|---|---|---|
| Mac → WD25 → Dell DisplayPort | `wd25-ddc` | Thunderbolt |
| Mac → Dell Thunderbolt | BetterDisplay native DDC | DisplayPort (WD25) |

## Quick setup

### 1. Install before docking

You can prepare both Macs without the dock. With stable Rust and Xcode Command Line Tools installed, run these commands from the repository root on each Mac that may use the WD25.

```sh
cargo install --locked --path . --root "$HOME/.local"
"$HOME/.local/bin/wd25-ddc" --version
```

If Homebrew’s `rustup` is outside your PATH, run `export PATH="$(brew --prefix rustup)/bin:$PATH"` first. **Upgrade 0.2.0 before issuing any monitor commands.** That version could briefly blank the screen during a read.

For the two-Mac setup, install [BetterDisplay](https://betterdisplay.pro/) in `/Applications` on each Mac that may connect directly. If you swap cables, install both tools on both Macs.

For **⌃⌥⌘K** on the lock screen, [install Karabiner-Elements and approve its setup prompts](docs/shortcuts.md#karabiner-elements-for-locked-sessions) on **both Macs**. Select the desired profile, then preview the rule on each Mac. No dock is needed.

```sh
./scripts/setup-karabiner.sh --dry-run
```

If the preview shows the changes you want, run `./scripts/setup-karabiner.sh --apply`.

For unlocked sessions you can use [Apple Shortcuts](docs/shortcuts.md#apple-shortcuts-for-unlocked-sessions) instead. Switching from a locked Thunderbolt Mac to the WD25 was verified. The reverse direction from a locked Mac still needs testing.

### 2. Connect the Dell

- Connect the WD25 to the Dell with DisplayPort for video and a USB upstream cable for the KVM. Connect the dock’s host cable to the first Mac.
- Connect the second Mac directly to the Dell’s Thunderbolt upstream port. Plug the shared keyboard, mouse and webcam into the Dell.
- In the Dell’s joystick menu, enable **Others → DDC/CI** and assign the dock’s USB upstream connection to **DisplayPort** in the KVM settings.

### 3. Check each connection

**WD25 Mac** — Verify the dock, monitor and current input without changing a setting.

```sh
"$HOME/.local/bin/wd25-ddc" status
"$HOME/.local/bin/wd25-ddc" get brightness
```

**Direct Thunderbolt Mac** — In BetterDisplay, enable **Settings → Displays → DELL U4025QW → Device Control → DDC Control**. Skip the WD25 installer on a Mac that always connects directly.

### 4. Switch between Macs

**Eject shared USB drives first.** Start with both Macs awake and unlocked. Press **⌃⌥⌘K** once, wait for the keyboard to move, then press it on the receiving Mac to return. A sleeping Mac may need a keypress to wake. If you can’t switch back, use the Dell joystick’s **Input Source** menu.

### Optional BetterDisplay sliders on the WD25

The shortcut works independently of the [BetterDisplay installer](docs/betterdisplay.md#automatic-setup). To add hardware sliders and input buttons, install BetterDisplay on the docked Mac. **Both `--dry-run` and `--apply` require this Mac on the WD25 and the Dell on the dock’s DisplayPort output.** Open BetterDisplay once while docked to save its profile.

```sh
./scripts/setup-betterdisplay.sh --dry-run
```

If the preview reports zero changes, you’re done. Otherwise, review the changes, quit BetterDisplay, keep the dock connected and run `./scripts/setup-betterdisplay.sh --apply`. Reopen BetterDisplay afterward.

## Guides

- [Keyboard shortcuts](docs/shortcuts.md) — Karabiner, Apple Shortcuts and recovery if the keyboard moves.
- [BetterDisplay](docs/betterdisplay.md) — automatic setup, manual controls and uninstall.
- [CLI reference](docs/controls.md) — inputs, levels, color, picture-by-picture and power.
- [Development](docs/development.md) — repository layout, offline tests, compatibility and protocol safeguards.
- [Hardware test notes](docs/hardware-tests.md) — verified behavior and limitations by version.
