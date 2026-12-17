# Development and hardware support

## Repository layout

| Path | Purpose |
|---|---|
| [src/main.rs](../src/main.rs) and [controls.rs](../src/controls.rs) | CLI parsing, supported values and names |
| [src/mac.rs](../src/mac.rs) | Apple silicon IOKit calls, service selection, locking and signal handling |
| [src/protocol.rs](../src/protocol.rs) and [protocol/](../src/protocol/) | DisplayPort sideband, DDC/CI, capabilities and simulated dock tests |
| [scripts/](../scripts/) | Shared input shortcut and installers for Karabiner and BetterDisplay |
| [config/](../config/) | Importable Karabiner rule |
| [tests/](../tests/) | Integration script tests |

## Offline checks

Run these from the repository root on macOS. The Rust tests use wire vectors and a simulated dock. The Karabiner tests use disposable home directories. The BetterDisplay tests use temporary preferences and simulated monitor responses. The shortcut tests use stand-ins for system tools and both input commands.

```sh
cargo fmt --check
cargo clippy --all-targets --locked -- -D warnings
cargo test --locked
/usr/bin/python3 -B -m unittest discover -s tests -v
```

With Karabiner-Elements 17 installed you can also validate the rule without enabling it.

```sh
/Applications/Karabiner-Elements.app/Contents/Helpers/karabiner_cli --lint-complex-modifications config/karabiner-switch-dell-input.json
```

For live results and the 0.2.0 blackout investigation, see [hardware test notes](hardware-tests.md).

## Compatibility

Starting with **0.2.2**, the helper checks for the required IOKit functions and devices at runtime. It has no macOS version or Mac model allowlist. Hardware and firmware revisions of the WD25's Synaptics VMM8431 can vary between runs. The controller identity, required capability and U4025QW EDID checks still apply.

The same Dell can report different product codes across inputs and picture-by-picture layouts. For example, a direct Thunderbolt connection reported DEL4308. Starting with **0.2.3**, the helper accepts a new code when the local EDID has a valid base-block checksum, the Dell vendor ID and a monitor name descriptor identifying `DELL U4025QW`. If the name is absent, only previously observed codes are accepted (DEL4308, DEL4310, DEL4312–DEL4316 and DEL4318). An explicit conflicting model name is rejected.

The transport uses private IOKit functions. Apple could change their signatures or behavior even if their names stay the same. The physical test machine was an M4 Max on macOS 27.0.1. Other Apple silicon Macs and system versions need a local check. After an update or moving the dock, run `wd25-ddc status` first. It checks the connection and reads the selected input without changing monitor settings.

**Use 0.2.1 or later on this dock.** Version 0.2.0 could briefly blank the Dell during a simple read. Check the installed version with `wd25-ddc --version` before running hardware commands. Version 0.2.1 leaves the dock’s display mode alone.

## Transport and safeguards

1. Serialize access with a per-user file lock shared with the original Python helper. Require one active DisplayPort service and one external DP proxy. Identify the display from EDID. Check the branch vendor and device ID (`90cc2453594e418431`) and the MST capability bit. Ignore unrelated capability flags. Require the full branch identity including revision bytes to stay stable during the operation.
2. Require idle message flags and MSTM_CTRL (DPCD 0x111) at zero. Send sideband messages directly at zero. The IOKit write allowlist rejects every write to MSTM_CTRL. Even a read writes request packets and acknowledges replies.
3. Use LINK_ADDRESS to locate the sole connected output, then read its 12-byte EDID prefix over remote I²C. Require the downstream Dell vendor and product code to match the validated local EDID before sending VCP commands. Validate sequence numbers, fragment checksums, port acknowledgements and DDC checksums.
4. Check MSTM_CTRL before each request. After success or failure, verify the branch, control register and idle flags through the original handle. If the mode changes externally, fail without trying to change it back. Defer ordinary termination signals through verification.

The Rust CLI runs on demand without a firmware update, login agent, keyboard listener, relay or privileged installation. The dock's ability to forward these messages does not establish why ordinary macOS DDC fails.

## References

- [DockDesk's WD19S sideband investigation](https://github.com/chdominguez/DockDesk/blob/main/docs/research-notes.md)
- [Linux DRM DisplayPort sideband message layout and CRC handling](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/display/drm_dp_mst_topology.c)
- [MCCS feature encodings used by ddcutil](https://github.com/rockowitz/ddcutil/blob/master/src/vcp/vcp_feature_codes.c)
- [U4025QW PBP and secondary input observations](https://gist.github.com/shsw228/77c5ec59e5c48c46f36bb8a5a7a25b49)
