#!/bin/sh
# Keep the old lifetime guard for interoperation with already running tabs.
set -eu
umask 077
cli=$1 root=$2 sid=$3 wid=$4
case "$sid$wid" in *[!a-zA-Z0-9:-]*) exit 2;; esac
base="$HOME/Library/Caches/parfocal"
store="$HOME/Library/Application Support/parfocal"
mkdir -p "$base" "$store"
lock="$base/$sid-$wid"
journal="$store/$sid-$wid.json"

# The FD form locks the open file description, inherited by the listener.
# Serialize status probes with startup. Only EX_TEMPFAIL means contention.
exec 8>>"$lock.probe" 9>>"$lock.guard"
/usr/bin/lockf 8
busy=false
/usr/bin/lockf -s -t 0 9 || { rc=$?; [ "$rc" = 75 ] || exit "$rc"; busy=true; }
if [ -d "$lock" ] && [ ! -f "$lock/managed" ]; then busy=true; fi

# Never let a stale Keep choice stop a new runner or discard another record.
if [ "${5-}" = keep ]; then
    if "$busy" || [ ! -f "$journal" ] || [ -z "${6-}" ] ||
        ! digest=$(/usr/bin/openssl dgst -sha256 < "$journal") || [ "$digest" != "$6" ]; then
        echo "Controller or journal changed; check Status again" >&2
        exit 1
    fi
    rm "$journal"
    printf 'Stopped: kept current layout\n' > "$lock.status.tmp"
    mv "$lock.status.tmp" "$lock.status"
    exit
fi
if [ "${5-}" = status ]; then
    if "$busy"; then
        if [ -f "$lock.status" ]; then head -n 2 "$lock.status"
        else echo "Starting: waiting for controller"; fi
    elif [ -f "$journal" ]; then
        echo "Stopped: recovery pending; toggle to restore"
        if [ -f "$lock.status" ]; then head -n 1 "$lock.status"; else echo; fi
        # Still report pending recovery if Keep cannot be offered safely.
        if digest=$(/usr/bin/openssl dgst -sha256 < "$journal"); then
            printf '%s\n' "$digest"
        fi
    elif [ -f "$lock.status" ] && grep -q '^Stopped:' "$lock.status"; then
        head -n 2 "$lock.status"
    elif [ -f "$lock.status" ] || [ -d "$lock" ] || [ -f "$lock.log" ]; then
        echo "Stopped: unexpected exit; check log and layout"
    else
        echo "Off: no controller"
    fi
    exit
fi
if "$busy"; then
    : > "$lock/stop"
    exec 8>&-
    "$cli" --autostart=false do -s "$sid" -e 'assert(rex.session.view{})' >/dev/null
    exit
fi
mkdir -p "$lock"
: > "$lock/managed"
rm -f "$lock/stop" "$lock.status" "$lock.status.tmp"
trap 'rm -f "$lock/stop" "$lock/managed"; rmdir "$lock"' EXIT
generation=$(/usr/bin/uuidgen)
recover=false
if [ -f "$journal" ]; then recover=true; fi
exec 8>&-
case "${5-}" in
    chrome_rows=*) set -- "$5" ;;
    *) set -- ;;
esac
"$cli" --autostart=false do -s "$sid" "$root/accordion.lua" --fail-fast \
    "sid=$sid" "wid=$wid" discover=true "control=$lock/stop" \
    "status=$lock.status" "wrapper=$$" "journal=$journal" "recover=$recover" "generation=$generation" "$@" \
    >"$lock.log" 2>&1 || { tail -n 6 "$lock.log" >&2; exit 1; }
rm -f "$lock.log"
