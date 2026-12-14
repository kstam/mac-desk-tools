# wd25-ddc

Control a Dell U4025QW from an Apple silicon Mac through the Dell Pro Dock WD25. The Mac uses one USB-C cable for power, peripherals and video. The dock connects to the monitor over DisplayPort. Its separate USB data cable can stay mapped to DP for the monitor's KVM. The second laptop can stay connected directly.

This is an experimental, hardware-specific CLI. It uses private IOKit functions verified on **arm64 macOS 27.0.1**. It refuses other OS versions, unknown dock revisions, ambiguous outputs and unexpected monitor identities. Keep DDC/CI enabled in the monitor's Others menu.

## Build and read

Use a recent stable Rust toolchain and Apple's command line tools. For Homebrew's keg-only rustup, first run `export PATH="$(brew --prefix rustup)/bin:$PATH"` in the build shell.

```sh
cargo build --release --locked
./target/release/wd25-ddc get brightness
./target/release/wd25-ddc get contrast
./target/release/wd25-ddc get volume
./target/release/wd25-ddc get input
```

Success prints one decimal integer. Failures exit nonzero and write diagnostics to stderr. Brightness, contrast and volume use 0–100. Input returns the raw 16-bit VCP 0x60 value. The Dell reported 3865 (0x0F19) on DP. Input switching is intentionally unavailable.

## Changes to the monitor

Each `set` changes the physical monitor and checks the value by reading it back. A failed acknowledgement or readback can still mean the setting changed. Check the panel before repeating a failed write.

```sh
./target/release/wd25-ddc set brightness 65
./target/release/wd25-ddc set contrast 75
./target/release/wd25-ddc set volume 40
```

The optional `./target/release/wd25-ddc test brightness` requires a starting brightness of 100. It sets 90, checks it, then attempts to restore and verify 100 even if the first write reports an error. Do not unplug the dock, change inputs or put the Mac to sleep during a transaction. A disconnect, forced kill or driver failure can prevent cleanup. If recovery fails, reconnect the dock and check brightness using the monitor joystick.

[BetterDisplay setup](BetterDisplay.md) explains how to use the existing brightness slider and keys. Building and running the CLI leaves BetterDisplay preferences alone.

## Transport and safeguards

1. Serialize access with a per-user file lock shared with the original Python helper. Check the active DisplayPort service, external DP proxy, EDID prefix, branch identity (`90cc2453594e418431100904`) and capabilities.
2. Require idle message flags and MSTM_CTRL at zero. Temporarily write 0x06 to DPCD 0x111. The MST video enable bit stays clear. Even read commands require these temporary dock writes.
3. Use LINK_ADDRESS to locate the sole connected output, then read its EDID over remote I²C. Require DEL4310 before addressing the monitor. Validate sequence numbers, fragment checksums, port acknowledgements and DDC checksums.
4. Send an allowlisted VCP request, restore MSTM_CTRL through the same handle and verify the branch and control register. Defer ordinary termination signals through cleanup.

No firmware flashing, login agent, global key listener, second Mac relay or privileged installation is required. The dock's ability to forward these messages does not establish why ordinary macOS DDC fails.

## Verification

```sh
cargo fmt --check
cargo clippy --all-targets --locked -- -D warnings
cargo test --locked
```

These tests use wire vectors and a simulated dock. Hardware checks on one M4 Max with a WD25 and U4025QW verified brightness 100 → 90 → 100, contrast 75, volume 50 and raw input 3865. Only brightness writes have been exercised on the physical display. The original helper independently confirmed brightness 100 and the dock's control and message registers read zero. The connection reported 5120 × 2160 at 120 Hz, 10-bit full-range RGB SDR. Three timed brightness reads per implementation gave medians of 271 ms for Rust and 320 ms for Python on this setup. Recheck after hardware or software changes.

## References

- [DockDesk's WD19S sideband investigation](https://github.com/chdominguez/DockDesk/blob/main/docs/research-notes.md)
- [Linux DRM DisplayPort sideband message layout and CRC handling](https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/display/drm_dp_mst_topology.c)
