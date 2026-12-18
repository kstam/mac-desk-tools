# ChordRunner

ChordRunner runs one executable when you press a shortcut on a supported USB Magic Keyboard. It listens while you are signed in, including when the screen is locked. It does not consume the keys. Choose a combination that other apps leave unused.

## Install

You need macOS 14 or later, current Xcode Command Line Tools (`xcode-select --install`) and administrator approval. Run all commands in this README from the **ChordRunner directory** containing `build.sh`, as the login user who will own the shortcut.

Connect the keyboard to this Mac over USB. If you use a KVM, select this Mac first. Run the read-only check.

```sh
./bin/chordrunner check
```

The check looks for the Swift compiler and the exact USB keyboard model supported by the detector. It does not ask for permissions or read keystrokes. Bluetooth, built-in keyboards and other USB models will not trigger the shortcut. For other models, Apple Shortcuts can run a command while the Mac is unlocked.

Close any app with exclusive access to the keyboard. The installer builds and signs the app locally and asks for administrator approval using macOS. If an earlier build is installed, [remove it first](#remove).

```sh
./bin/chordrunner install
```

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

## Hardware test

On the M4 Max running macOS 27.0.1, a development build of ChordRunner detected **⌃⌥⌘J** on the shared USB Magic Keyboard. The root detector had Input Monitoring. Its separate login agent ran a harmless script as the login user once before locking, once while locked and once after unlocking. The launch times were checked against the macOS lock and unlock events.

Changing both settings and rejecting an invalid shortcut were tested. This check covered one Mac and one login session. Reboot and keyboard reconnection still need verification.
