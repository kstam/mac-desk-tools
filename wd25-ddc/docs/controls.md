# WD25 command reference

Run these commands on the Mac connected through the WD25, even when the Dell shows the other computer. For direct Thunderbolt, use native DDC in BetterDisplay. Follow the [installation instructions](../README.md#install) first.

## Check the connection

The examples assume `~/.local/bin` is on your `PATH`. Use `wd25-ddc --help` or `wd25-ddc --version` without a dock. **Even a read can interrupt video.** Keep the Dell joystick accessible.

| Question | Command |
|---|---|
| Can the Mac reach the Dell through the dock? | `wd25-ddc status` |
| Which input is selected? | `wd25-ddc get input --name` |
| What is the current hardware brightness? | `wd25-ddc get brightness` |
| Which controls does the panel report? | `wd25-ddc capabilities` |
| What is the full monitor capability string? | `wd25-ddc capabilities --raw` |

Capability queries hold the same lock as other commands for several seconds. Use them for diagnosis, outside slider actions.

## Switch inputs

**Eject shared USB drives first.** Confirm you can recover with the joystick or power button. The Dell’s KVM mapping determines which peripherals follow the picture. Choose one command and wait for the picture and USB devices to move.

| Destination | Command | VCP 0x60 write | Observed raw readback |
|---|---|---|---|
| WD25 DisplayPort | `wd25-ddc set input dp` | 15 (0x0F) | 3855 (0x0F0F) |
| Direct Thunderbolt | `wd25-ddc set input thunderbolt` | 25 (0x19) | 3865 (0x0F19) |
| HDMI | `wd25-ddc set input hdmi` | 17 (0x11) | Untested |

An explicit selection sends one command. To alternate between DisplayPort and Thunderbolt, run `wd25-ddc toggle input`. It reads the current source once and selects the other one. It refuses HDMI and unknown sources.

The [shared keyboard shortcut](../../setup/docs/shortcuts.md#what-a-keypress-does) chooses by cable instead.

**If the command fails, check the selected input before doing anything else.** An acknowledgement can be lost after a successful switch. Check the joystick menu or run `wd25-ddc get input --name` separately. For the raw 16-bit value, omit `--name`.

If the screen stays black, wake the selected Mac after the keyboard moves. The CLI never wakes a Mac, waits for video, retries a switch or switches back. The monitor’s automatic source selection settings still apply.

## Supported controls

| Command after `set` | Values | Notes |
|---|---|---|
| `brightness`, `contrast`, `volume`, `sharpness` | 0–100 | Whole numbers only |
| `red`, `green`, `blue` | 0–100 | Changing a gain selected the `user2` preset on the test panel |
| `preset` | `srgb`, `5000k`, `6500k`, `7500k`, `9300k`, `user1`, `user2` | MCCS preset codes |
| `pbp` | `off`, `50:50`, `80:20`, `20:80`, `75:25`, `25:75` | Dell-specific layout, main image first |
| `sub-input` | `dp`, `thunderbolt`, `hdmi` | Secondary source, leaves layout alone |
| `power` | `on`, `off`, `standby` | Standby requires explicit advertisement |
| `mute` | `on`, `off` | Requires advertised native mute |

### Read values and handle errors

Use `wd25-ddc get CONTROL` for a number. For named controls, add `--name`, for example `wd25-ddc get preset --name`. An unknown name returns an error. An unrecognized mute response fails in both formats.

Numeric reads and verified level writes print one integer. Named writes succeed quietly after acknowledgement and final dock checks. Use a separate read to verify the panel state. Failures exit nonzero with diagnostics on stderr.

### Layout, power and mute

**Eject shared drives and check that you can use the joystick or power button before changing layout or power.** These operations can interrupt video or move USB devices.

- **Picture-by-picture.** `pbp` and `sub-input` are experimental Dell extensions. Wait for the display to reconnect after changing the layout. The [display identifier can change](hardware-tests.md#individual-hardware-tests-on-2026-12-14).
- **Power.** The tested panel advertises D6 values 01, 04 and 05. The CLI permits on (01) and DPMS off (04). It never writes 05. The panel can stop answering DDC after a power change. You may need the physical power button.
- **Mute and standby.** The CLI checks capabilities before either write. The tested panel advertised neither standby (02) nor native mute (8D). Use [BetterDisplay’s volume-only mute](../../setup/docs/betterdisplay.md#other-sliders-and-mute) instead.

## Level changes

Each level change is checked by reading the value back. A failed acknowledgement or readback can still mean the setting changed. Check the panel before repeating a failed write.

For example, `wd25-ddc set brightness 65` sets the hardware brightness and prints `65` after verification. Use the same syntax for the other level controls.

### Brightness recovery test

The optional `wd25-ddc test brightness` requires a starting brightness of 100. It sets 90, checks it, then attempts to restore and verify 100 even if the first write reports an error. Do not unplug the dock, change inputs or put the Mac to sleep during a transaction. A disconnect, forced kill or driver failure can prevent cleanup. If recovery fails, reconnect the dock and check brightness using the monitor joystick.
