# DisplayPort sideband transport

`wd25-ddc` sends DDC/CI requests through the WD25’s DisplayPort branch using private IOKit functions. This page describes what the CLI checks before and after each operation. For commands, see [the user guide](../README.md#check-the-connection).

## Hardware support

Use a native Apple silicon build. The [hardware tests](hardware-tests.md) used an M4 Max running macOS 27.0.1. Other Macs, OS releases and dock firmware need a local check. Private IOKit functions can change even when their names stay the same.

**Check `wd25-ddc --version` before contacting the monitor.** Upgrade 0.2.0 first. That build could briefly blank the Dell during a read. After updating or moving the dock, [check the connection](../README.md#check-the-connection). Even `status` sends packets over the display link.

### How the CLI identifies the hardware

The CLI checks the required IOKit functions and devices at runtime. It accepts different hardware and firmware revisions of the WD25’s Synaptics VMM8431 controller. It requires the controller identity and MST capability, and the revision must stay stable during a command.

The monitor’s identification data (EDID) can change with the input or [picture-by-picture layout](hardware-tests.md#individual-hardware-tests-on-2026-12-14). The CLI verifies the Dell vendor ID, then checks the monitor name if a complete base block is available.

| Name in the local EDID | Product code rule |
|---|---|
| `DELL U4025QW` | Require a valid base-block checksum. Accept new and known product codes. |
| Absent or incomplete base block | Accept only DEL4308, DEL4310, DEL4312 through DEL4316 or DEL4318. |
| Another model | Reject the display, even if the code is familiar. |

## Transport and safeguards

1. Serialize access with a per-user file lock. Require one active DisplayPort service and one external DP proxy. Identify the display from EDID. Check the branch vendor and device ID (`90cc2453594e418431`) and the MST capability bit. Ignore unrelated capability flags. Require the full branch identity including revision bytes to stay stable during the operation.
2. Require idle message flags and MSTM_CTRL (DPCD 0x111) at zero. Send sideband messages directly at zero. The IOKit write allowlist rejects every write to MSTM_CTRL. Even a read writes request packets and acknowledges replies.
3. Use LINK_ADDRESS to locate the sole connected output, then read its 12-byte EDID prefix over remote I²C. Require the downstream Dell vendor and product code to match the validated local EDID before sending VCP commands. Validate sequence numbers, fragment checksums, port acknowledgements and DDC checksums.
4. Check MSTM_CTRL before each request. After success or failure, verify the branch, control register and idle flags through the original handle. If the mode changes externally, fail without trying to change it back. Defer ordinary termination signals through verification.

These checks protect the link during a transaction. They cannot prevent an interruption caused by disconnection, forced termination or driver failure.

## Source layout

| Path | Purpose |
|---|---|
| [src/main.rs](../src/main.rs) and [controls.rs](../src/controls.rs) | CLI parsing, supported values and names |
| [src/mac.rs](../src/mac.rs) | Apple silicon IOKit calls, service selection, locking and signal handling |
| [src/protocol.rs](../src/protocol.rs) and [protocol/](../src/protocol/) | DisplayPort sideband, DDC/CI, capabilities and simulated dock tests |

## References

- [DockDesk's WD19S sideband investigation](https://github.com/chdominguez/DockDesk/blob/main/docs/research-notes.md)
- [Linux DRM DisplayPort sideband message layout and CRC handling](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/display/drm_dp_mst_topology.c)
- [MCCS feature encodings used by ddcutil](https://github.com/rockowitz/ddcutil/blob/master/src/vcp/vcp_feature_codes.c)
- [U4025QW PBP and secondary input observations](https://gist.github.com/shsw228/77c5ec59e5c48c46f36bb8a5a7a25b49)
