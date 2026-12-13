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
# Serialize startup/cleanup. Both wrapper and listener inherit the advisory
# lock, so killing the wrapper alone cannot orphan an unprotected listener.
if [ "$#" = 4 ]; then
    exec /usr/bin/perl -MFcntl=:flock -e '
        $^F = 255;
        open my $guard, ">>", shift or die $!;
        my $mode = flock($guard, LOCK_EX | LOCK_NB) ? "guarded" :
            $!{EWOULDBLOCK} ? "busy" : die $!;
        exec "/bin/sh", @ARGV, $mode or die $!;
    ' "$lock.guard" "$0" "$@"
fi
if [ -d "$lock" ] && [ ! -f "$lock/managed" ]; then
    # A pre-upgrade listener might still own this directory.
    set -- "$1" "$2" "$3" "$4" busy
fi
if [ "$5" = busy ]; then
    : > "$lock/stop"
    "$cli" --autostart=false do -s "$sid" -e 'assert(rex.session.view{})' >/dev/null
    exit
fi
mkdir -p "$lock"
: > "$lock/managed"
rm -f "$lock/stop"
trap 'rm -f "$lock/stop" "$lock/managed"; rmdir "$lock"' EXIT
"$cli" --autostart=false do -s "$sid" "$root/accordion.lua" --fail-fast \
    "sid=$sid" "wid=$wid" discover=true minimum_rows=6 "control=$lock/stop" \
    >"$lock.log" 2>&1 || { tail -n 6 "$lock.log" >&2; exit 1; }
rm -f "$lock.log"
