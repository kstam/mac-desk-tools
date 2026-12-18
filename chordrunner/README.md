# ChordRunner

ChordRunner runs one executable when you press a shortcut on a supported USB Magic Keyboard. It listens while you are signed in, including when the screen is locked. It does not consume the keys. Choose a combination that other apps leave unused.

## Install

Use macOS 14 or later. Install as the login account that will use the shortcut, with administrator approval. Choose either the signed disk image or a source build.

### From a disk image

Download the DMG and its matching `.sha256` file from [GitHub Releases](https://github.com/kstam/wd25-ddc/releases). In the download directory, run `shasum -a 256 -c ChordRunner-1.4.0-12-arm64.dmg.sha256`, substituting the filename for your build. Proceed only if the result is `OK`.

On a managed Mac, check that your organization permits a keyboard helper with Input Monitoring. The package needs no Xcode, Python installation, Apple Account or private signing key. Use a build for your Mac’s architecture.

1. Close the ChordRunner settings window and open the **ChordRunner DMG**.
2. Drag **ChordRunner** onto **Applications** in the Finder window. For an update choose **Replace**. Keep the app name unchanged.
3. Eject the disk image. Open **ChordRunner** from **Applications**. On first launch click **Continue** and approve setup. After a replacement the app detects the new build and asks for administrator approval to secure the helper and refresh the services.
4. On first install or reinstall, follow [Permissions](#permissions), review your shortcut and local script, and click **Save**. The Dell switch script is separate. See [setup](../setup/README.md). After an update check that the settings window reports **Listening**. If setup was interrupted, check the permissions and click **Save** to resume.

Opening ChordRunner on the disk image shows instructions. Setup runs only from `/Applications/ChordRunner.app`. If you cancel setup after copying the app, reopen it in Applications to finish.

A free Apple Development signature identifies a development build. It does not provide Developer ID distribution or notarization. Gatekeeper or company policy may block the app or its system helper. If blocked, stop and check with your administrator. Do not disable security controls.

Use the installed command in place of `./bin/chordrunner` for configuration and status on a Mac without the repository.

```sh
/Applications/ChordRunner.app/Contents/Resources/chordrunner status
```

### From source

Install current Xcode Command Line Tools (`xcode-select --install`). Run source commands from the **ChordRunner directory** containing `build.sh`.

Connect the keyboard to this Mac over USB. If you use a KVM, select this Mac first. Run the read-only check.

```sh
./bin/chordrunner check
```

The check looks for the Swift compiler and the exact USB keyboard model supported by the detector. It does not ask for permissions or read keystrokes. Bluetooth, built-in keyboards and other USB models will not trigger the shortcut. For other models, Apple Shortcuts can run a command while the Mac is unlocked.

Close any app with exclusive access to the keyboard. The installer builds and signs the app locally and asks for administrator approval using macOS. For an existing installation, see [Updates](#updates).

```sh
./bin/chordrunner install
```

### Permissions

In **System Settings → General → Login Items & Extensions**, allow **ChordRunner** under **App Background Activity**. The login agent and keyboard helper are registered by the installed app with `SMAppService`. The helper requires administrator approval. If installation stops at the approval message, approve it and continue with `configure`. Do not rerun `install`. You do not need to add the settings app to Open at Login.

In **System Settings → Privacy & Security → Input Monitoring**, enable **ChordRunnerHelper**. If needed, use **⌘⇧G** in the file picker to add `/Applications/ChordRunner.app/Contents/Helpers/ChordRunnerHelper.app`. Check this permission after a rebuild or reinstall. The settings window and script runner do not need Input Monitoring. ChordRunner uses no Accessibility grant or virtual keyboard driver.

The default local build uses an ad hoc signature. Apple requires notarization for apps containing launch daemons. Registration can fail on a Mac that rejects this build. The installer reports the error and does not create legacy jobs. Set `CHORDRUNNER_SIGN_IDENTITY` to sign with a local identity instead. Signing alone does not notarize the app.

## Test the shortcut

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

**Coming from 1.2.0 or earlier?** Before replacing the app in Finder, [remove it using the old version’s uninstaller](#remove). Those builds lack the separate owner record. Removal keeps your settings and script. Approve permissions again after installing the DMG.

Use Finder’s **Replace** and then launch the new app from Applications, or use `./bin/chordrunner update` from source with the original signing identity. Updates keep local settings and do not reset Input Monitoring. A change of signing identity may require [removal](#remove) and fresh approval.

Finder replaces the bundle before ChordRunner can check it. The first approved setup records the signing requirements and build in `/private/var/db/local.chordrunner.receipt`. Subsequent setup checks the app, agent and helper against this record. A different signer, an older build or changed binaries under the same build number stop setup. Copy the approved build back to Applications to recover. Upgrades from 1.3.0 keep the existing owner and establish the first receipt on approval.

The installer records the numeric login ID in `/private/var/db/local.chordrunner.owner`. Only root can change this record, which determines which login account can connect to the privileged helper. Each Mac gets its own record. Your script and shortcut remain in your home directory.

## Remove

Quit ChordRunner. Use the uninstaller bundled with the installed app so the helper and login agent names match that build.

```sh
/Applications/ChordRunner.app/Contents/Resources/chordrunner uninstall
```

You can also run `./bin/chordrunner uninstall` from the source that installed it. Cancelling the administrator prompt leaves the listener and permission unchanged. After approval, the uninstaller stops both jobs, resets the helper’s Input Monitoring permission and removes the installed binaries and settings app. It keeps your settings and script.

If removal stops because the app bundle contains an unexpected file, inspect the file and move it aside before retrying. If macOS cannot reset the permission, remove **ChordRunnerHelper** in **System Settings → Privacy & Security → Input Monitoring**. After installing a new build, approve its helper and configure both settings again.

## Scope

The detector runs as root and subscribes to the chosen key and modifier keys on wired Apple Magic Keyboards with USB vendor 1452 and product 615. Key matching is per device. The Input Monitoring permission is broader than this filter. The detector never receives the script path. For each match it sends only the event timestamp over XPC to a separate runner for the installing account. Each side checks the other executable's code signature. The runner suppresses repeats, concurrent invocations and triggers within one second of the previous launch. The agent records status and exit information. The editor saves the boot identifier and the time recording stopped in `~/.config/chordrunner/recording.lock` so the agent can discard delayed matches.

The app contains both executables in `Contents/Helpers` and the service definitions in `Contents/Library/LaunchAgents` and `Contents/Library/LaunchDaemons`. The detector is a launchd system service. The agent starts at login after configuration. It works in a signed-in session. FileVault startup, sleep and the logged-out screen are unsupported. Only one login account per Mac is supported.

## Build and test

```sh
./build.sh
```

This runs the [CLI and Swift tests](tests/), builds the [settings window](ui/), [keyboard helper](daemon/) and [login agent](agent/) into `build/`, and verifies their signatures and installation layout in a temporary directory. It does not install the app, request permissions or require a keyboard.

### Create a signed disk image

On the signing Mac, install `uv` for the pinned `dmgbuild` packaging tool. Select your Apple Development certificate fingerprint from `security find-identity -v -p codesigning` and run the following command with that fingerprint.

```sh
CHORDRUNNER_SIGN_IDENTITY="YOUR_CERTIFICATE_FINGERPRINT" ./package.sh
```

This builds for the current architecture, signs the disk image, mounts it read-only, verifies the app and Applications link, and prints the SHA-256 digest of the DMG under `build/`. Transfer only the DMG through an approved channel. The signature identifies the developer. The image contains no private key, owner record, shortcut settings or scripts from your home directory.

## Hardware test

On the M4 Max running macOS 27.0.1, a development build of ChordRunner detected **⌃⌥⌘J** on the shared USB Magic Keyboard. The root detector had Input Monitoring. Its separate login agent ran a harmless script as the login user once before locking, once while locked and once after unlocking. The launch times were checked against the macOS lock and unlock events.

Changing both settings and rejecting an invalid shortcut were tested. This check covered one Mac and one login session. Reboot and keyboard reconnection still need verification.
