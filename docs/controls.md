# WD25 command reference

Run these commands on the Mac connected through the WD25, even when the Dell shows the other computer. For direct Thunderbolt, use [BetterDisplay and the shared shortcut](shortcuts.md). Follow the [installation instructions](../README.md#quick-setup) first.

## Check the connection

```sh
export PATH="$HOME/.local/bin:$PATH"
wd25-ddc --help
wd25-ddc status
wd25-ddc capabilities
wd25-ddc get brightness
wd25-ddc get contrast
wd25-ddc get volume
wd25-ddc get input --name
```

`status` verifies the dock, connected output, Dell identity and a live input read. `capabilities` queries the panel and shows the controls this CLI recognizes. `capabilities --raw` prints the full monitor string. Capabilities reads take several seconds and hold the same lock as regular commands. Use them for diagnosis, outside slider actions.

Numeric getters and verified level changes print one integer. Use `get input --name` for the selected source or plain `get input` for the raw 16-bit VCP 0x60 value. Named settings exit quietly after the dock acknowledges the request. Check them with a separate getter as needed. Failures exit nonzero with diagnostics on stderr.

## Switch inputs

**Eject shared USB drives first.** The Dell’s KVM mapping determines which peripherals follow the picture. Choose one command.

```sh
wd25-ddc set input dp
wd25-ddc set input thunderbolt
wd25-ddc set input hdmi
wd25-ddc toggle input
wd25-ddc get input --name
```

| Dell source | Connection | Value written | Raw readback |
|---|---|---|---|
| DisplayPort | WD25 dock | 15 (0x0F) | 3855 (0x0F0F) |
| Thunderbolt | Direct cable | 25 (0x19) | 3865 (0x0F19) |

The Dell also advertises HDMI (0x11). Select it explicitly. Toggle only switches between DP and Thunderbolt, and refuses HDMI and unrecognized values.

An explicit selection sends one Set VCP command. Toggle reads the current source once and sends one selection. Both exit quietly after the dock acknowledges the request and the helper verifies that the dock is idle. Run `get input` separately to check the selected source. If the dock loses the acknowledgement the switch may still have happened.

The target Mac can be asleep. A black screen is expected until you wake it, for example by pressing a key after the keyboard has switched over. The helper never wakes a Mac, waits for video, repeats an input command or switches back automatically. The monitor's own automatic source selection settings still apply. The Mac running the command needs to be awake and able to reach the WD25.

## Supported controls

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
