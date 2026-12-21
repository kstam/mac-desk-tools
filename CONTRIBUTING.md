# Contributing

Keep each tool independently usable and documented. Put changes with the component they affect and keep Dell-specific setup out of ChordRunner. Read [the repository’s development and safety instructions](AGENTS.md) before making changes.

## Test offline

Use simulated hardware, disposable preferences and temporary executables. Get explicit approval before changing live services, permissions, sleep settings or the display link on someone’s Mac.

- For the full repository, follow [Check the repository](README.md#check-the-repository). Fetch the locked Rust dependencies once before running the offline suite.
- For ChordRunner alone, run `./chordrunner/build.sh` from the repository root. For WD25 Awake alone, run `./wd25-awake/build.sh`. Both checks work without signing setup.
- For the Rust CLI, follow [Test without hardware](wd25-ddc/README.md#test-without-hardware). For setup scripts, run `cd setup` and `/usr/bin/python3 -B -m unittest discover -s tests -v`.

Cover failure and recovery paths. For DDC changes, keep the protocol validator and IOKit write allowlist in sync. Require `MSTM_CTRL` to stay at zero throughout the operation. Never write to it, even during cleanup. Preserve final verification while holding the per-user lock. Send an input selection once and check the result separately. For ChordRunner changes, keep keyboard detection separate from user-session script execution and increment `CFBundleVersion` when an executable changes.

## Submit a change

Explain the behavior change and how you checked it. Report physical checks separately from offline results, with the relevant Mac model, macOS version, wiring and firmware when available. Keep personal information, device identifiers, credentials and local build output out of reports and patches. Send security reports privately using the [security policy](SECURITY.md).
