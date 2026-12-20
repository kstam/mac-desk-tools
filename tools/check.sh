#!/bin/sh
# Offline build and regression checks. No install, permission prompts or DDC.
set -eu
cd "$(dirname "$0")/.."
if ! command -v cargo >/dev/null 2>&1 && [ -x /opt/homebrew/opt/rustup/bin/cargo ]; then
    export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
fi
(
    cd wd25-ddc
    cargo fmt --check
    cargo clippy --offline --all-targets --locked -- -D warnings
    cargo test --offline --locked
    cargo test --offline --locked --release
)
./chordrunner/build.sh
./wd25-awake/build.sh
(
    cd setup
    /usr/bin/python3 -B -m unittest discover -s tests -v
)
