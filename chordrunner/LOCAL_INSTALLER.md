# Build a local ChordRunner installer

Build and install ChordRunner on the same Mac. This guide covers 1.7.0 (build 33) on macOS 14 or later. You need Xcode Command Line Tools and administrator approval for Installer. No Apple Account or Developer Program membership is required.

[Choose a key](#choose-the-signing-identity) · [Build](#build-with-the-saved-key) · [Check compatibility](#decide-whether-to-install) · [Install](#install-and-confirm) · [Recovery](#recovery)

For tests only, see [Build and test](README.md#build-and-test). For Script Shortcut, [check the USB keyboard](README.md#script-shortcut) before building. Skip the keyboard check if you only want Hyper Key.

The local build signs ChordRunner, its helper, the login agents and the installer policy executable. **The two `.pkg` files remain unsigned.** Keep them on the build Mac. For distribution, use the [Developer ID and notarization workflow](README.md#create-a-signed-disk-image).

On a managed Mac, confirm IT permits local development, unsigned test packages, the privileged helper and Input Monitoring. If setup triggered a security alert, a policy block or a partial installation, stop and ask IT to review it. Leave trust settings, security controls and installation records intact.

## Choose the signing identity

To reinstall an identical build, reuse its original **Install ChordRunner.pkg** and matching **Remove ChordRunner.pkg** if available. A rebuild can produce different bytes even from unchanged source.

For a new build, use your normal macOS login. Run `xcode-select --install` if you need the command line tools. Start in the repository root. All later commands run from `chordrunner/`. Check that the branch, commit and local changes are the ones you intend to build.

```sh
cd chordrunner
git status --short --branch
git log -1 --oneline
/usr/bin/python3 -IB local_signing.py resolve
```

The last command is read-only. **Resolve the saved key even in a fresh checkout.** The saved fingerprint lives in `~/.config/chordrunner/signing-identity`, outside the checkout. The private key stays in Keychain.

| Result | Next step |
| --- | --- |
| A 40-character fingerprint | [Build with the saved key](#build-with-the-saved-key). Skip signing setup. |
| `Choose a reusable signing identity` and this is the first local setup for this login | Run the one-time setup below. |
| A previously configured key is missing, invalid or unavailable | [Recover the original identity](#recovery) before rebuilding. |

### One-time setup

```sh
./bin/chordrunner setup-signing
```

This reuses or creates **ChordRunner Local Development** in your default Keychain, checks the signing requirement against two different executables and saves the fingerprint. It leaves trust settings unchanged. Keychain may prompt for access. To select a specific existing identity, use `./bin/chordrunner setup-signing FINGERPRINT` instead.

## Build with the saved key

When changing executables for an update, increase `CFBundleVersion` in [ui/Info.plist](ui/Info.plist) above the installed build. Set `CFBundleShortVersionString` to the intended release version.

```sh
/usr/bin/env -u CHORDRUNNER_SIGN_IDENTITY ./build.sh --local-test
```

This ignores any signing override for this build only and uses the saved key. Avoid ad hoc signing (`CHORDRUNNER_SIGN_IDENTITY=-`) for upgrades because it can tie macOS launch requirements to a single build. The build leaves Installer and services alone.

Wait for the tests and **Verified ChordRunner installer and removal packages**. Keep both files in the exact `build/local-test-…` directory printed at the end. Each run creates a new directory. Plain `./build.sh` only checks temporary packages. `./package.sh` and the CLI install/update commands require release credentials.

## Decide whether to install

**Read the preflight result even if the build exited successfully.** A failed upgrade check can still leave a verified pair of packages.

| Build output or situation | Action |
| --- | --- |
| `The installed ChordRunner receipt is compatible with this package.` | Verify the package pair below, then upgrade in place. Leave the services running. |
| Successful build with no preflight message | Expected for a fresh install with no app, owner record or receipt. If you expected an upgrade, check the installation first. |
| `Local installation check stopped.` | Stop before opening Installer. Read the reason and follow [Recovery](#recovery). |
| Build or tests failed | Fix the reported failure. Do not pick a package from another run. |

### Verify the package pair

From `chordrunner/`, replace the first line with the absolute directory printed by the build. This checks the actual packaged code against the saved certificate and compares the embedded uninstaller with its companion. It does not run any installer hooks.

```sh
pair='/absolute/path/to/build/local-test-XXXXXXXX'
(
	set -eu
	pin=$(/usr/bin/python3 -IB local_signing.py resolve)
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT
	/usr/sbin/pkgutil --expand-full "$pair/Install ChordRunner.pkg" "$tmp/install"
	component="$tmp/install/ChordRunner.pkg"
	app="$component/Payload/ChordRunner.app"
	cmp "$component/Scripts/Remove ChordRunner.pkg" "$pair/Remove ChordRunner.pkg"
	for item in "$app" "$app/Contents/Helpers/ChordRunnerHelper.app" \
			"$app/Contents/Helpers/ChordRunnerHyperKey.app" \
			"$app/Contents/Helpers/ChordRunnerAgent" "$component/Scripts/InstallerPolicy"
	do
		/usr/bin/codesign --verify --strict -R="certificate leaf = H\"$pin\"" "$item"
	done
	/usr/bin/plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"
	/usr/bin/plutil -extract CFBundleVersion raw "$app/Contents/Info.plist"
	echo "Local signatures and removal package match."
)
```

Check that the printed version and build are the ones you intended. `pkgutil --check-signature` checks the outer package and reports `Status: no signature` for these local packages. Do not re-sign the finished app or individual components. Rebuild the pair together so the launch definitions and installation receipt match.

## Install and confirm

Stay signed in as the user who will run ChordRunner. Quit the settings app for an upgrade. In Finder, choose **Go → Go to Folder** and paste the printed directory. Double-click **Install ChordRunner.pkg**, complete Installer and keep the matching **Remove ChordRunner.pkg**.

Check that the installed remover matches the build. Run this in the same shell where you set `pair`.

```sh
retained=$(/Applications/ChordRunner.app/Contents/Resources/chordrunner removal-package) &&
	cmp "$retained" "$pair/Remove ChordRunner.pkg" &&
	echo "Installed removal package matches."
```

Open ChordRunner in Applications and set up only the features you need.

| Feature | Setup | Confirm |
|---|---|---|
| [Script Shortcut](README.md#permissions) | Click **Continue**, approve the helper, then record a shortcut or review the saved settings. | `./bin/chordrunner status` shows **Listening**. Check [locked access](README.md#allow-while-mac-is-locked) separately. |
| [Hyper Key](README.md#hyper-key) | Select the Hyper Key tab, choose a key and turn it on. Follow the permission prompts. | `./bin/chordrunner hyper-key status` shows **Active** while unlocked outside Secure Input. |

For Script Shortcut, [test with `/usr/bin/true`](README.md#test-the-shortcut) before assigning a real action. Preserve any custom binding first. Start a fresh test for each unlocked and locked press and check for a new exit 0. For a [Hyper Key binding](README.md#use-hyper-key-with-script-shortcut), use the same gesture both times.

## Recovery

- **Missing key or fingerprint.** Unlock or restore the original Keychain. If only the fingerprint file is missing, identify the original certificate with `/usr/bin/security find-identity -p codesigning` and run `./bin/chordrunner setup-signing FINGERPRINT` with its 40-character fingerprint. Two certificates can share a name. Do not create a replacement key to fix a lookup failure.
- **Different signing identity.** Rebuild with the original key if possible. An intentional identity change requires a [one-time migration](README.md#updates). Use the [installed version’s removal procedure](README.md#remove) only after approval. Keep its matching remover until migration succeeds.
- **Same build with different contents or older build.** Reuse the original package or build a newer revision with a higher build number.
- **Partial install, pending receipt or owner mismatch.** Preserve the original installer, settings, scripts and records. Ask your administrator to review the error. Never remove records manually.
- **Launch failed.** Allow the automatic retry to finish. If the error persists, record the service and exit code and follow [listener troubleshooting](README.md#if-macos-cannot-launch-a-service). Routine updates should not need manual repair.
