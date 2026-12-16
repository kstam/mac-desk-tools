#!/bin/sh
set -eu
exec /usr/bin/python3 -I -B "$(dirname "$0")/setup_betterdisplay.py" "$@"
