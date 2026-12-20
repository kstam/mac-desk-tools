# ChordRunner

ChordRunner has two independent features. **Script Shortcut** runs one executable when you press a shortcut on a supported USB Magic Keyboard. It listens while you are signed in, including when the screen is locked. It does not consume the keys. Choose a combination that other apps leave unused.

[**Hyper Key**](#hyper-key) turns Caps Lock or one side of a modifier into ⌃⌥⌘⇧ for shortcuts in other apps. It is off by default and works without a script or USB Magic Keyboard.

## Install

Use macOS 14 or later. The package workflow needs an administrator to approve installation. On a managed Mac, check that your organization permits the software, privileged helper and Input Monitoring. If a security product blocks setup, stop and share its alert with your administrator.

| Goal | Where to start |
| --- | --- |
| Install or update on this Mac from a checkout | [Local installer runbook](LOCAL_INSTALLER.md) · No Apple Account needed. Covers first setup and existing keys. |
| Compile and run tests only | [From source](#from-source) · No signing setup or hardware needed. |
| Install an existing signed release | [From a disk image](#from-a-disk-image) · Use the DMG and its checksum. |
| Build packages for distribution | [Create a signed disk image](#create-a-signed-disk-image) · Requires Developer ID and notarization. |

Run commands in this guide from `chordrunner/` unless a step specifies the repository root.

### From a disk image

These steps require a release containing **Install ChordRunner.pkg**. The [1.4 prerelease](https://github.com/kstam/wd25-ddc/releases/tag/chordrunner-v1.4.0) predates the package installer. See [Updates](#updates) before changing versions.

1. Obtain the DMG for your Mac’s architecture and its matching checksum through an approved channel. In the download directory, run `shasum -a 256 -c ChordRunner-1.6.8-27-arm64.dmg.sha256`, substituting your checksum filename. Check for `OK`.
2. Sign in to the account that will use the shortcut. Close ChordRunner and stay signed in throughout installation. Open the DMG and double-click **Install ChordRunner.pkg**. Approve macOS Installer. The installer binds the helper to the active console login, even if another administrator authorizes the installation.
3. Open **ChordRunner** from **Applications**. For [Hyper Key](#hyper-key) alone, select its tab. For Script Shortcut, click **Continue** on first use and follow [Permissions](#permissions). Choose your shortcut and script, click **Save**, and check for **Listening**. The [Dell switch script](../setup/README.md) is separate.
4. Eject the image. The app keeps its matching uninstaller on this Mac. You can also keep the DMG as a backup.

The destination Mac needs no Xcode, Python, Apple Account or signing key. For configuration and status, use the bundled command in place of `./bin/chordrunner`.

```sh
/Applications/ChordRunner.app/Contents/Resources/chordrunner status
```

### From source

To **install from this checkout**, follow the [local installer runbook](LOCAL_INSTALLER.md). To **build and test only**, install Xcode Command Line Tools (`xcode-select --install`) and run this from the repository root.

```sh
./chordrunner/build.sh
```

The build tests the app and verifies temporary packages without installing anything. To check the keyboard separately, connect the USB Magic Keyboard and run `./chordrunner/bin/chordrunner check` from the repository root. Bluetooth, built-in keyboards and other USB models will not trigger the shortcut.

### Local installer test

Follow the [local installer runbook](LOCAL_INSTALLER.md) for first setup, repeat builds, preflight checks and recovery. The app and executables are signed locally. Both test packages remain unsigned and must stay on the build Mac.

### Permissions

These steps are for Script Shortcut. [Hyper Key](#hyper-key) has its own permissions.

1. In **System Settings → General → Login Items & Extensions**, allow **ChordRunner** under **App Background Activity**. Return to ChordRunner. You can leave **Open at Login** alone.
2. Click **Allow Input Monitoring…**. ChordRunner launches its embedded helper as your login user to ask macOS for permission. Enable **ChordRunnerHelper** in **Privacy & Security → Input Monitoring**. If it’s missing, return to ChordRunner, click **Show Helper in Finder** and add the selected app using **+** in Input Monitoring. You can drag the selected app into the file picker.
3. Return to ChordRunner. It checks the permission again and retries a previously denied listener. On first setup, record a shortcut and choose a script or [test it](#test-the-shortcut). The login agent starts when you save.

If the setting is locked, or the keyboard still reports **0xe00002e2** after approval, contact your administrator. The error means the keyboard could not be opened with the current permissions. The app cannot determine which policy caused it. The settings window and script runner need no Input Monitoring grant.

### If macOS cannot launch a service

After saving or updating, wait for **Listening**. If macOS requests Login Items approval, grant it and return to ChordRunner. When macOS reports a stale launch requirement, ChordRunner waits for the system to retry. If the same job still fails and both services are enabled, ChordRunner refreshes the registrations once for that failing service. The login agent and keyboard helper can each need this step. Checking status never triggers a refresh.

If ChordRunner shows **Launch failed**, note which service failed and the exit code. Choose **Repair Listener**, or run `./bin/chordrunner repair` from the ChordRunner directory. This uses your saved shortcut and script. It leaves unsaved edits and Input Monitoring permissions alone.

Repair checks for a current launch failure, stops the login agent before the helper, waits for both jobs to disappear, then registers the helper before starting the agent.

- If macOS asks for background approval, allow it in Login Items & Extensions, return to ChordRunner and click **Save**.
- If the agent takes too long to stop, reopen ChordRunner and choose **Repair Listener** again once the agent has stopped.
- If the saved script moved, choose its new location, click **Save**, then choose **Repair Listener** if the launch error remains.
- If repair fails again, share the service name and launch error with your administrator.

## Test the shortcut

On a new setup, record a shortcut and click **Use Test Script**. This saves `/usr/bin/true`. Wait for **Listening**, press the shortcut on the USB keyboard and look for **Test passed**. Click **Start Fresh Test** and wait for the previous result to clear. Lock with **⌃⌘Q**, press the shortcut once, wait five seconds and unlock. Check for a new **Test passed** before selecting your real script. A configured custom script hides the test button to prevent accidental replacement.

Alternatively, from the source directory, save a test binding with the CLI. This replaces the current binding.

```sh
./bin/chordrunner configure ctrl+opt+cmd+j /usr/bin/true
```

Press **⌃⌥⌘J** once, then run `./bin/chordrunner status`. Look for **Last script exit 0**. To verify a locked press separately, repeat the configure command to clear the result. Lock with **⌃⌘Q**, press **⌃⌥⌘J**, wait five seconds, then unlock and check status. After a launch failure, start a fresh test once the listener is working again. A listening state alone does not prove that the keyboard is attached or that the script has run.

## Hyper Key

Available from 1.6.0. Hold the selected key and press a second key to send Control, Option, Command and Shift together with it. For example, Caps Lock + J becomes ⌃⌥⌘⇧J. A solo tap keeps the original action. For Caps Lock, a tap lasts up to 300 ms. A longer hold or a chord leaves the lock state unchanged.

Open **Applications → ChordRunner → Hyper Key**. Choose **Caps Lock** or the left or right **Control**, **Shift**, **Option** or **Command**. Keep its usual macOS assignment and disable competing remaps for that key. Turn on **Hyper Key**. If prompted, allow ChordRunner under **General → Login Items & Extensions**.

### Allow keyboard control

The panel shows the next permission it needs. On macOS 27.3 you may see no alert.

1. Click **Open Settings…** to open **Privacy & Security → System & App Protection Override**.
2. If **ChordRunnerHyperKey** is missing, click **+** below the list and select it under **Recently Requested**. It can take 10–20 seconds to appear. Close and reopen the **+** menu if needed. If it already says **Control your entire Mac and all apps**, leave the grant in place.
3. Review [Apple’s access options](https://support.apple.com/en-us/149699). **Choose Apps** limits control to selected apps. If macOS withholds system-wide keyboard access, Hyper Key stays inactive. Overriding system protections allows control of your entire Mac and access to all your data. You can decline and keep using Script Shortcut.
4. Return to ChordRunner. The agent checks access again and shows any remaining step. You may see **Active** immediately because macOS can allow both capabilities together.

On macOS 27.0–27.2, use **Device Control and Data Access**. On earlier versions, use **Accessibility**. Turn on **ChordRunnerHyperKey** in that pane.

### Allow Input Monitoring for Caps Lock

If the panel asks for **Input Monitoring**, click **Open Settings…** and turn on **ChordRunnerHyperKey**. This permission allows keyboard input to be read. The agent uses physical Caps Lock presses and releases to distinguish taps from holds. Other Hyper Key choices skip this step.

If either entry is missing, expand **Can’t find ChordRunnerHyperKey?** and click **Copy App Path**. In Settings, click **+** and choose **Choose App…** if shown. In the file picker, press **⇧⌘G**, paste the path and press **Return**. Select **ChordRunnerHyperKey**. **ChordRunnerHelper** is the separate Script Shortcut detector.

### How permission checks work

Hyper Key uses a modifying session event tap for shortcuts and observes physical Caps Lock changes only when you select Caps Lock. Apple describes [the two permission checks](https://developer.apple.com/videos/play/wwdc2019/701/) and [the macOS 27.3 privacy changes](https://developer.apple.com/news/?id=oqng0zjk). Only explicit setup can request access. Login, upgrades and status checks never initiate a prompt.

On macOS 27.3, repeated checks in one process can reuse an earlier denial. During setup the agent uses short-lived copies of its signed executable for fresh checks. This is a ChordRunner compatibility measure. The agent checks on startup, once after an interactive request, and when you leave System Settings or return to ChordRunner while access is pending. The agent verifies its own access before enabling the filter. Setup checks stop when the filter starts.

### Check that Hyper Key works

Look for **Active** and the selected key. Hyper Key starts automatically after approval. You can close the window. To test it, open a shortcut recorder in another app, hold the selected key and press a letter. Check for all four modifiers, then cancel without saving. Test a solo tap and, for a modifier, check that the opposite side still works normally. Turning off Hyper Key stops its agent immediately.

On launch after an upgrade, ChordRunner refreshes an enabled Hyper Key job if its recorded executable hash still belongs to an older build. It preserves your key selection. Disabled services and pending approvals stay untouched. Checking status never registers a service or triggers a permission request.

The installed agent is `/Applications/ChordRunner.app/Contents/Helpers/ChordRunnerHyperKey.app`. The separate login agent processes keyboard events locally on built-in and external keyboards. It pauses while the session is locked or inactive and during Secure Input. It does not log keystrokes or change the keyboard mapping table. The script detector still matches physical keys on its supported USB keyboard. Hyper Key cannot synthesize a match for it. Avoid assigning conflicting physical combinations.

The CLI uses the same settings in `~/.config/chordrunner/hyper.json`. Use `caps-lock` or prefix `control`, `shift`, `option` or `command` with `left-` or `right-`.

```sh
./bin/chordrunner hyper-key on right-option
./bin/chordrunner hyper-key status
./bin/chordrunner hyper-key off
```

## In Applications

Open **ChordRunner → Script Shortcut**. Click the shortcut and wait for **Paused** before pressing your new combination. Escape cancels recording. Press the physical modifiers you want the USB keyboard to match. Holding Hyper Key alone cannot stand in for four physical modifiers. While recording, the agent blocks launches and discards any match from the recording session that arrives late. The previous shortcut resumes when recording ends and stays active until you save. If the app still shows **Stopped** after recording, click **Save** to restart the listener.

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

Quit ChordRunner, open the new **Install ChordRunner.pkg** and reopen the app after installation. For local updates, keep the same signing identity and increase `CFBundleVersion` in `ui/Info.plist` when changing the executables. You can reinstall an identical build.

For local tests, the build checks the installed app against its owner and receipt. A successful build can still report an incompatible upgrade. Read the result before opening the package.

Each launch definition includes the code directory hash of its signed executable. This makes a changed service visible in the job configuration even when the label and path stay the same. The build checks all three hashes against the signed app. macOS still enforces launch requirements and user approval.

Before administrator approval, Installer checks the build number and the signing requirements of the embedded helper and agent. It explains how to migrate if these requirements change. The privileged installer checks the complete receipt, including the main executable, and rejects changed executables with a reused build number. It verifies delivery before saving the new receipt. Setup refreshes registered script services in the user's session and leaves Input Monitoring alone. After an interruption, review the settings and click **Save** if the listener is stopped.

If Installer finds an app without an owner record or receipt, it shows the path before replacement. If this is your own abandoned copy with no registered services, quit it and move it aside in Finder before reopening the package. Leave settings, scripts and protected records in place. On managed Macs or if the records disagree, ask your administrator to review it first.

**Changing signing identities**, including moving from ad hoc signing to a saved local identity or Developer ID, requires a one-time migration. First check whether you can rebuild with the original identity. If the change is intentional, close Installer, follow [Remove](#remove) for the installed version, then reopen the new install package. Removal preserves the shortcut and script. You may need to approve permissions again. If an old installation was interrupted or blocked by enterprise security, have your administrator review it first. Do not overwrite an unverified copy or remove its records by hand.

The installer records the login ID in `/private/var/db/local.chordrunner.owner` and the approved build in `/private/var/db/local.chordrunner.receipt`. Only root can change these records. A temporary pending record binds the two installation stages to the same login and payload. The per-user activation marker only tracks service refreshes.

## Remove

### ChordRunner 1.5.2 and later

1. Sign in with the account that set up ChordRunner. Open **ChordRunner** in Applications and choose **ChordRunner → Uninstall ChordRunner…**. This also works from the permission screens.
2. Click **Open Installer**. ChordRunner quits.
3. In **Remove ChordRunner.pkg**, click **Continue**, then **Install** on the Installation Type screen. macOS uses the **Install** button to run the uninstaller. Approving removes ChordRunner. Cancelling before approval leaves the services and permissions unchanged.

If the app cannot open its local uninstaller, quit ChordRunner and double-click **Remove ChordRunner.pkg** from the same build. Both routes preserve your settings and script.

Installation keeps the matching package in `/private/var/db/local.chordrunner/`. After approval, Installer checks the account and build and runs the verified app as the original user to unregister all services. You can leave the services running when you start removal.

Starting with 1.5.4, if the app stops responding with status 9 after unregistering, Installer makes one fresh check of registrations and jobs. It stops if it cannot confirm shutdown. Installer requests the permission resets separately and rechecks the account, app, receipt and jobs before deleting anything. If **ChordRunnerHelper** remains in **System Settings → Privacy & Security → Input Monitoring**, remove it there. From 1.6.0, also check **ChordRunnerHyperKey** in Input Monitoring and the [keyboard control pane for your macOS version](#allow-keyboard-control).

### ChordRunner 1.5.0 and 1.5.1

These versions require a separate step. Locate **Remove ChordRunner.pkg** from the original installation before starting. Quit ChordRunner and run this command from the original login account.

```sh
/Applications/ChordRunner.app/Contents/Resources/chordrunner uninstall
```

After the services stop, double-click that original removal package and approve removal. Cancelling at this stage leaves the app installed with its services stopped. A newer build’s package cannot remove the old version.

## Scope

The detector runs as root and subscribes to the chosen key and modifier keys on wired Apple Magic Keyboards with USB vendor 1452 and product 615. Key matching is per device. The Input Monitoring permission is broader than this filter. The detector never receives the script path. For each match it sends only the event timestamp over XPC to a separate runner for the installing account. Each side checks the other executable's code signature. The runner suppresses repeats, concurrent invocations and triggers within one second of the previous launch. The agent records status and exit information. The editor saves the boot identifier and the time recording stopped in `~/.config/chordrunner/recording.lock` so the agent can discard delayed matches.

The app contains both script executables and the independent Hyper Key agent in `Contents/Helpers` and the service definitions in `Contents/Library/LaunchAgents` and `Contents/Library/LaunchDaemons`. The detector is a launchd system service. The script agent starts at login after configuration. It works in a signed-in session. FileVault startup, sleep and the logged-out screen are unsupported. Only one login account per Mac is supported.

## Build and test

```sh
./build.sh
```

This runs the [CLI and Swift tests](tests/), builds the [settings window](ui/), [keyboard helper](daemon/), [login agent](agent/) and [Hyper Key agent](hyper/) into `build/`, and verifies their signatures and installation layout in a temporary directory. It does not install the app, request permissions or require a keyboard.

### Create a signed disk image

On the signing Mac, install `uv` for the pinned `dmgbuild` tool. Select [Developer ID Application and Developer ID Installer](https://developer.apple.com/help/glossary/developer-id-certificate/) identities from the same team using `security find-identity -v`. A Personal Team development certificate cannot sign the release packages.

```sh
export CHORDRUNNER_SIGN_IDENTITY="APPLICATION_CERTIFICATE_FINGERPRINT"
export CHORDRUNNER_INSTALLER_IDENTITY="INSTALLER_CERTIFICATE_FINGERPRINT"
./package.sh
```

For signed packages only, run `./bin/chordrunner install` or `./bin/chordrunner update` from `chordrunner/` with both identities set. These commands open macOS Installer. Complete installation there and reopen the app from Applications.

The disk image script builds for the current architecture. It verifies the signatures, package payload, installer hooks and removal package, then mounts the image read-only and compares both packages. Output goes to `build/`. Signing alone does not notarize software. Before distribution, follow [Apple’s notarization process](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and regenerate the checksum after stapling, since stapling changes the DMG.

## Hardware test

On the M4 Max running macOS 27.0.1, a development build of ChordRunner detected **⌃⌥⌘J** on the shared USB Magic Keyboard. The root detector had Input Monitoring. Its separate login agent ran a harmless script as the login user once before locking, once while locked and once after unlocking. The launch times were checked against the macOS lock and unlock events.

Changing both settings and rejecting an invalid shortcut were tested. This check covered one Mac and one login session. Reboot and keyboard reconnection still need verification.
