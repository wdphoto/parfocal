#!/bin/sh
# One controller per local session/window. A second invocation requests
# restoration, waking the event listener with a read-only session attachment.
set -eu
umask 077
cli=$1 root=$2 sid=$3 wid=$4
case "$sid$wid" in *[!a-zA-Z0-9:-]*) exit 2;; esac
base="$HOME/Library/Caches/parfocal"
mkdir -p "$base"
lock="$base/$sid-$wid"
if ! mkdir "$lock" 2>/dev/null; then
    test -d "$lock"
    : > "$lock/stop"
    "$cli" --autostart=false do -s "$sid" -e 'assert(rex.session.view{})' >/dev/null
    exit
fi
trap 'rm -f "$lock/stop"; rmdir "$lock"' EXIT
"$cli" --autostart=false do -s "$sid" "$root/accordion.lua" --fail-fast \
    "sid=$sid" "wid=$wid" discover=true minimum_rows=6 "control=$lock/stop" \
    >/dev/null 2>"$lock.log"
rm -f "$lock.log"
