# wd25-ddc

Control a Dell U4025QW through a Dell Pro Dock WD25 on Apple silicon.

## Quick setup

Connect one Mac directly over Thunderbolt and the other through the WD25 over DisplayPort. On the Dell, enable **Others → DDC/CI** and map the dock's USB upstream cable to DisplayPort in the KVM settings.

**1. Install on both Macs.** With stable Rust and Xcode Command Line Tools installed, run from the repo root.

```sh
cargo install --locked --path . --root "$HOME/.local"
"$HOME/.local/bin/wd25-ddc" --version
```

On the docked Mac, run `"$HOME/.local/bin/wd25-ddc" status` to verify the connection.

**2. Configure BetterDisplay.** Install BetterDisplay in `/Applications`. On each Mac, enable **Settings → Displays → DELL U4025QW → Device Control → DDC Control** when directly connected. Clear any existing **⌃⌥⌘K** binding.

For optional [BetterDisplay controls through the WD25](BetterDisplay.md#automatic-setup), open BetterDisplay once with the Dell docked, then preview the setup on that Mac.

```sh
./scripts/setup-betterdisplay.sh --dry-run
```

If the preview shows changes you want, quit BetterDisplay, run `./scripts/setup-betterdisplay.sh --apply` and reopen the app. The shared input shortcut below works independently.

**3. Create the shortcut on both Macs.** In Apple Shortcuts, create **Switch Dell Input → Run Shell Script**, choose **/bin/zsh** and paste this script.

```zsh
#!/bin/zsh
tb=$(/usr/sbin/system_profiler SPThunderboltDataType) || exit 1

if [[ "$tb" == *U4025QW* ]]; then
    exec /Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay \
        set '-productName=DELL U4025QW' -ddc -vcp=inputSelect -value=15
elif /usr/sbin/ioreg -p IOUSB -w0 | /usr/bin/grep -qi 'Dell Pro Dock WD25'; then
    exec "$HOME/.local/bin/wd25-ddc" set input thunderbolt
else
    echo "No Dell U4025QW on Thunderbolt or WD25 dock detected." >&2
    exit 1
fi
```

If the Thunderbolt device list includes `U4025QW`, BetterDisplay selects DisplayPort. Otherwise, the shortcut checks for `Dell Pro Dock WD25` on USB before asking the helper to select Thunderbolt. If neither matches, it exits without sending a command.

In **Details → Add Keyboard Shortcut**, assign **⌃⌥⌘K** (Control–Option–Command–K). Wake both Macs and eject shared drives. Press once to switch, then again after the keyboard moves to switch back. Either cable can use any compatible USB-C port.

## Compatibility

Starting with **0.2.2**, the helper checks for the required IOKit functions and devices at runtime. It has no macOS version or Mac model allowlist. Hardware and firmware revisions of the WD25's Synaptics VMM8431 can vary between runs. The controller identity, required capability and U4025QW EDID checks still apply.

Starting with **0.2.3**, the same Dell can report different product codes across inputs and layouts. The helper accepts a new code when the local EDID has a valid base-block checksum, the Dell vendor ID and a monitor name descriptor identifying `DELL U4025QW`. If the name is absent, only previously observed codes are accepted (DEL4308, DEL4310, DEL4312–DEL4316 and DEL4318). An explicit conflicting model name is rejected.

The product code identifies the display, not the transport. For example, the directly connected M2 reported DEL4308. Recognizing it does not provide a WD25 on that connection. Keep native DDC enabled in BetterDisplay for the direct Thunderbolt profile and use the helper only for the docked profile.

The transport uses private IOKit functions. Apple could change their signatures or behavior even if their names stay the same. The physical test machine was an M4 Max on macOS 27.0.1. Other Apple silicon Macs and system versions need a local check. After an update or moving the dock, run `wd25-ddc status` first. It checks the connection and reads the selected input without changing monitor settings.

**Use 0.2.1 or later on this dock.** Version 0.2.0 could briefly blank the Dell during a simple read. Check the installed version with `wd25-ddc --version` before running hardware commands. Version 0.2.1 leaves the dock’s display mode alone.

## Build and read

Use a recent stable Rust toolchain and Apple's command line tools. For Homebrew's keg-only rustup, first run `export PATH="$(brew --prefix rustup)/bin:$PATH"` in the build shell.

```sh
cargo build --release --locked
mkdir -p "$HOME/.local/bin"
install -m 755 target/release/wd25-ddc "$HOME/.local/bin/wd25-ddc"
wd25-ddc status
wd25-ddc capabilities
wd25-ddc get brightness
wd25-ddc get contrast
wd25-ddc get volume
wd25-ddc get input
```

The install command replaces any existing `~/.local/bin/wd25-ddc`. Use the full path if the directory is outside your shell's PATH. Run `wd25-ddc --help` for syntax.

`status` verifies the dock, connected output, Dell identity and a live input read. `capabilities` queries the panel and shows the controls this CLI recognizes. `capabilities --raw` prints the full monitor string. Capabilities reads take several seconds and hold the same lock as regular commands. Use them for diagnosis, outside slider actions.

Numeric getters and verified level changes print one integer. Use `get input --name` for the selected source or plain `get input` for the raw 16-bit VCP 0x60 value. Named settings exit quietly after the dock acknowledges the request. Check them with a separate getter as needed. Failures exit nonzero with diagnostics on stderr.

## Switch inputs

Run these commands on the Mac attached to the WD25, even when the other Mac is visible. Each line is an alternative.

```sh
wd25-ddc set input dp
wd25-ddc set input thunderbolt
wd25-ddc set input hdmi
wd25-ddc toggle input
wd25-ddc get input --name
```

| Dell source | Mac in the tested setup | Value written | Raw readback |
|---|---|---|---|
| DisplayPort | M4 via WD25 | 0x0F | 3855 (0x0F0F) |
| Thunderbolt | M2 direct | 0x19 | 3865 (0x0F19) |

The Dell also advertises HDMI (0x11). Select it explicitly. Toggle only switches between DP and Thunderbolt, and refuses HDMI and unrecognized values. The monitor's existing USB mapping determines which peripherals follow the picture. Switching can disconnect USB storage, so finish transfers and eject shared drives first.

An explicit selection sends one Set VCP command. Toggle reads the current source once and sends one selection. Both exit quietly after the dock acknowledges the request and the helper verifies that the dock is idle. Run `get input` separately to check the selected source. If the dock loses the acknowledgement the switch may still have happened.

The target Mac can be asleep. A black screen is expected until you wake it, for example by pressing a key after the keyboard has switched over. The helper never wakes a Mac, waits for video, repeats an input command or switches back automatically. The monitor's own automatic source selection settings still apply. The Mac running the command needs to be awake and able to reach the WD25.

## Controls

| Command after `set` | Values | Notes |
|---|---|---|
| `brightness`, `contrast`, `volume`, `sharpness` | 0–100 | Whole numbers only |
| `red`, `green`, `blue` | 0–100 | RGB gain, selecting a gain changed the preset to `user2` on the test panel |
| `preset` | `srgb`, `5000k`, `6500k`, `7500k`, `9300k`, `user1`, `user2` | MCCS preset codes |
| `pbp` | `off`, `50:50`, `80:20`, `20:80`, `75:25`, `25:75` | Dell-specific layout, main image first |
| `sub-input` | `dp`, `thunderbolt`, `hdmi` | Secondary source, leaves layout alone |
| `power` | `on`, `off`, `standby` | Standby requires explicit advertisement |
| `mute` | `on`, `off` | Requires advertised native mute |

For named controls use `get preset --name`, `get pbp --name`, `get sub-input --name`, `get power --name` or `get mute --name`. Unknown named states return an error. Use the numeric getter for diagnostics. An unrecognized mute response is an error in either format.

**On the tested U4025QW** the monitor advertises D6 values 01, 04 and 05. The helper allows explicit on (01) and DPMS off (04). It refuses standby (02) unless advertised, and never sends the write-only power-off value 05. The panel can stop answering DDC after power changes. Be prepared to turn it on manually. It omits native mute (8D) and returned a nonstandard mute state. Use BetterDisplay's volume-only mute option. The CLI checks capabilities before any standby or native mute write and never substitutes a different control.

PBP and sub-input are experimental Dell extensions. Changing the layout can renegotiate video or move USB devices. The CLI sends only the specified request.

## Level changes

Each level change is checked by reading the value back. A failed acknowledgement or readback can still mean the setting changed. Check the panel before repeating a failed write.

```sh
wd25-ddc set brightness 65
wd25-ddc set contrast 75
wd25-ddc set volume 40
```

The optional `wd25-ddc test brightness` requires a starting brightness of 100. It sets 90, checks it, then attempts to restore and verify 100 even if the first write reports an error. Do not unplug the dock, change inputs or put the Mac to sleep during a transaction. A disconnect, forced kill or driver failure can prevent cleanup. If recovery fails, reconnect the dock and check brightness using the monitor joystick.

[BetterDisplay setup](BetterDisplay.md) covers the brightness slider and keys. Building and running the CLI leaves BetterDisplay preferences alone.

## Transport and safeguards

1. Serialize access with a per-user file lock shared with the original Python helper. Require one active DisplayPort service and one external DP proxy. Identify the display from EDID. Check the branch vendor and device ID (`90cc2453594e418431`) and the MST capability bit. Ignore unrelated capability flags. Require the full branch identity including revision bytes to stay stable during the operation.
2. Require idle message flags and MSTM_CTRL (DPCD 0x111) at zero. Send sideband messages directly at zero. The IOKit write allowlist rejects every write to MSTM_CTRL. Even a read writes request packets and acknowledges replies.
3. Use LINK_ADDRESS to locate the sole connected output, then read its 12-byte EDID prefix over remote I²C. Require the downstream Dell vendor and product code to match the validated local EDID before sending VCP commands. Validate sequence numbers, fragment checksums, port acknowledgements and DDC checksums.
4. Check MSTM_CTRL before each request. After success or failure, verify the branch, control register and idle flags through the original handle. If the mode changes externally, fail without trying to change it back. Defer ordinary termination signals through verification.

No firmware flashing, login agent, global key listener, second Mac relay or privileged installation is required. The dock's ability to forward these messages does not establish why ordinary macOS DDC fails.

## Verification

```sh
cargo fmt --check
cargo clippy --all-targets --locked -- -D warnings
cargo test --locked
```

These tests use wire vectors and a simulated dock.

The 0.2.2 release build also completed a live `status` read on the M4 through the WD25 while the Dell showed Thunderbolt. It reported port 2 and input 0x0F19, with no HDCP reset in the observation window. Alternate controller revisions and capability flags were tested in simulation.

### WD25 blackout investigation, 2026-12-14

With 0.2.0, a single brightness query coincided with an HDCP reset and a user-confirmed blackout. With MSTM_CTRL left at zero, a discovery probe identified port 2 and a separate brightness query returned 75. The user observed no blackout during either check. The 0.2.1 release build also read 75. macOS logged DisplayPort interrupts during all three checks with no HDCP reset. The following 0.2.1 writes were then checked individually with the M4 on DisplayPort. The user confirmed visible changes without unexpected flashing. Each level was restored and verified with no HDCP resets.

| Control | Hardware readbacks |
|---|---|
| Brightness | 75 → 45 → 75 |
| Contrast | 75 → 55 → 75 |
| Volume | 50 → 30 → 50 |
| Sharpness | 50 → 30 → 50 |

The user also confirmed the DisplayPort → Thunderbolt → DisplayPort round trip. The M4 lost and regained the keyboard, trackpad and webcam. HDCP renegotiated on return. The first input read after switching back failed with an invalid reply. A separate read confirmed DisplayPort. No input command was repeated. Changes to input, power and layout can still interrupt video.

### Earlier hardware results through 0.2.0

Hardware checks on one M4 Max with a WD25 and U4025QW verified brightness 100 → 90 → 100, contrast 75, volume 50 and raw input 3865. Live reads also returned sharpness 50, RGB gains 100, preset 6500 K, PBP off, secondary source DP and power on. The original helper independently confirmed brightness 100 and the dock's control and message registers read zero. The connection reported 5120 × 2160 at 120 Hz, 10-bit full-range RGB SDR. Three timed brightness reads per implementation gave medians of 271 ms for Rust and 320 ms for Python on this setup. Recheck after hardware or software changes.

The M4 could send commands through the WD25 even with Thunderbolt selected. Hardware testing showed a black screen when selecting the sleeping M4. With the display awake, the user confirmed the M2 → M4 → M2 round trip. The M4 saw the keyboard, trackpad and webcam arrive on DP and leave on Thunderbolt. During testing an early readback still showed DP and a second Thunderbolt command was issued. The final implementation leaves verification and any further selection to the user.

### Individual hardware tests on 2026-12-14

| Control | Observed sequence | Result |
|---|---|---|
| Contrast | 75 → 74 → 75 | Verified |
| Volume | 50 → 48 → 50 | Verified |
| Sharpness | 50 → 40 → 50 | Separate read confirmed the change after an invalid immediate reply |
| Color preset | 6500 K → 7500 K → 6500 K | Verified |
| Red, green, blue separately | 100 → 99 → 100 | Separate reads confirmed each change. Each gain write also selected user2. Setting the gain back did not restore the preset, so the test explicitly restored 6500 K each time. |
| Power | off → on → off | Verified using D6. Power on alone subsequently did not restore the picture. Explicitly reselecting Thunderbolt restored the 120 Hz signal. |
| Secondary input | DP → DP | Acknowledged and read back. A different secondary source was not tested. |

PBP changes the EDID product code. All five layouts were selected individually and returned to off, with Thunderbolt primary and DP secondary. The DP-side IDs were DEL4312 (80:20), DEL4313 (20:80), DEL4314 (25:75), DEL4315 (75:25) and DEL4316 (50:50). A temporary build matching each observed ID verified and restored the split during discovery. The corrected installed helper then completed off → 50:50 → off using both IDs. Wait for the display to re-enumerate before sending another command.

HDMI was excluded. The monitor did not advertise native mute or standby, so neither was written. An invalid DDC reply is inconclusive. Check the actual value separately before deciding whether to send another command.

## References

- [DockDesk's WD19S sideband investigation](https://github.com/chdominguez/DockDesk/blob/main/docs/research-notes.md)
- [Linux DRM DisplayPort sideband message layout and CRC handling](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/display/drm_dp_mst_topology.c)
- [MCCS feature encodings used by ddcutil](https://github.com/rockowitz/ddcutil/blob/master/src/vcp/vcp_feature_codes.c)
- [U4025QW PBP and secondary input observations](https://gist.github.com/shsw228/77c5ec59e5c48c46f36bb8a5a7a25b49)
