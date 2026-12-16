#!/bin/sh
# Safe install/uninstall entry point for the local macOS Rex setup. See INSTALL.md.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec python3 -B "$root/tools/parfocal_install.py" "$@"
