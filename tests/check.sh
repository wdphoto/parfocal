#!/bin/sh
# Non-UI checks only. Do not start a server or touch the account config.
set -u
cd "$(dirname "$0")/.." || exit 1
failed=0
check() {
    name=$1; shift
    if "$@"; then echo "PASS [$name]"
    else echo "FAIL [$name]" >&2; failed=1; fi
}
need() {
    command -v "$1" >/dev/null 2>&1 && return 0
    echo "MISSING [$1]" >&2; failed=1; return 1
}
check 'wrapper syntax' sh -n lua/toggle.sh
if command -v shellcheck >/dev/null 2>&1; then
    check 'shellcheck' shellcheck -s sh lua/toggle.sh
fi
if python3 -c 'import pyflakes' >/dev/null 2>&1; then
    check 'pyflakes' python3 -B -m pyflakes tools tests
fi
if need rex; then
    for test in geometry sharing bottom-bar column-toggle; do
        check "$test" rex --autostart=false --timeout=5s do "tests/$test.lua"
    done
    check 'controller globals' rex --autostart=false --timeout=10s do tests/globals.lua
    stage=$(mktemp -d "${TMPDIR:-/tmp}/parfocal-check.XXXXXXXX") || exit 1
    trap 'rm -rf "$stage"' EXIT
    ln -s "$PWD/lua" "$stage/parfocal" || exit 1
    cp tests/actions.lua "$stage/actions.lua" || exit 1
    check 'mock actions' rex --autostart=false --timeout=5s config check "$stage/actions.lua"
fi
if need python3; then
    unset PYTHONOPTIMIZE
    check 'window ownership' python3 -B tests/window-safety.py
    if need /usr/bin/lockf; then check 'Mac locks' python3 -B tests/locks.py; fi
    if need rex; then
        check 'installer' python3 -B tests/installer.py
        check 'install config' python3 -B tests/install.py --working-tree
    fi
fi
exit "$failed"
