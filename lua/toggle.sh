#!/bin/sh
# Keep the old lifetime guard for interoperation with already running tabs.
set -eu
umask 077
cli=$1 root=$2 sid=$3 wid=$4
[ -n "$sid" ] && [ -n "$wid" ] || { echo 'Missing session or window ID' >&2; exit 2; }
case "$sid$wid" in *[!a-zA-Z0-9:-]*) echo 'Invalid session or window ID' >&2; exit 2;; esac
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
stage="$lock.stage"
# The public directory is always published and retired WITH its marker.
# An interrupted private stage can be emptied only of our own marker.
blocked=
if ! "$busy"; then
    if [ -d "$lock" ] && [ ! -f "$lock/managed" ]; then
        blocked="unmarked legacy directory; verify the old listener before cleanup"
    elif [ -L "$stage" ] || [ -e "$stage" ]; then
        if [ -L "$stage" ] || ! { rm -f "$stage/managed" && rmdir "$stage"; } 2>/dev/null; then
            blocked="cleanup blocked; inspect $stage"
        fi
    fi
fi
if [ -n "$blocked" ]; then
    if [ "${5-}" = status ]; then echo "Stopped: $blocked"; exit; fi
    echo "$blocked" >&2
    exit 1
fi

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
        if [ -f "$lock.status" ]; then
            first=$(head -n 1 "$lock.status")
            case "$first" in
                *'recovery retryable'*)
                    echo "Stopped: recovery retryable; see details"
                    printf '%s\n' "$first"
                    ;;
                *'recovery blocked'*)
                    echo "Stopped: recovery blocked; see details"
                    printf '%s\n' "$first"
                    ;;
                Stopped:*)
                    echo "Stopped: recovery pending; see details"
                    printf '%s\n' "$first"
                    ;;
                *)
                    echo "Stopped: recovery pending; unexpected exit"
                    echo "Last observed: $first"
                    ;;
            esac
        else
            echo "Stopped: recovery pending; toggle to restore"
            echo
        fi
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
column=
case "${5-}" in
    column=*)
        column=${5#column=}
        case "$column" in ''|*[!a-zA-Z0-9:-]*) echo 'Invalid column request' >&2; exit 2;; esac
        shift
        ;;
esac
if "$busy"; then
    if [ -n "$column" ]; then
        [ -f "$lock/columns" ] && [ ! -f "$lock/stop" ] ||
            { echo "Stop the tab accordion before selecting columns" >&2; exit 1; }
        [ ! -f "$lock/stop.column" ] ||
            { echo "Column request still pending" >&2; exit 1; }
        printf '%s\n' "$column" > "$lock/request.tmp"
        mv "$lock/request.tmp" "$lock/stop.column"
    else
        : > "$lock/stop"
    fi
    if [ -z "$column" ]; then exec 8>&-; fi
    # Cleanup also takes the probe. Until we release it, only the listener
    # can consume the request. unlink(2) races the listener's rename(2):
    # exactly one succeeds, with no destination for either to trip over.
    settle() {
        if unlink "$lock/stop.column" 2>/dev/null; then
            echo "Column request not confirmed; check Parfocal: Status" >&2
            exit 1
        elif ! [ -d "$lock" ] || ! [ -x "$lock" ] || [ -e "$lock/stop.column" ]; then
            echo "Column request could not be withdrawn and may still run; check Parfocal: Status" >&2
            exit 1
        fi
        exit 0 # The listener claimed it.
    }
    if ! "$cli" --autostart=false do -s "$sid" -e 'assert(rex.session.view{})' >/dev/null; then
        [ -n "$column" ] || exit 1
        settle
    fi
    if [ -n "$column" ]; then
        n=0
        while [ -f "$lock/stop.column" ] && [ "$n" -lt 10 ]; do
            sleep .01
            n=$((n+1))
        done
        settle
    fi
    exit 0
fi
if [ -n "$column" ] && [ -f "$journal" ]; then
    echo "Tab recovery pending; use Toggle Accordion to restore or Status to keep the current layout" >&2
    exit 1
fi
if [ ! -d "$lock" ]; then
    mkdir "$stage"
    : > "$stage/managed"
    mv "$stage" "$lock"
fi
cleanup_requests() {
    rm -f "$lock/columns" "$lock/stop.column" "$lock/stop.column.claimed" "$lock/request.tmp" "$lock/stop"
}
cleanup_requests
rm -f "$lock.status" "$lock.status.tmp"
cleanup() {
    # Serialize marker removal with publication; the lifetime guard stays held.
    exec 8>>"$lock.probe"
    /usr/bin/lockf 8
    cleanup_requests
    mv "$lock" "$stage"
    rm -f "$stage/managed"
    # Preserve unexpected files. Status names the obstruction on next probe.
    rmdir "$stage" 2>/dev/null || :
}
trap cleanup EXIT
generation=$(/usr/bin/uuidgen)
uid=$(/usr/bin/id -u)
recover=false
if [ -f "$journal" ]; then recover=true; fi
case "${5-}" in
    chrome_rows=*) set -- "$5" ;;
    *) set -- ;;
esac
if [ -n "$column" ]; then
    : > "$lock/columns"
    set -- "$@" "column=$column"
fi
exec 8>&-
"$cli" --autostart=false do -s "$sid" "$root/accordion.lua" --fail-fast \
    "sid=$sid" "wid=$wid" discover=true "control=$lock/stop" \
    "status=$lock.status" "wrapper=$$" "journal=$journal" "recover=$recover" "generation=$generation" \
    "uid=$uid" "$@" \
    >"$lock.log" 2>&1 || {
        if "$recover" && [ -f "$lock.status" ] && grep -Eq '^Stopped: recovery (blocked|retryable):' "$lock.status"; then
            head -n 1 "$lock.status" >&2
        else
            tail -n 6 "$lock.log" >&2
        fi
        exit 1
    }
rm -f "$lock.log"
