# ChordRunner

For ChordRunner tasks, start with [the workflow guide](chordrunner/README.md#install).

- **Build and test only** — Run `./chordrunner/build.sh` from the repository root. No signing setup or hardware is required.
- **Local install or upgrade** — Follow [the local installer runbook](chordrunner/LOCAL_INSTALLER.md). A fresh checkout can already have a saved identity on this Mac. Check it before creating a key. Read the preflight result even on exit 0.
- **Installer handoff** — Give the developer the absolute package paths from this run and the compatibility result. Leave Installer and macOS approval prompts to the developer unless they have explicitly requested otherwise. Keep local packages on the build Mac.
- **Distribution** — Use the [Developer ID workflow](chordrunner/README.md#create-a-signed-disk-image) only for a release build. The local test packages are unsigned.
