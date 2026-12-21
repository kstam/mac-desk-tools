# ChordRunner

ChordRunner has two independent features. **Script Shortcut** runs one executable when you press a shortcut on a supported USB Magic Keyboard. It runs scripts only while unlocked by default. **Upgrading to 1.7?** Even if you see **Listening**, [allow locked use](#allow-while-mac-is-locked) once for each trusted script on each Mac. It does not consume the keys. Choose a combination that other apps leave unused.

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

These steps require a release containing **Install ChordRunner.pkg**. The [1.4 prerelease](https://github.com/kstam/mac-desk-tools/releases/tag/chordrunner-v1.4.0) predates the package installer. See [Updates](#updates) before changing versions.

1. Obtain the DMG for your Mac’s architecture and its matching checksum through an approved channel. In the download directory, run `shasum -a 256 -c ChordRunner-1.7.0-33-arm64.dmg.sha256`, substituting your checksum filename. Check for `OK`.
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

Connect your supported Magic Keyboard by USB. Open **Applications → ChordRunner → Script Shortcut** and click **Continue** on first use. Skip approvals you’ve already granted. You can leave [Hyper Key](#hyper-key) off.

1. If ChordRunner asks to run in the background, click **Login Items…**. In **General → Login Items & Extensions**, turn on **ChordRunner** under **App Background Activity**. Leave **Open at Login** unchanged. Return to ChordRunner and click **Continue** if it’s still shown.
2. Click **Allow Input Monitoring…**. In **Privacy & Security → Input Monitoring**, turn on **ChordRunnerHelper** and confirm if asked. The helper reads keyboard input to detect your shortcut. The settings app and script runner don’t need this permission.
3. Return to **ChordRunner** to recheck access automatically. If the keyboard previously denied access, ChordRunner retries the saved shortcut listener.
4. On first use, click **Record shortcut**, press a combination such as **⌃⌥⌘J**, then [test the shortcut](#test-the-shortcut) or [choose your script and save](#in-applications). Look for **Listening**.

**Can’t find ChordRunnerHelper?** Expand that section in ChordRunner and click **Copy App Path**. In Input Monitoring, click **+**, then **Choose App…** if shown. In the file picker, press **⇧⌘G**, paste the path and press **Return**. Select **ChordRunnerHelper** and turn it on. **ChordRunnerHyperKey** is a separate app for Hyper Key.

If the switch is locked or the keyboard still reports **0xe00002e2** after approval, contact your administrator. The error means the keyboard could not be opened with the current permissions. The app cannot determine which policy caused it.

### If macOS cannot launch a service

After saving or updating, wait for **Listening**. If macOS requests Login Items approval, allow background activity for **ChordRunner**, return to the app and click **Save** if prompted. When macOS reports a stale launch requirement, ChordRunner waits for the system to retry. If the same job still fails and both services are enabled, ChordRunner refreshes the registrations once for that failing service. The login agent and keyboard helper can each need this step. Checking status never triggers a refresh.

If you see **Listener out of date**, the running agent hasn’t confirmed the installed build and saved settings. Open **ChordRunner → Script Shortcut**, check the shortcut, script and locked access, then click **Save**. Wait for **Listening** before relying on the displayed permission or testing the shortcut.

If ChordRunner shows **Launch failed**, note which service failed and the exit code. Choose **Repair Listener**, or run `./bin/chordrunner repair` from the ChordRunner directory. This uses your saved shortcut and script. It leaves unsaved edits and Input Monitoring permissions alone.

Repair checks for a current launch failure, stops the login agent before the helper, waits for both jobs to disappear, then registers the helper before starting the agent.

- If macOS asks for background approval, allow it in Login Items & Extensions, return to ChordRunner and click **Save**.
- If the agent takes too long to stop, reopen ChordRunner and choose **Repair Listener** again once the agent has stopped.
- If the saved script moved, choose its new location, click **Save**, then choose **Repair Listener** if the launch error remains.
- If repair fails again, share the service name and launch error with your administrator.

## Allow while Mac is locked

Open **ChordRunner → Script Shortcut**. Choose your executable, turn on **Allow while Mac is locked**, review the contents and path, click **Allow This Version**, then **Save**. **Anyone at the keyboard can now run it as you while locked.** macOS still receives the physical keys. For example, K can appear in the password field.

New and older two-field settings start with this off. On upgrade, choose **Keep Unlocked Only** to save that choice without granting locked access. A saved approval survives restarts, app updates and shortcut edits. Selecting another path clears the toggle. If the approved executable changes, ChordRunner blocks launches even while unlocked. Click **Review Script…** to inspect and approve the new version, or turn off the toggle for unlocked use only. Click **Save** either way. If the file is missing or unsafe, you can still turn off locked access and save with the same shortcut and path. Restore the executable or choose a valid replacement, then click **Save** to restart the listener. Locked access stays off.

If Input Monitoring is denied, click **Disable Locked Access** on the permission screen. This revokes approval for the saved script and keeps your unsaved edits. If the saved settings changed elsewhere, click **Reload** to review them first.

Use a regular executable owned by you or root. Check the file, links and parent folders for write access by others. Locked access supports immutable system tools in `/bin` or `/usr/bin` and executable UTF-8 scripts up to 64 KiB starting with exactly `#!/bin/sh`, `#!/bin/bash` or `#!/bin/zsh` without options. The interpreter reads verified script bytes through `/dev/fd`, so scripts that use `$0` to locate themselves may break. Check every command and file your script uses. The approval fingerprint covers the selected path, resolved path and executable bytes. Shell startup files, sourced files and other tools can change independently. Processes running as you can also change your settings.

## Test the shortcut

Preserve your existing shortcut, path and approval choice before substituting a test script. On a new setup, record your shortcut and leave the script field empty. The test button stays hidden if you already have a custom script.

1. Click **Use Test Script**. This saves `/usr/bin/true` and starts the listener.
2. **Unlocked** — Wait for **Listening**, press the shortcut once on the USB keyboard and check for **Test passed**.
3. **Locked** — Turn on **Allow while Mac is locked** for `/usr/bin/true`, click **Allow This Version**, then click **Start Fresh Test** and wait for the previous result to clear. Lock with **⌃⌘Q**, press the shortcut once, wait five seconds and unlock. Check for a new **Test passed**.
4. Click **Choose…**, select your real executable and [approve it separately](#allow-while-mac-is-locked) if needed. Click **Save**. Wait for **Listening**. Saving won’t run the script.

Alternatively, from the source directory, save a test binding with the CLI. This replaces the current binding.

```sh
./bin/chordrunner configure ctrl+opt+cmd+j /usr/bin/true --disallow-locked
```

Press **⌃⌥⌘J** once, then run `./bin/chordrunner status`. Look for **Last script exit 0**. To verify a locked press separately, repeat the command with `--allow-locked` in place of `--disallow-locked` to clear the result and enable the locked test. Lock with **⌃⌘Q**, press **⌃⌥⌘J**, wait five seconds, then unlock and check status. After a launch failure, start a fresh test once the listener is working again. A listening state alone does not prove that the keyboard is attached or that the script has run.

## Hyper Key

Available from 1.6.0. Hold the selected key and press a second key to send Control, Option, Command and Shift together with it. For example, Caps Lock + J becomes ⌃⌥⌘⇧J. macOS handles solo taps and may ignore very short Caps Lock presses. ChordRunner never turns Caps Lock on. If a chord or a hold longer than 300 ms turns it on, ChordRunner clears it on release. If macOS turns Caps Lock off, ChordRunner leaves it off.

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

Look for **Active** and the selected key. Hyper Key starts automatically after approval. You can close the window. Turning off Hyper Key stops its agent immediately.

1. Open a shortcut recorder in another app. Pick a letter that won’t trigger your saved Script Shortcut. Hold your Hyper key, press the letter once and release both. For example, Caps Lock + A should show **⌃⌥⇧⌘A**. Cancel without saving.
2. If the recorder only shows the letter, compare it with the same shortcut using all four physical modifiers. A beep alone doesn’t tell you which keys the app received.
3. Check a shortcut that already has an action assigned. It should run once. Test a solo tap and, for a modifier, check that the opposite side still works normally.

**If Caps Lock stays on**, turn off **Hyper Key** in ChordRunner. Closing the window leaves the remapper running. Once the status reads **Off**, press Caps Lock once if needed and check that you can type lowercase. The original physical Script Shortcut still works.

On launch after an upgrade, ChordRunner refreshes an enabled Hyper Key job if its recorded executable hash still belongs to an older build. It preserves your key selection. Disabled services and pending approvals stay untouched. Checking status never registers a service or triggers a permission request.

The installed agent is `/Applications/ChordRunner.app/Contents/Helpers/ChordRunnerHyperKey.app`. The separate login agent processes keyboard events locally on built-in and external keyboards. It pauses while the session is locked or inactive and during Secure Input. It does not log keystrokes or change the keyboard mapping table. Avoid assigning the same combination in another app. ChordRunner does not consume the shortcut.

### Use Hyper Key with Script Shortcut

With Hyper Key enabled and [locked access approved](#allow-while-mac-is-locked), the same **Hyper + K** gesture runs a saved **⌃⌥⇧⌘K** shortcut whether your Mac is unlocked or locked. You can keep your existing four-modifier binding.

1. While unlocked, check that **Hyper Key** shows **Active** and **Script Shortcut** shows **Listening**.
2. Hold your selected Hyper key, press the letter or digit once and release both keys on the **same supported USB Magic Keyboard**. For example, hold **Caps Lock** and press **K**. Turning Caps Lock on and then pressing K won’t match.
3. While signed in and locked, use the same gesture. Only the saved script shortcut works this way. General remapping stays paused. macOS still receives the physical keys, so Caps Lock may toggle or a character may appear in the password field.

The four physical modifiers still work, including when Hyper Key is off or an unlocked app is using Secure Input. The same locked-access setting applies to both gestures.

To verify the shortcut without running your real script, follow [Test the shortcut](#test-the-shortcut). Use the same Hyper combination for both tests, starting a fresh test before locking.

### Configure Hyper Key from the CLI

The CLI uses the same settings in `~/.config/chordrunner/hyper.json`. Use `caps-lock` or prefix `control`, `shift`, `option` or `command` with `left-` or `right-`.

```sh
./bin/chordrunner hyper-key on right-option
./bin/chordrunner hyper-key status
./bin/chordrunner hyper-key off
```

## In Applications

Open **ChordRunner → Script Shortcut**. Click **Record shortcut** or your current shortcut and wait for **Paused** before pressing your new combination. Escape cancels recording. Use a letter or digit with at least two physical modifiers, including Control (⌃) or Command (⌘). You can also hold [Hyper Key](#use-hyper-key-with-script-shortcut) and press the letter or digit to record all four modifiers. While recording, the agent blocks launches and discards any match from the recording session that arrives late. The previous shortcut resumes when recording ends and stays active until you save. If the app still shows **Stopped** after recording, click **Save** to restart the listener.

Click **Choose…** to pick an executable, or paste its full path into **Script**. Click **Save** and look for **Listening**. Closing this window leaves the shortcut working. The settings window needs no Input Monitoring permission.

## From a script

Replace the example path with your own trusted executable. Both interfaces validate the same settings, save them to `~/.config/chordrunner/config.json` and restart the login agent. Saving does not invoke the script. If another process changes the settings while you have unsaved edits, click **Reload** to see the latest values.

```sh
./bin/chordrunner configure ctrl+opt+cmd+j "$HOME/.local/bin/my-action"
./bin/chordrunner status
```

- **shortcut** — Use two or more of `ctrl`, `opt`, `cmd`, `shift`, including `ctrl` or `cmd`, then a physical A–Z or 0–9 key. Either side works for physical modifiers. An extra modifier prevents an ordinary match. Use `ctrl+opt+shift+cmd+k` for Hyper + K. The Caps Lock toggle state does not count as a modifier.
- **script** — Use the absolute path of a trusted executable. Shell scripts need a shebang such as `#!/bin/zsh` and execute permission. Put any arguments inside the script. It runs as you, from your home directory, with no interactive shell. Use absolute paths to tools.
- **locked access** — Use `configure SHORTCUT SCRIPT [--allow-locked [FINGERPRINT] | --disallow-locked]`. Omitting the flag preserves approval for the same path and leaves a new path unlocked only. After [reviewing the executable](#allow-while-mac-is-locked), use `--allow-locked` to approve the current version, or supply its reviewed fingerprint as `--allow-locked FINGERPRINT` or `--allow-locked=FINGERPRINT` to reject changes since review. Use `--disallow-locked` to revoke. Check `status` for the saved permission.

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

The detector runs as root and subscribes to the chosen key and modifier keys on wired Apple Magic Keyboards with USB vendor 1452 and product 615. Key matching is per device. For a four-modifier shortcut, the login agent also tells the detector which physical Hyper key is active. It rechecks the remapper’s process, selected key and session state before accepting a physical Hyper match. A lock or unlock clears the held Hyper key. Inactive sessions and Secure Input in unlocked apps block Hyper matches. The Input Monitoring permission is broader than this filter. The detector never receives the script path. For each match it sends only the event timestamp over XPC to a separate runner for the installing account. Each side checks the other executable's code signature. The runner suppresses repeats, concurrent invocations and triggers within one second of the previous launch. The agent records status and exit information. The editor saves the boot identifier and the time recording stopped in `~/.config/chordrunner/recording.lock` so the agent can discard delayed matches.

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
