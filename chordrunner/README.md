# ChordRunner

Run a script with a keyboard shortcut, turn one key into four modifiers, or use both features together. Each has its own settings and permissions.

<table>
  <tr>
    <th width="50%"><a href="#script-shortcut">Script Shortcut</a></th>
    <th width="50%"><a href="#hyper-key">Hyper Key</a></th>
  </tr>
  <tr>
    <td valign="top"><a href="docs/script-shortcut.png"><img src="docs/script-shortcut.png" alt="Script Shortcut listening for Control, Option, Command and J with locked access off"></a></td>
    <td valign="top"><a href="docs/hyper-key.png"><img src="docs/hyper-key.png" alt="Hyper Key active with Caps Lock selected"></a></td>
  </tr>
  <tr>
    <td valign="top">Run one executable as your login user from a supported USB Magic Keyboard. Locked access is optional.</td>
    <td valign="top">Hold Caps Lock or a modifier to send ⌃⌥⌘⇧ on built-in and external keyboards. A solo tap keeps its usual action.</td>
  </tr>
</table>

[Install](#install) · [Test a shortcut](#test-the-shortcut) · [Use both features](#use-hyper-key-with-script-shortcut) · [CLI](#from-a-script) · [Troubleshoot](#if-macos-cannot-launch-a-service) · [Update](#updates) · [Remove](#remove)

## Install

Use macOS 14 or later. Install from the login account that will use ChordRunner. One account per Mac is supported. An administrator must approve installation. On a managed Mac, check that IT permits the packages, privileged helper and keyboard permissions. Stop and share any security alert with IT.

### From source

Follow the [local installer guide](LOCAL_INSTALLER.md) on each Mac. Install Xcode Command Line Tools with `xcode-select --install` if needed. No Apple Account is required. The build signs the executables locally. Both unsigned packages must stay together on the build Mac.

For [offline tests only](#build-and-test), run `./chordrunner/build.sh` from the repository root. If you already have a notarized DMG, follow [From a disk image](#from-a-disk-image).

**Run the remaining commands from `chordrunner/`** unless a step says otherwise. After installation, open ChordRunner in Applications. For [Hyper Key alone](#hyper-key), select that tab and skip Script Shortcut setup.

## Script Shortcut

Connect your Magic Keyboard by USB. Before installing, check the model from the `chordrunner/` directory.

```sh
./bin/chordrunner check
```

Look for **Supported USB Magic Keyboard detected**. This checks the connection and model without requesting Input Monitoring. Recording a shortcut can work on a built-in or Bluetooth keyboard even though those keyboards cannot trigger the script.

### Permissions

1. In **Script Shortcut**, click **Continue** on first use.
2. If prompted, click **Login Items…**. Under **General → Login Items & Extensions → App Background Activity**, enable **ChordRunner**. Leave **Open at Login** unchanged. Return and click **Continue** if shown.
3. Click **Allow Input Monitoring…** and enable **ChordRunnerHelper** under **Privacy & Security → Input Monitoring**. Confirm if asked. The helper detects the shortcut. The settings window and script runner do not need Input Monitoring.
4. Return to ChordRunner. It rechecks access and retries a saved listener if the keyboard denied access.

If you see **Open Input Monitoring…**, use it to return to the same pane.

**Missing entry?** Expand **Can’t find ChordRunnerHelper?** and click **Copy App Path**. In Input Monitoring, click **+**, then **Choose App…** if shown. Press **⇧⌘G**, paste the path, press **Return** and enable **ChordRunnerHelper**. The separate **ChordRunnerHyperKey** entry controls Hyper Key.

If the switch is locked or the keyboard still reports `0xe00002e2` after approval, contact your administrator. That code means the helper could not open the keyboard with its current permissions.

### Record and save a shortcut

1. Click **Record shortcut** or the current combination. Wait for **Paused**. Press a letter or digit with at least two modifiers, including Control or Command. Try **⌃⌥⌘J** or [record with Hyper Key](#use-hyper-key-with-script-shortcut). Escape cancels. Choose an unused shortcut because other apps still receive the keys.
2. For a first test, leave **Script** empty and [use the test script](#test-the-shortcut). Otherwise, click **Choose…** or paste the absolute path of a trusted executable.
3. Click **Save** and wait for **Listening**. Saving never runs the script. You can close the window.

Recording pauses launches. The previous shortcut resumes when recording ends and stays active until you save. If you see **Stopped**, click **Save** to restart. If someone changed the settings while you were editing, click **Reload** to see the saved values.

## Test the shortcut

Preserve your existing shortcut, path and approval choice before substituting a test script. On a new setup, record your shortcut and leave the script field empty. The test button stays hidden if you already have a custom script.

1. Click **Use Test Script**. This saves `/usr/bin/true` and starts the listener. If it’s already selected, click **Start Fresh Test** to clear the previous result.
2. **Unlocked.** Wait for **Listening**, press the shortcut once on the USB keyboard and check for **Test passed**.
3. **Locked, if needed.** Turn on **Allow while Mac is locked** for `/usr/bin/true`, click **Allow This Version**, then click **Start Fresh Test** and wait for the previous result to clear. Lock with **⌃⌘Q**, press the shortcut once, wait five seconds and unlock. Check for a new **Test passed**.
4. Click **Choose…**, select your real executable and [approve it separately](#allow-while-mac-is-locked) if needed. Click **Save**. Wait for **Listening**. Saving won’t run the script.

### Test from Terminal

This command replaces your current binding. Save the old settings first.

```sh
./bin/chordrunner configure ctrl+opt+cmd+j /usr/bin/true --disallow-locked
```

Press **⌃⌥⌘J** once, then run `./bin/chordrunner status`. Look for **Last script exit 0**. To verify a locked press separately, repeat the command with `--allow-locked` in place of `--disallow-locked` to clear the result and enable the locked test. Lock with **⌃⌘Q**, press **⌃⌥⌘J**, wait five seconds, then unlock and check status. After a launch failure, start a fresh test once the listener is working again. A listening state alone does not prove that the keyboard is attached or that the script has run.

## Allow while Mac is locked

**Anyone at the keyboard can run the approved executable as you while locked.** The keys still reach macOS. A letter can appear in the password field. Leave this off if you only need the shortcut while unlocked.

New settings and settings from before 1.7 default to unlocked use. **Listening** alone does not grant locked access. On upgrade, choose **Keep Unlocked Only** or approve the script on each Mac.

1. In **Script Shortcut**, choose your executable and turn on **Allow while Mac is locked**.
2. Check the path, file contents and every tool or file the script uses. Click **Allow This Version** only if you trust them.
3. Click **Save** and wait for **Listening**.

| What changes | What to do |
|---|---|
| You edit the shortcut, restart or update the app | The existing approval stays in effect. |
| You select a different path | Review and approve the new executable if you want locked use. |
| The approved executable changes | Launches stop even while unlocked. Click **Review Script…** to approve the new version or turn locked access off. Click **Save**. |
| The executable is missing or unsafe | Keep the same shortcut and path, turn locked access off and save. Restore the file or choose a valid replacement and save again. |
| Input Monitoring is denied | Click **Disable Locked Access** on the permission screen to revoke the saved approval. Unsaved edits stay intact. If the saved settings changed elsewhere, click **Reload** first. |

### Which executables qualify?

Use a regular executable owned by you or root. Check the file, links and parent folders for write access by others. Locked access accepts immutable system tools in `/bin` or `/usr/bin` and executable UTF-8 scripts up to 64 KiB. The first line must be `#!/bin/sh`, `#!/bin/bash` or `#!/bin/zsh` without options.

Approval covers the selected path, resolved path and file contents. The interpreter reads verified script bytes through `/dev/fd`, so scripts that use `$0` to locate themselves may break. Shell startup files, sourced files and other tools can change independently. Processes running as you can also change your settings.

## Hyper Key

Hyper Key is off by default. It works on built-in and external keyboards while your session is active and unlocked. Remapping pauses during Secure Input.

Hold the selected key and press a second key to send Control, Option, Command and Shift together with it. For example, Caps Lock + J becomes ⌃⌥⌘⇧J. macOS handles solo taps and may ignore very short Caps Lock presses. ChordRunner never turns Caps Lock on. If a chord or a hold longer than 300 ms turns it on, ChordRunner clears it on release. If macOS turns Caps Lock off, ChordRunner leaves it off.

Open **Applications → ChordRunner → Hyper Key**. Choose **Caps Lock** or the left or right **Control**, **Shift**, **Option** or **Command**. Keep its usual macOS assignment and disable competing remaps for that key. Turn on **Hyper Key**. If prompted, allow ChordRunner under **General → Login Items & Extensions**.

### Allow keyboard control

The panel shows the next permission it needs. On macOS 27.3 or later you may see no alert.

1. Click **Open Settings…** to open **Privacy & Security → System & App Protection Override**.
2. If **ChordRunnerHyperKey** is missing, click **+** below the list and select it under **Recently Requested**. It can take 10–20 seconds to appear. Close and reopen the **+** menu if needed. If it already says **Control your entire Mac and all apps**, leave the grant in place.
3. Review [Apple’s access options](https://support.apple.com/en-us/149699). **Choose Apps** limits control to selected apps. If macOS withholds system-wide keyboard access, Hyper Key stays inactive. Overriding system protections allows control of your entire Mac and access to all your data. You can decline and keep using Script Shortcut.
4. Return to ChordRunner. The agent checks access again and shows any remaining step. You may see **Active** immediately because macOS can allow both capabilities together.

On macOS 27.0–27.2, use **Device Control and Data Access**. On earlier versions, use **Accessibility**. Turn on **ChordRunnerHyperKey** in that pane.

### Allow Input Monitoring for Caps Lock

If the panel asks for **Input Monitoring**, click **Open Settings…** and turn on **ChordRunnerHyperKey**. This permission allows keyboard input to be read. The agent uses physical Caps Lock presses and releases to distinguish taps from holds. Other Hyper Key choices skip this step.

If either entry is missing, expand **Can’t find ChordRunnerHyperKey?** and click **Copy App Path**. In Settings, click **+** and choose **Choose App…** if shown. In the file picker, press **⇧⌘G**, paste the path and press **Return**. Select **ChordRunnerHyperKey**. **ChordRunnerHelper** is the separate Script Shortcut detector.

### Check that Hyper Key works

Look for **Active** and the selected key. Hyper Key starts automatically after approval. You can close the window. Turning off Hyper Key stops its agent immediately.

1. Open a shortcut recorder in another app. Pick a letter that won’t trigger your saved Script Shortcut. Hold your Hyper key, press the letter once and release both. For example, Caps Lock + A should show **⌃⌥⇧⌘A**. Cancel without saving.
2. If the recorder only shows the letter, compare it with the same shortcut using all four physical modifiers. A beep alone doesn’t tell you which keys the app received.
3. Check a shortcut that already has an action assigned. It should run once. Test a solo tap and, for a modifier, check that the opposite side still works normally.

**If Caps Lock stays on**, turn off **Hyper Key** in ChordRunner. Closing the window leaves the remapper running. Once the status reads **Off**, press Caps Lock once if needed and check that you can type lowercase. The original physical Script Shortcut still works.

### Use Hyper Key with Script Shortcut

For **Hyper + K**, enable Hyper Key and [record](#record-and-save-a-shortcut) **⌃⌥⇧⌘K** by holding your selected Hyper key and pressing K. Save the shortcut. Skip recording if you already use that combination.

1. While unlocked, check that **Hyper Key** shows **Active** and **Script Shortcut** shows **Listening**.
2. Hold your selected Hyper key, press the letter or digit once and release both keys on the **same supported USB Magic Keyboard**. For example, hold **Caps Lock** and press **K**. Turning Caps Lock on and then pressing K won’t match.
3. For locked use, [approve the script](#allow-while-mac-is-locked), lock the Mac and repeat the gesture. Only the saved script shortcut works this way. General remapping stays paused. macOS still receives the physical keys, so Caps Lock may toggle or a character may appear in the password field.

Pressing all four physical modifiers still works when Hyper Key is off or an unlocked app is using Secure Input. The same locked-access setting applies to both gestures.

To verify the shortcut without running your real script, follow [Test the shortcut](#test-the-shortcut). Use the same Hyper combination for both tests, starting a fresh test before locking.

## From a script

Replace the example path with your trusted executable. Both the app and CLI save to `~/.config/chordrunner/config.json` and restart the login agent without running the script.

```sh
./bin/chordrunner configure ctrl+opt+cmd+j "$HOME/.local/bin/my-action"
./bin/chordrunner status
```

- **Shortcut.** Use two or more of `ctrl`, `opt`, `cmd`, `shift`, including `ctrl` or `cmd`, then a physical A–Z or 0–9 key. Either side works for physical modifiers. An extra modifier prevents an ordinary match. Use `ctrl+opt+shift+cmd+k` for Hyper + K. The Caps Lock toggle state does not count as a modifier.
- **Script.** Use an absolute path. Shell scripts need a shebang such as `#!/bin/zsh` and execute permission. Put any arguments inside the script. It runs as you, from your home directory, with no interactive shell. Use absolute paths to tools.
- **Locked access.** Use `configure SHORTCUT SCRIPT [--allow-locked [FINGERPRINT] | --disallow-locked]`. Omitting the flag preserves approval for the same path and leaves a new path unlocked only. After [reviewing the executable](#allow-while-mac-is-locked), use `--allow-locked` to approve the current version, or supply its reviewed fingerprint as `--allow-locked FINGERPRINT` or `--allow-locked=FINGERPRINT` to reject changes since review. Use `--disallow-locked` to revoke. Check `status` for the saved permission.

### Configure Hyper Key from the CLI

The CLI uses the same settings in `~/.config/chordrunner/hyper.json`. Use `caps-lock` or prefix `control`, `shift`, `option` or `command` with `left-` or `right-`.

| Task | Command |
|---|---|
| Check the current state | `./bin/chordrunner hyper-key status` |
| Enable Right Option as Hyper | `./bin/chordrunner hyper-key on right-option` |
| Stop remapping | `./bin/chordrunner hyper-key off` |

## If macOS cannot launch a service

Wait for the [automatic retry](docs/services.md#what-listening-means) to finish. Check **Script Shortcut** or run `./bin/chordrunner status`. Checking status leaves services and permissions alone.

| What you see | What to do |
|---|---|
| Login Items approval | Allow background activity for **ChordRunner**, return to the app and click **Save** if prompted. |
| **Listener out of date** or **Save to restart** | Check the shortcut, script and locked access. Click **Save** and wait for **Listening** before relying on the displayed approval. |
| **Script blocked** | [Review the executable or turn locked access off](#allow-while-mac-is-locked), then save. |
| **Launch failed** | Note the service and exit code. Click **Repair Listener** or run `./bin/chordrunner repair`. Repair uses saved settings and preserves drafts and Input Monitoring. |
| The agent takes too long to stop | Once it stops, reopen ChordRunner and choose **Repair Listener** again. |
| The script moved | Choose its new location, save and review locked access. Repair only if the launch error remains. |

If repair fails again, share the service name and launch error with your administrator.

## Updates

1. For a local build, [reuse the saved signing identity and check compatibility](LOCAL_INSTALLER.md#choose-the-signing-identity). A successful build can still report an incompatible upgrade.
2. Quit the settings app. Leave the services running. Open the compatible **Install ChordRunner.pkg** and complete Installer.
3. Reopen ChordRunner and check **Listening** or **Active** for the features you use. If the listener stopped, review the settings and click **Save**. [Check locked access](#allow-while-mac-is-locked) when upgrading from versions before 1.7.

**Changing signing identities?** First try to recover the original key. An intentional change, including moving from ad hoc signing to a saved identity, requires a one-time migration. Close Installer, [remove the installed version](#remove) with its matching package and open the new installer. Removal preserves your shortcut and script. You may need to approve permissions again.

If Installer reports missing or conflicting ownership or receipt records, stop and [check recovery options](LOCAL_INSTALLER.md#recovery). Never remove the records by hand.

## Remove

### ChordRunner 1.5.2 and later

1. Sign in with the account that set up ChordRunner. Open **ChordRunner** in Applications and choose **ChordRunner → Uninstall ChordRunner…**. This also works from the permission screens.
2. Click **Open Installer**. ChordRunner quits.
3. In **Remove ChordRunner.pkg**, click **Continue**, then **Install** on the Installation Type screen. macOS uses the **Install** button to run the uninstaller. Approving removes ChordRunner. Cancelling before approval leaves the services and permissions unchanged.

If the app cannot open its local uninstaller, quit ChordRunner and double-click **Remove ChordRunner.pkg** from the same build. Both routes preserve your settings and script.

After [removal completes](docs/services.md#removal-checks), check **Privacy & Security → Input Monitoring** for leftover **ChordRunnerHelper** or **ChordRunnerHyperKey** entries. Also check the [keyboard control pane](#allow-keyboard-control) for **ChordRunnerHyperKey**. Remove any remaining entries.

### ChordRunner 1.5.0 and 1.5.1

These versions require a separate step. Locate **Remove ChordRunner.pkg** from the original installation before starting. Quit ChordRunner and run this command from the original login account.

```sh
/Applications/ChordRunner.app/Contents/Resources/chordrunner uninstall
```

After the services stop, double-click that original removal package and approve removal. Cancelling at this stage leaves the app installed with its services stopped. A newer build’s package cannot remove the old version.

## Scope

A root helper detects the shortcut on each supported USB keyboard. It sends only a match timestamp over an authenticated connection. The login agent keeps the script path and runs it as you. It ignores repeats, overlapping runs and launches within one second of the previous launch.

The separate Hyper Key agent processes events locally without logging keystrokes. Both features need an awake Mac and a signed-in user. They cannot run at FileVault startup or after logout. See [services and permissions](docs/services.md) for the checks behind **Listening**, updates and removal.

## Build and test

From `chordrunner/`, run the offline checks.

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

To build signed packages without a disk image, use `./package.sh --packages-only`. The CLI commands `./bin/chordrunner install` and `./bin/chordrunner update` also open macOS Installer. Complete installation there and reopen the app from Applications.

The disk image script builds for the current architecture. It verifies the signatures, package payload, installer hooks and removal package, then mounts the image read-only and compares both packages. Output goes to `build/`. Before distributing the DMG, follow [Apple’s notarization process](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), staple the ticket and regenerate the SHA-256 checksum. Distribute the final image with its matching checksum.

### From a disk image

These instructions apply to a Developer ID-signed, notarized disk image containing **Install ChordRunner.pkg** and **Remove ChordRunner.pkg**. See [Updates](#updates) before changing versions.

1. Obtain the DMG for your Mac’s architecture and its matching checksum through an approved channel. In the download directory, run `shasum -a 256 -c` with the matching `.dmg.sha256` filename and check for `OK`.
2. Sign in to the account that will use the shortcut. Close ChordRunner and stay signed in throughout installation. Open the DMG and double-click **Install ChordRunner.pkg**. Approve macOS Installer. The installer binds the helper to the active console login, even if another administrator authorizes the installation.
3. Open **ChordRunner** from **Applications**. For [Hyper Key](#hyper-key) alone, select its tab. For Script Shortcut, click **Continue** on first use and follow [Permissions](#permissions). Choose your shortcut and script, click **Save**, and check for **Listening**.
4. Eject the image. The installer keeps the matching uninstaller on this Mac. You can also keep the DMG as a backup.

The destination Mac needs no Xcode, Python, Apple Account or signing key. For configuration and status, use the bundled command in place of `./bin/chordrunner`.

```sh
/Applications/ChordRunner.app/Contents/Resources/chordrunner status
```

## Hardware test

On the M4 Max running macOS 27.0.1, a development build of ChordRunner detected **⌃⌥⌘J** on the shared USB Magic Keyboard. The root detector had Input Monitoring. Its separate login agent ran a harmless script as the login user once before locking, once while locked and once after unlocking. The launch times were checked against the macOS lock and unlock events.

Changing both settings and rejecting an invalid shortcut were tested. This check covered one Mac and one login session. Reboot and keyboard reconnection still need verification.
