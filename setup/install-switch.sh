#!/bin/sh
# Install only the executable. Never send a command to the monitor.
set -eu
source_file="$(dirname "$0")/switch-dell-input"
dir="${HOME:?Set HOME first}/.local/bin"
dest="$dir/switch-dell-input"
case "$#:${1:-}" in
    0:|1:--dry-run) apply=no ;;
    1:--apply) apply=yes ;;
    *) echo "Usage: $0 [--dry-run | --apply]" >&2; exit 2 ;;
esac

if [ -L "$dest" ] || [ -e "$dest" ]; then
    if [ ! -L "$dest" ] && [ -f "$dest" ] && cmp -s "$source_file" "$dest" && [ -x "$dest" ]; then
        echo "Already installed at $dest"
        exit 0
    fi
    echo "Review the existing file at $dest before replacing it. No changes made." >&2
    exit 1
fi
if [ "$apply" = no ]; then
    echo "Would install $dest. Run with --apply to install."
    exit 0
fi
mkdir -p "$dir"
stage=$(mktemp "$dir/.switch-dell-input.XXXXXX")
trap 'rm -f "$stage"' EXIT
cat "$source_file" > "$stage"
chmod 700 "$stage"
# Publish a complete file without overwriting a concurrent installation.
ln "$stage" "$dest"
echo "Installed $dest"
