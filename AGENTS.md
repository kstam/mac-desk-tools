# Mac Desk Tools

Keep the `wd25-ddc` Rust CLI, WD25 Awake, ChordRunner and setup scripts independently usable, each with its own tests and docs. Use the [root README](README.md) for navigation and [SETUP.md](SETUP.md) for the two-Mac workflow. Keep Dell-specific behavior out of ChordRunner.

## Critical boundaries

- **Develop offline.** Use simulated devices, disposable preferences and temporary executables. Get explicit approval for live changes. Installing the switch script leaves the input alone. Running it can disconnect USB storage.
- **Protect the link.** Even DDC reads write request packets. Require `MSTM_CTRL` to stay zero. Never write it, even during cleanup. Hold the per-user lock and defer termination through final verification of the original branch and idle flags on success and failure.
- **Select once.** A lost acknowledgement can still mean the input changed. Check state separately. Never retry or switch back automatically. Leave a sleeping target selected for the user to wake.
- **Keep scripts unprivileged.** The [root detector](chordrunner/README.md#scope) matches only the configured keys per supported USB keyboard for the active owner. Authenticate both XPC peers. Send only the match timestamp to the login agent. The script path and execution stay in the user session.

## WD25 and setup

- **[WD25 Awake](wd25-awake/README.md)** — Require one WD25 USB device and AC power. Preserve existing sleep overrides. Record ownership before disabling sleep and verify restoration before clearing it. Use `./wd25-awake/build.sh` for offline checks. Keep each Mac’s installer and matching remover together.
- **Transport** — Run the CLI on demand as the login user. [Validate capabilities and identity](wd25-ddc/docs/transport.md) at runtime across Apple silicon Macs and firmware revisions. Require one unambiguous WD25 path and match the downstream Dell to the validated local EDID.
- **Controls** — Keep protocol validation and the IOKit write allowlist in sync. [Simulate](wd25-ddc/src/protocol/tests.rs) accepted and rejected packets. Preserve the [CLI contract](wd25-ddc/docs/controls.md) for BetterDisplay. Numeric reads and verified level writes print one integer. Named writes succeed quietly. Failures exit nonzero with diagnostics on stderr.
- **Switching** — [Route by cable](setup/docs/shortcuts.md#what-a-keypress-does) on the Mac receiving the shortcut. Check for the U4025QW on direct Thunderbolt first and select DisplayPort via BetterDisplay. Otherwise, if the WD25 is present, select Thunderbolt via the Rust CLI. With neither connection, stop. Only `toggle input` chooses by current source.
- **Setup scripts** — Preview by default. Preserve custom scripts, symlinks and manual controls. [BetterDisplay installation](setup/docs/betterdisplay.md#automatic-setup) requires docked DisplayPort and one exact EDID profile even for preview. Apply with BetterDisplay closed, initialize levels from hardware and leave polling off. Keep backups private and undo only unchanged installer-managed edits.

## ChordRunner

- **Script settings** — Expose only the [shortcut, absolute executable path and optional locked access](chordrunner/Settings.swift) in both UI and CLI. Default locked access off for new and legacy settings. Preserve approval for shortcut edits, clear it for path changes and block changed approved executables until reviewed and approved again or locked access is revoked. Saving never runs the script. Suppress repeats, overlapping runs and delayed matches from recording.
- **Hyper Key** — Keep the [optional remapper](chordrunner/README.md#hyper-key) off by default. Keep settings, permissions and service lifecycle separate from the script feature. Remap only in the active, unlocked user session outside Secure Input.
- **Listener** — Keep status read-only. Require both jobs running and a `Listening` report matching the current agent PID, installed agent CDHash and saved binding including locked approval. For [launch failures](chordrunner/README.md#if-macos-cannot-launch-a-service), wait for launchd to retry the same stale job. Allow one automatic refresh per failing service only when both are enabled. Stop the agent before the helper, confirm both gone in launchd and ServiceManagement, then register the helper first. Preserve drafts and permissions.
- **Packaging** — Increase `CFBundleVersion` for changed executables. Sign services, [generate launch definitions](chordrunner/package.py) from their CDHashes, then sign the app. Keep signature, owner and receipt enforcement in macOS Installer.
- **Local install or upgrade** — Follow the [installer runbook](chordrunner/LOCAL_INSTALLER.md). Resolve the saved identity before creating a key, even in a fresh checkout. Read preflight even on exit zero. Stop on security blocks or inconsistent records.
- **Handoff** — Report compatibility and absolute paths to both verified packages from this run. Leave Installer and approvals to the developer unless explicitly requested. Keep unsigned packages on the build Mac. For distribution use [Developer ID and notarization](chordrunner/README.md#create-a-signed-disk-image).
- **Removal** — Use the [matching uninstaller](chordrunner/README.md#remove). Confirm shutdown in the original login session before permission cleanup or deletion. Preserve user settings and scripts.

## Verification

- **Code** — Cover failure and recovery paths. From the root run `./chordrunner/build.sh` for ChordRunner alone or [`./tools/check.sh`](README.md#check-the-repository) for the full offline suite. Neither requires signing setup. Report hardware checks separately.
- **[Shortcut](chordrunner/README.md#test-the-shortcut)** — Preserve any custom binding before substituting `/usr/bin/true`. Require a fresh exit 0 for each physical press, unlocked and locked. Report results separately for each Mac.
- **[KVM](setup/docs/shortcuts.md#test-and-recover)** — Before input, layout or power tests, confirm shared drives are ejected and the user can recover via joystick or power button. Verify picture and USB both ways unlocked before locking one Mac at a time.
