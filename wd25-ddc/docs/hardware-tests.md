# Hardware test notes

These observations cover a Dell U4025QW and WD25 on one M4 Max. The most recent live build documented here is 0.2.2. This checkout builds 0.2.3. For day-to-day use, follow the [installation guide](../README.md#install) and [command reference](controls.md).

| Observation | What it means for testing |
|---|---|
| A read on 0.2.0 coincided with a blackout. | Upgrade before sending monitor commands. |
| A switch succeeded despite an invalid first readback. | Check the selected input separately. Never repeat the switch automatically. |
| Selecting a sleeping Mac produced a black screen. | Wake the selected Mac after the shared keyboard moves. |
| Layout and RGB changes affected other settings. | Check the display identity after a layout change and the color preset after a gain change. |

The following sections record past results. Before any new input, layout or power test, eject shared drives and make sure you can recover with the joystick or power button.

## WD25 helper 0.2.2

The 0.2.2 release build completed a live `status` read on the M4 through the WD25 while the Dell showed Thunderbolt. It reported port 2 and input 0x0F19, with no HDCP reset in the observation window. Alternate controller revisions and capability flags were tested in simulation.

## WD25 blackout investigation, 2026-12-14

With 0.2.0, a single brightness query coincided with an HDCP reset and a user-confirmed blackout.

With `MSTM_CTRL` left at zero, a discovery probe identified port 2 and a separate brightness query returned 75. The user observed no blackout during either check. The 0.2.1 release build also read 75. macOS logged DisplayPort interrupts during all three checks with no HDCP reset.

The following 0.2.1 writes were then checked individually with the M4 on DisplayPort. The user confirmed visible changes without unexpected flashing. Each level was restored and verified with no HDCP resets.

| Control | Hardware readbacks |
|---|---|
| Brightness | 75 → 45 → 75 |
| Contrast | 75 → 55 → 75 |
| Volume | 50 → 30 → 50 |
| Sharpness | 50 → 30 → 50 |

The user also confirmed the DisplayPort → Thunderbolt → DisplayPort round trip. The M4 lost and regained the keyboard, trackpad and webcam. HDCP renegotiated on return. The first input read after switching back failed with an invalid reply. A separate read confirmed DisplayPort. No input command was repeated. Changes to input, power and layout can still interrupt video.

## Earlier hardware results through 0.2.0

Hardware checks on one M4 Max with a WD25 and U4025QW verified brightness 100 → 90 → 100, contrast 75, volume 50 and raw input 3865. Live reads also returned sharpness 50, RGB gains 100, preset 6500 K, PBP off, secondary source DP and power on. The original helper independently confirmed brightness 100 and the dock's control and message registers read zero. The connection reported 5120 × 2160 at 120 Hz, 10-bit full-range RGB SDR. Three timed brightness reads per implementation gave medians of 271 ms for Rust and 320 ms for Python on this setup. Recheck after hardware or software changes.

The M4 could send commands through the WD25 even with Thunderbolt selected. Hardware testing showed a black screen when selecting the sleeping M4. With the display awake, the user confirmed the M2 → M4 → M2 round trip. The M4 saw the keyboard, trackpad and webcam arrive on DP and leave on Thunderbolt. During testing an early readback still showed DP and a second Thunderbolt command was issued. The final implementation leaves verification and any further selection to the user.

## Individual hardware tests on 2026-12-14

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
