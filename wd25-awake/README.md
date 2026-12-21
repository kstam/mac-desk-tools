# WD25 Awake

Keep a closed MacBook awake when the Dell switches away from its WD25 input. If the picture returns only after a keypress, check `pmset -g log` on the docked Mac for **Clamshell Sleep** near the switch. macOS can sleep when it briefly loses the external display, even with idle sleep disabled.

**WD25 Awake disables system sleep for every user, even with the lid open.** It requires exactly one `Dell Pro Dock WD25` USB device and AC power. It tracks the dock itself, so moving the shared keyboard to the other Mac does not end protection. Screen locking, display sleep and input switching keep their own settings.

[Install](#build-and-install-locally) · [Check status](#startup-and-verification) · [Remove or upgrade](#recovery-removal-and-upgrades) · [Test without installing](#development)

## Build and install locally

Use an Apple silicon MacBook with macOS 14 or later and Xcode Command Line Tools. Run commands from the repository root as your login user. Build separately on each Mac. On managed Macs, confirm IT permits unsigned local packages, a root LaunchDaemon and system sleep changes. Stop on a security or policy block.

### Before installing

- For an upgrade, locate the old build’s [matching remover](#recovery-removal-and-upgrades). Keep it until removal succeeds.
- Check `pmset -g | grep SleepDisabled`. If it shows `1`, identify what disabled sleep. WD25 Awake leaves an existing override alone. Avoid running another sleep manager at the same time, including Amphetamine’s WD25 trigger or Power Protect.

### Build one package pair

The default build uses an ad hoc signature for the executable.

```sh
./wd25-awake/build.sh --local
```

If you already have a ChordRunner signing identity and want to reuse it, run this **instead**. WD25 Awake works independently of ChordRunner.

```sh
identity="$(/usr/bin/python3 -IB chordrunner/local_signing.py resolve)" &&
	WD25_AWAKE_SIGN_IDENTITY="$identity" ./wd25-awake/build.sh --local
```

The build runs offline tests and prints the paths to **Install WD25 Awake.pkg** and **Remove WD25 Awake.pkg**. Both packages are unsigned. Keep them together on the build Mac. Rebuilding the same version can produce a different executable that needs its own remover.

### Install

If upgrading, remove the previous build first. In Finder, open **Install WD25 Awake.pkg** and authorize macOS Installer. The service starts immediately. It needs no menu bar app or Input Monitoring permission.

## Startup and verification

The installer puts `local.wd25.awake.plist` in `/Library/LaunchDaemons`. macOS starts the service at every boot, independently of user login. Leave it enabled in Background Items. No login item is needed. The service checks for the dock on startup and again when USB or power changes, so you can start the Mac with or without the dock attached.

Run these read-only checks after installation or your next restart.

```sh
launchctl print system/local.wd25.awake | grep 'state ='
/Library/PrivilegedHelperTools/local.wd25.awake status
```

Look for `state = running`. With one dock on AC, expect `WD25 count: 1` and `AC: true`. The last two fields tell you who controls sleep.

| `SleepDisabled` | `Owned` | Meaning |
|---|---|---|
| `true` | `true` | WD25 Awake owns the override. Expect this while docked on AC. |
| `false` | `false` | The override is off. Expect this after disconnecting or switching to battery. |
| `true` | `false` | WD25 Awake has no ownership record. Check the log and identify the owner before changing anything. |
| `false` | `true` | The service still has a recovery record. If this persists after the next check, inspect the log. |

The service checks on USB and power changes and every ten seconds. To investigate unexpected values, read the recent service log.

```sh
/usr/bin/log show --last 10m --style compact --predicate 'process == "local.wd25.awake"'
```

### Test the switch

1. Eject shared drives and confirm you can recover with the monitor joystick or power button.
2. With both Macs unlocked, switch once in each direction. Check that the picture and USB return without a wake key. Only then try one locked Mac at a time.
3. Open the lid and eject any remaining dock storage before unplugging the dock. Run the status command again, even if a separate charger remains connected. **Confirm `SleepDisabled: false` and `Owned: false` before putting the laptop in a bag.**

## Recovery, removal and upgrades

Open the matching **Remove WD25 Awake.pkg**. The Installer button says **Install** even for removal. The package stops the job, restores sleep if needed and removes matching files only after cleanup succeeds. If removal fails, keep the package and check the logs before retrying.

### If sleep stays disabled

WD25 Awake creates a root-only record at `/private/var/db/local.wd25.awake.owned` before setting `pmset -a disablesleep 1`. It checks the kernel’s value after each change. On battery, dock removal, ambiguous or missing connection data, or orderly shutdown, it restores sleep only if it owns the change. The record survives crashes and restarts so the service can finish restoring sleep.

The setting can outlive a stopped service. Leave the background item enabled and the record intact while the service owns the override. **Only if the job has stopped, WD25 Awake owns the change and automatic restoration failed**, an administrator can run `sudo pmset -a disablesleep 0`. Verify with `pmset -g | grep SleepDisabled` and use the matching remover to finish cleanup.

## Development

`./wd25-awake/build.sh` tests the policy with simulated USB and power states, uses temporary command stubs and installer fixtures, then builds and inspects both packages. It leaves no installable artifacts. No tests invoke live power changes, launchctl, DDC or Installer.
