# WD25 Awake

Use this optional service on a MacBook that reports **Clamshell Sleep** when you switch back to the WD25. During a switch macOS can briefly lose the external display. With the lid closed, even a Mac with idle sleep disabled can then sleep until a keypress.

WD25 Awake runs one system LaunchDaemon. It uses the dock's own USB entry, which stays on the laptop when the shared keyboard moves. While exactly one `Dell Pro Dock WD25` and AC power are present, it sets `pmset -a disablesleep 1`. This **disables system sleep for all users**, even with the lid open. It leaves screen locking, display idle settings, input selection and USB routing alone.

## Build and install locally

Use macOS 14 or later on Apple silicon with Xcode Command Line Tools. Build separately on each Mac. On a managed Mac, confirm IT permits local packages, a root LaunchDaemon and system sleep changes. Stop on a security or policy block.

1. For an upgrade, keep the old build's [matching remover](#recovery-removal-and-upgrades) and use it before installing the new build. Disable any competing sleep override, including Amphetamine's WD25 trigger and Power Protect. Check `pmset -g | grep SleepDisabled`. If it shows `1`, identify the owner first. WD25 Awake leaves an existing override alone.
2. Run the following as your login user from the repository root.

   ```sh
   ./wd25-awake/build.sh --local
   ```

   This runs offline tests and prints the paths to a verified pair of local packages. The binary is ad hoc signed by default. For a stable signature you can instead reuse an existing local signing identity. If you already set up ChordRunner signing, run these commands in place of the one above.

   ```sh
   identity="$(/usr/bin/python3 -IB chordrunner/local_signing.py resolve)" &&
     WD25_AWAKE_SIGN_IDENTITY="$identity" ./wd25-awake/build.sh --local
   ```

   Both Installer packages are unsigned. Keep the pair together on the build Mac. Rebuilding the same version can produce a different binary that requires its own remover.
3. Open **Install WD25 Awake.pkg** in Finder and authorize macOS Installer. Keep **Remove WD25 Awake.pkg** from the same directory. The service starts immediately and runs across logins. It needs no Input Monitoring permission, menu bar app or ChordRunner installation.

## Startup and verification

The installer puts `local.wd25.awake.plist` in `/Library/LaunchDaemons`. macOS starts the service at every boot, independently of user login. Leave it enabled in Background Items. No login item is needed. The service checks for the dock on startup and again when USB or power changes, so you can start the Mac with or without the dock attached.

Run these read-only checks after installation or your next restart.

```sh
launchctl print system/local.wd25.awake | grep 'state ='
/Library/PrivilegedHelperTools/local.wd25.awake status
```

Expect a running service. With one powered dock and no competing override, look for `WD25 count: 1   AC: true   SleepDisabled: true   Owned: true`. If `SleepDisabled` is true and `Owned` is false, another process may have disabled sleep. Check the service log before relying on it.

```sh
/usr/bin/log show --last 10m --style compact --predicate 'process == "local.wd25.awake"'
```

For a physical test, eject shared drives and confirm you can recover with the monitor joystick or power button. With both Macs unlocked, switch once in each direction. Verify picture and USB return without a wake key. Only then try one locked Mac at a time. Open the lid and eject any remaining dock storage before unplugging the dock. Verify `SleepDisabled: false` and `Owned: false` after disconnect, including when a separate charger remains connected. Confirm this before putting the laptop in a bag.

## Recovery, removal and upgrades

The service listens for USB and power changes and rechecks every ten seconds. It creates a root-only marker at `/private/var/db/local.wd25.awake.owned` before changing a previously enabled sleep setting. It checks the kernel's value after each change. On battery, dock removal, ambiguous or unavailable connection data, or orderly shutdown it restores sleep only if it owns the change. Launchd restarts a crashed service. The marker survives a restart so the service can finish a pending restore.

For removal or before installing a different build, open the matching **Remove WD25 Awake.pkg**. The macOS Installer button says **Install** even for removal. The package stops the job, checks for an outstanding restore and removes the matching files only after cleanup succeeds. Keep the package if removal fails. Check the logs and resolve the failure before retrying.

The system setting can outlive a disabled or broken service. If the job has stopped, the override belongs to WD25 Awake and automatic restoration has failed, an administrator can restore sleep with `sudo pmset -a disablesleep 0`. Verify with `pmset -g | grep SleepDisabled`. Use the matching remover to finish cleanup. Avoid manually deleting the marker or disabling the background item while it owns the setting.

## Development

`./wd25-awake/build.sh` tests the policy with simulated USB and power states, uses temporary command stubs and installer fixtures, then builds and inspects both packages. It leaves no installable artifacts. No tests invoke live power changes, launchctl, DDC or Installer.
