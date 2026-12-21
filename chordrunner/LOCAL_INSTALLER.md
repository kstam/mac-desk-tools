# Build a local ChordRunner installer

Use this workflow to install or upgrade ChordRunner on the Mac that builds it. These instructions cover 1.7.0 (build 33). **No Apple Account or Developer Program membership is needed.** For tests only, use [From source](README.md#from-source).

The local build signs ChordRunner, its helper, the login agents and the installer policy executable. **The two `.pkg` files remain unsigned.** Keep them on the build Mac. For distribution, use the [Developer ID and notarization workflow](README.md#create-a-signed-disk-image).

On a managed Mac, confirm IT permits local development, unsigned test packages, the privileged helper and Input Monitoring. If setup triggered a security alert, a policy block or a partial installation, stop and ask IT to review it. Leave trust settings, security controls and installation records intact.

## Choose the signing identity

If you just want to reinstall the exact same build, reuse its original **Install ChordRunner.pkg** and matching **Remove ChordRunner.pkg** if available. A rebuild can produce different bytes even from unchanged source.

For a new build, use your normal macOS login with Xcode Command Line Tools installed (`xcode-select --install` if needed). Start in the repository root. All later commands run from `chordrunner/`. Check that the branch, commit and local changes are the ones you intend to build.

```sh
cd chordrunner
git status --short --branch
git log -1 --oneline
/usr/bin/python3 -IB local_signing.py resolve
```

The last command is read-only. **A new checkout does not mean you need a new key.** The saved fingerprint lives in `~/.config/chordrunner/signing-identity`, outside the checkout. The private key stays in Keychain.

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
| `The installed ChordRunner receipt is compatible with this package.` | Quit the settings app and install in place. Leave the services running. |
| Successful build with no preflight message | Expected for a fresh install with no app, owner record or receipt. If you expected an upgrade, check the installation first. |
| `Local installation check stopped.` | Stop before opening Installer. Read the reason and follow the recovery steps below. |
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

1. In Finder, use **Go → Go to Folder** and paste the printed directory. Double-click **Install ChordRunner.pkg** and complete macOS Installer yourself. Save the matching **Remove ChordRunner.pkg** alongside it.
2. Open ChordRunner from Applications. For [Hyper Key](README.md#hyper-key) alone, select that tab and follow its setup, then skip to step 3. For **Script Shortcut**, click **Continue** on first use. Follow [the permission steps](README.md#permissions) for **ChordRunner** in Login Items and **ChordRunnerHelper** in Input Monitoring. Record a shortcut or review your existing one, choose your script and click **Save** if needed. Wait for **Listening**. Older settings allow unlocked use only. [Approve the script for locked use](README.md#allow-while-mac-is-locked) if desired.
3. Run `./bin/chordrunner status` for Script Shortcut or `./bin/chordrunner hyper-key status` for Hyper Key. Check the retained uninstaller in the same shell where you set `pair`.

   ```sh
   retained=$(/Applications/ChordRunner.app/Contents/Resources/chordrunner removal-package) &&
     cmp "$retained" "$pair/Remove ChordRunner.pkg" &&
     echo "Installed removal package matches."
   ```

4. For a harmless Script Shortcut test, follow [Test the shortcut](README.md#test-the-shortcut) with `/usr/bin/true`. Start a fresh test before each unlocked and locked press. For [Hyper Key bindings](README.md#use-hyper-key-with-script-shortcut), use the same Hyper combination for both presses. Expect a new exit 0 each time. The test saves the selected script, so preserve any existing custom binding before replacing it.

## Recovery

- **Missing key or fingerprint.** Unlock or restore the original Keychain. If only the fingerprint file is missing, identify the original certificate with `/usr/bin/security find-identity -p codesigning` and run `./bin/chordrunner setup-signing FINGERPRINT` with its 40-character fingerprint. Two certificates can share a name. Do not create a replacement key to fix a lookup failure.
- **Different signing identity.** Rebuild with the original key if possible. An intentional identity change requires a [one-time migration](README.md#updates). Use the [installed version’s removal procedure](README.md#remove) only after approval. Keep its matching remover until migration succeeds.
- **Same build with different contents or older build.** Reuse the original package or build a newer revision with a higher build number.
- **Partial install, pending receipt or owner mismatch.** Preserve the original installer, settings, scripts and records. Check the [update guidance](README.md#updates) and ask your administrator to review the error. Never remove records manually.
- **Launch failed.** Allow the automatic retry to finish. If the error persists, record the service and exit code and follow [listener troubleshooting](README.md#if-macos-cannot-launch-a-service). Routine updates should not need manual repair.
