# ChordRunner

ChordRunner runs one executable when you press a shortcut on a supported USB Magic Keyboard. It listens while you are signed in, including when the screen is locked. It does not consume the keys. Choose a combination that other apps leave unused.

## Install

Use macOS 14 or later. The 1.5 package workflow needs an administrator to approve installation. On a managed Mac, check that your organization permits the software, privileged helper and Input Monitoring. If a security product blocks setup, stop and share its alert with your administrator.

### From a disk image

These steps require a release containing **Install ChordRunner.pkg**. The [1.4 prerelease](https://github.com/kstam/wd25-ddc/releases/tag/chordrunner-v1.4.0) predates the package installer. See [Updates](#updates) before changing versions.

1. Obtain the DMG for your Mac’s architecture and its matching checksum through an approved channel. In the download directory, run `shasum -a 256 -c ChordRunner-1.5.2-15-arm64.dmg.sha256`, substituting your checksum filename. Check for `OK`.
2. Sign in to the account that will use the shortcut. Close ChordRunner and stay signed in throughout installation. Open the DMG and double-click **Install ChordRunner.pkg**. Approve macOS Installer. The installer binds the helper to the active console login, even if another administrator authorizes the installation.
3. Open **ChordRunner** from **Applications**. On first use click **Continue**, then follow [Permissions](#permissions). Choose your shortcut and script, click **Save**, and check for **Listening**. The [Dell switch script](../setup/README.md) is separate.
4. Eject the image. The app keeps its matching uninstaller on this Mac. You can also keep the DMG as a backup.

The destination Mac needs no Xcode, Python, Apple Account or signing key. For configuration and status, use the bundled command in place of `./bin/chordrunner`.

```sh
/Applications/ChordRunner.app/Contents/Resources/chordrunner status
```

### From source

Install Xcode Command Line Tools (`xcode-select --install`). Run these commands from the **ChordRunner directory**. Connect the supported USB Magic Keyboard to this Mac before running the read-only hardware check.

```sh
./bin/chordrunner check
./build.sh
```

The build tests the app and temporary package contents without installing or requesting privileges. Bluetooth, built-in keyboards and other USB models will not trigger the shortcut. For other models use Apple Shortcuts while unlocked.

To install from source on a signing Mac, set [both signing identities](#create-a-signed-disk-image), then run `./bin/chordrunner install` or `./bin/chordrunner update`. Both build signed packages and open macOS Installer. Complete the installer and open the app from Applications. A successful CLI exit means Installer opened. The installer saves a local copy of the matching removal package.

### Local installer test

Use this only on a Mac where local development, unsigned test packages, the privileged helper and Input Monitoring are explicitly permitted. On a managed Mac, confirm approval with IT first. If a previous attempt triggered a security alert or left a partial installation, stop and have IT review it before proceeding.

From the ChordRunner directory, run `./build.sh --local-test`. This runs the same tests and keeps the verified **Install ChordRunner.pkg** and **Remove ChordRunner.pkg** together in a new `build/local-test-*` directory. It does not open Installer or change any services. Keep the pair on the build Mac. These packages are unsigned and must never be distributed.

The app defaults to ad hoc signing. This requires no Apple Account and can produce a different signing identity on rebuild. A Mac may reject the helper even if Installer succeeds. For an approved test, double-click **Install ChordRunner.pkg** yourself in Finder and follow the [setup steps](#from-a-disk-image) from step 3. If an agent builds the packages, ask it to stop after the build and give you the package folder. Stop on any policy warning, blocked operation or signing mismatch.

Before updating an ad hoc installation, compare the second field (signing identity) of `./build/InstallerPolicy receipt build/ChordRunner.app` with the second field in `/private/var/db/local.chordrunner.receipt`. A different identity prevents an in-place update. Follow [Remove](#remove) for the installed version before reinstalling. If the receipt is missing, stop and review the installation.

### Permissions

1. In **System Settings → General → Login Items & Extensions**, allow **ChordRunner** under **App Background Activity**. Return to ChordRunner. You can leave **Open at Login** alone.
2. Click **Allow Input Monitoring…**. ChordRunner launches its embedded helper as your login user to ask macOS for permission. Enable **ChordRunnerHelper** in **Privacy & Security → Input Monitoring**. If it’s missing, return to ChordRunner, click **Show Helper in Finder** and add the selected app using **+** in Input Monitoring. You can drag the selected app into the file picker.
3. Return to ChordRunner. It checks the permission again and retries a previously denied listener. On first setup, record a shortcut and choose a script or [test it](#test-the-shortcut). The login agent starts when you save.

If the setting is locked, or the keyboard still reports **0xe00002e2** after approval, contact your administrator. The error means the keyboard could not be opened with the current permissions. The app cannot determine which policy caused it. The settings window and script runner need no Input Monitoring grant.

## Test the shortcut

On a new setup, record a shortcut and click **Use Test Script**. This saves `/usr/bin/true`. Wait for **Listening**, press the shortcut on the USB keyboard and look for **Test passed**. Click **Start Fresh Test** and wait for the previous result to clear. Lock with **⌃⌘Q**, press the shortcut once, wait five seconds and unlock. Check for a new **Test passed** before selecting your real script. A configured custom script hides the test button to prevent accidental replacement.

Alternatively, from the source directory, save a test binding with the CLI. This replaces the current binding.

```sh
./bin/chordrunner configure ctrl+opt+cmd+j /usr/bin/true
```

Press **⌃⌥⌘J** once, then run `./bin/chordrunner status`. Look for **Last script exit 0**. To verify a locked press separately, repeat the configure command to clear the result. Lock with **⌃⌘Q**, press **⌃⌥⌘J**, wait five seconds, then unlock and check status. A listening state alone does not prove that the keyboard is attached or that the script has run.

## In Applications

Open **ChordRunner**. Click the shortcut and wait for **Paused** before pressing your new combination. Escape cancels recording. While recording, the agent blocks launches and discards any match from the recording session that arrives late. The previous shortcut resumes when recording ends and stays active until you save. If the app still shows **Stopped** after recording, click **Save** to restart the listener.

Click **Choose…** to pick an executable, or paste its full path into **Script**. Click **Save** and look for **Listening**. Closing this window leaves the shortcut working. The settings window needs no Input Monitoring permission.

## From a script

Replace the example path with your own trusted executable. Both interfaces validate the same two settings, save them to `~/.config/chordrunner/config.json` and restart the login agent. Saving does not invoke the script. If another process changes the settings while you have unsaved edits, click **Reload** to see the latest values.

```sh
./bin/chordrunner configure ctrl+opt+cmd+j "$HOME/.local/bin/my-action"
./bin/chordrunner status
```

- **shortcut** — Use two or more of `ctrl`, `opt`, `cmd`, `shift`, including `ctrl` or `cmd`, then a physical A–Z or 0–9 key. Either side works. Caps Lock is ignored. An extra modifier prevents a match.
- **script** — Use the absolute path of a trusted executable. Shell scripts need a shebang such as `#!/bin/zsh` and execute permission. Put any arguments inside the script. It runs as you, from your home directory, with no interactive shell. Use absolute paths to tools. Anyone with physical access to the keyboard can trigger this script while the Mac is locked.

## Updates

Run **Install ChordRunner.pkg** from the new DMG and reopen the app. The installer checks the owner, signing requirements and build before replacement, then checks the delivered app against the packaged receipt. It rejects a different signer, a downgrade or changed executables with a reused build number. Setup refreshes registered services in the user's session and leaves Input Monitoring alone. After an interruption, review the settings and click **Save** if the listener is stopped.

If Installer finds an app without an owner record or receipt, it shows the path before replacement. If this is your own abandoned copy with no registered services, quit it and move it aside in Finder before reopening the package. Leave settings, scripts and protected records in place. On managed Macs or if the records disagree, ask your administrator to review it first.

**Moving from a development or ad hoc build** to Developer ID changes the signing identity. Plan a one-time removal of the old version using its matching instructions before installing the new package. Retain the script and settings and expect fresh permissions. If an old installation was interrupted or blocked by enterprise security, have your administrator review it first. Do not overwrite an unverified copy or remove its records by hand.

The installer records the login ID in `/private/var/db/local.chordrunner.owner` and the approved build in `/private/var/db/local.chordrunner.receipt`. Only root can change these records. A temporary pending record binds the two installation stages to the same login and payload. The per-user activation marker only tracks service refreshes.

## Remove

### ChordRunner 1.5.2 and later

1. Sign in with the account that set up ChordRunner. Open **ChordRunner** in Applications and choose **ChordRunner → Uninstall ChordRunner…**. This also works from the permission screens.
2. Click **Open Installer**. ChordRunner quits. Approve removal in macOS Installer. Cancelling before approval leaves the services and permissions unchanged.

If the app cannot open its local uninstaller, quit ChordRunner and double-click **Remove ChordRunner.pkg** from the same build. Both routes preserve your settings and script.

Installation keeps the matching package in `/private/var/db/local.chordrunner/`. After approval, Installer checks the account and build, runs the verified app as the original user to unregister both services and request an Input Monitoring reset, then checks that both jobs have stopped before deleting the app, removal package and protected records. If **ChordRunnerHelper** remains in **System Settings → Privacy & Security → Input Monitoring**, remove it there.

### ChordRunner 1.5.0 and 1.5.1

These versions require a separate step. Locate **Remove ChordRunner.pkg** from the original installation before starting. Quit ChordRunner and run this command from the original login account.

```sh
/Applications/ChordRunner.app/Contents/Resources/chordrunner uninstall
```

After the services stop, double-click that original removal package and approve removal. Cancelling at this stage leaves the app installed with its services stopped. A newer build’s package cannot remove the old version.

## Scope

The detector runs as root and subscribes to the chosen key and modifier keys on wired Apple Magic Keyboards with USB vendor 1452 and product 615. Key matching is per device. The Input Monitoring permission is broader than this filter. The detector never receives the script path. For each match it sends only the event timestamp over XPC to a separate runner for the installing account. Each side checks the other executable's code signature. The runner suppresses repeats, concurrent invocations and triggers within one second of the previous launch. The agent records status and exit information. The editor saves the boot identifier and the time recording stopped in `~/.config/chordrunner/recording.lock` so the agent can discard delayed matches.

The app contains both executables in `Contents/Helpers` and the service definitions in `Contents/Library/LaunchAgents` and `Contents/Library/LaunchDaemons`. The detector is a launchd system service. The agent starts at login after configuration. It works in a signed-in session. FileVault startup, sleep and the logged-out screen are unsupported. Only one login account per Mac is supported.

## Build and test

```sh
./build.sh
```

This runs the [CLI and Swift tests](tests/), builds the [settings window](ui/), [keyboard helper](daemon/) and [login agent](agent/) into `build/`, and verifies their signatures and installation layout in a temporary directory. It does not install the app, request permissions or require a keyboard.

### Create a signed disk image

On the signing Mac, install `uv` for the pinned `dmgbuild` tool. Select [Developer ID Application and Developer ID Installer](https://developer.apple.com/help/glossary/developer-id-certificate/) identities from the same team using `security find-identity -v`. A Personal Team development certificate cannot sign the release packages.

```sh
export CHORDRUNNER_SIGN_IDENTITY="APPLICATION_CERTIFICATE_FINGERPRINT"
export CHORDRUNNER_INSTALLER_IDENTITY="INSTALLER_CERTIFICATE_FINGERPRINT"
./package.sh
```

The script builds for the current architecture. It verifies the signatures, package payload, installer hooks and removal package, then mounts the image read-only and compares both packages. Output goes to `build/`. Signing alone does not notarize software. Before distribution, follow [Apple’s notarization process](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and regenerate the checksum after stapling, since stapling changes the DMG.

## Hardware test

On the M4 Max running macOS 27.0.1, a development build of ChordRunner detected **⌃⌥⌘J** on the shared USB Magic Keyboard. The root detector had Input Monitoring. Its separate login agent ran a harmless script as the login user once before locking, once while locked and once after unlocking. The launch times were checked against the macOS lock and unlock events.

Changing both settings and rejecting an invalid shortcut were tested. This check covered one Mac and one login session. Reboot and keyboard reconnection still need verification.
