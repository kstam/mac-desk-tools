# ChordRunner services and permissions

See [Script Shortcut](../README.md#script-shortcut) and [Hyper Key](../README.md#hyper-key) for setup instructions. The settings window can close while both features keep running.

## Who handles a keypress?

- **Keyboard detector.** The root helper filters for the configured key and modifiers on wired Apple Magic Keyboards with USB vendor 1452 and product 615. Input Monitoring grants broader access. The helper matches keys per device and never receives the script path.
- **Script runner.** Both XPC peers verify the other executable’s signature. For each match, the detector sends only a timestamp. The login agent runs the script as the installing user. It suppresses repeats, concurrent runs and launches within one second of the previous launch. It records status and exit information. The editor records the boot ID and recording end time in `~/.config/chordrunner/recording.lock` to discard delayed matches.
- **Hyper Key.** The separate agent processes events locally without logging keystrokes or changing the keyboard mapping table. For a four-modifier shortcut, the runner tells the detector which physical Hyper key to watch. It checks the agent process, key and session before accepting a match. Locking or unlocking clears the held key. Inactive sessions and Secure Input in unlocked apps block Hyper matches.

The app stores the executables in `Contents/Helpers` and the service definitions in `Contents/Library/LaunchAgents` and `Contents/Library/LaunchDaemons`. The detector runs as a system service. The configured script agent starts at login. Shortcuts require a signed-in, awake Mac. They cannot run at FileVault startup or after logout.

## How permission checks work

Hyper Key uses a modifying session event tap for shortcuts and observes physical Caps Lock changes only when you select Caps Lock. Apple describes [the two permission checks](https://developer.apple.com/videos/play/wwdc2019/701/) and [the macOS 27.3 privacy changes](https://developer.apple.com/news/?id=oqng0zjk). Only explicit setup can request access. Login, upgrades and status checks never initiate a prompt.

On macOS 27.3, repeated checks in one process can reuse an earlier denial. During setup the agent uses short-lived processes running its signed executable for fresh checks. While access is pending, the agent checks on startup, once after a request and when you leave System Settings or return to ChordRunner. The agent verifies its own access before enabling the filter. Setup checks stop when the filter starts.

## What Listening means

[Listener status](../ui/Management.swift) checks that both jobs are running. The [report](../ListenerReport.swift) must match the current agent process, the installed agent’s code directory hash and the saved shortcut, script and locked approval. Status checks never refresh services or request access.

When macOS reports a stale launch requirement, ChordRunner waits for the system to retry. If the same job still fails and both services are enabled, it refreshes registrations once for that failing service. The login agent and keyboard helper can each need this step.

[Repair Listener](../README.md#if-macos-cannot-launch-a-service) checks for a current launch failure, stops the agent before the helper and waits for both jobs and registrations to disappear. It registers the helper first, then starts the agent.

## How updates are verified

Each launch definition includes the code directory hash of its signed executable. This makes a changed service visible in the job configuration even when the label and path stay the same. The build checks all three hashes against the signed app. macOS still enforces launch requirements and user approval.

Before administrator approval, Installer checks the build number and the signing requirements of the embedded helper and agent. It explains how to migrate if these requirements change. The privileged installer checks the complete receipt, including the main executable, and rejects changed executables with a reused build number. It verifies delivery before saving the new receipt. Setup refreshes registered script services in the user's session and leaves Input Monitoring alone. After an interruption, review the settings and click **Save** if the listener is stopped.

The installer records the login ID in `/private/var/db/local.chordrunner.owner` and the approved build in `/private/var/db/local.chordrunner.receipt`. Only root can change these records. A temporary pending record binds the two installation stages to the same login and payload. The per-user activation marker only tracks service refreshes.

On launch after an upgrade, ChordRunner refreshes an enabled Hyper Key job if its recorded executable hash still belongs to an older build. It preserves your key selection. Disabled services and pending approvals stay untouched. Checking status never registers a service or triggers a permission request.

## Removal checks

The installer keeps the matching removal package in `/private/var/db/local.chordrunner/`. After approval it checks the account and build, then runs the verified app as the original user to unregister the services.

Starting with 1.5.4, if the app exits with status 9 after unregistering, Installer makes one fresh check of registrations and jobs. It stops if it cannot confirm shutdown. Installer requests permission resets separately and rechecks the account, app, receipt and jobs before deleting anything. Follow [Remove](../README.md#remove) for your installed version.
