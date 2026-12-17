#!/bin/sh
# One wrapper invocation per tab operation. The shell owns paths, locking and
# process launch; Lua owns layout decisions.
#
# Usage: toggle.sh CLI ROOT SESSION WINDOW [OPERATION] [TOKEN_OR_OPTION]
#   (no operation)                 start/stop the whole-tab accordion
#   status                         print title, detail, token and metadata lines
#   keep TOKEN                     discard the journal matching TOKEN
#   column=REVISION:BLOCK_ID       queue a focused-column request
#   chrome_rows=N                  sizing override (argument 5 or, with column, 6)
#
# Status output is four lines: title, detail, optional token, then
# `state=... category=... code=...`. Status files keep that metadata on line 1
# for internal classification; legacy two-line files still parse.
set -eu
umask 077
cli=$1 root=$2 sid=$3 wid=$4
[ -n "$sid" ] && [ -n "$wid" ] || { echo 'Missing session or window ID' >&2; exit 2; }
case "$sid$wid" in *[!a-zA-Z0-9:-]*) echo 'Invalid session or window ID' >&2; exit 2;; esac
base="$HOME/Library/Caches/parfocal"
store="$HOME/Library/Application Support/parfocal"
mkdir -p "$base" "$store"
old_lock="$base/$sid-$wid"
new_lock="$store/$sid-$wid"
lock="$new_lock"
journal="$store/$sid-$wid.json"
status_file="$store/$sid-$wid.status"
log_file="$store/$sid-$wid.log"
legacy_status="$old_lock.status"
# The lifetime guard lives in Application Support because cleanup tools purge
# Caches. The legacy Caches guard is still locked during the transition so a
# listener started by an older install cannot overlap a new one.
guard="$store/$sid-$wid.guard"
legacy_guard="$base/$sid-$wid.guard"
probe="$store/$sid-$wid.probe"
operation=${5-}
column=
chrome_rows=
case "$operation" in
    column=*)
        column=${operation#column=}
        case "$column" in ''|*[!a-zA-Z0-9:-]*) echo 'Invalid column request' >&2; exit 2;; esac
        chrome_rows=${6-}
        ;;
    chrome_rows=*) chrome_rows=$operation ;;
esac
case "$chrome_rows" in
    '') ;;
    chrome_rows=*)
        chrome_value=${chrome_rows#chrome_rows=}
        case "$chrome_value" in
            ''|*[!0-9]*) echo 'Invalid chrome_rows option' >&2; exit 2 ;;
        esac
        ;;
    *) echo 'Invalid chrome_rows option' >&2; exit 2 ;;
esac
case "$operation" in
    ''|status|keep) ;;
    column=*|chrome_rows=*) ;;
    *) echo "Unknown operation: $operation" >&2; exit 2 ;;
esac

# The FD form locks the open file description, inherited by the listener.
# Probes have a bounded wait so a stalled server cannot wedge the tab. The
# legacy Caches probe is also locked during the transition so old listeners'
# cleanup and senders serialize with this wrapper.
legacy_probe="$base/$sid-$wid.probe"
claim_file="$store/$sid-$wid.claim"
mode_file="$store/$sid-$wid.mode"
probe_timeout() {
    if [ "$operation" = status ]; then
        printf 'Busy: another operation holds the tab probe; retry\n\n\nstate=unknown category=busy code=busy\n'
        exit
    fi
    echo 'Parfocal busy: another operation holds the tab probe; retry' >&2
    exit 1
}
exec 8>>"$probe" 6>>"$legacy_probe" 9>>"$guard"
if ! /usr/bin/lockf -s -t 2 8; then probe_timeout; fi
if ! /usr/bin/lockf -s -t 2 6; then probe_timeout; fi
busy=false busy_new=false busy_old=false
if /usr/bin/lockf -s -t 0 9; then
    :
else
    rc=$?
    [ "$rc" = 75 ] || exit "$rc"
    busy=true busy_new=true
fi
# Compatibility lock for listeners started before the guard moved. The
# listener inherits this FD too, so old and new wrappers exclude each other
# for as long as the legacy file exists at its original path.
exec 7>>"$legacy_guard"
if ! "$busy"; then
    if /usr/bin/lockf -s -t 0 7; then
        :
    else
        rc=$?
        [ "$rc" = 75 ] || exit "$rc"
        busy=true busy_old=true
    fi
fi
# New listeners keep control markers in Application Support. Only an old
# listener still uses the Caches control directory.
if "$busy_old"; then lock="$old_lock"; fi
stage="$lock.stage"

# Status files are three lines: metadata, human message, observation. The
# old two-line form is read as a fallback for a listener running older Lua.
meta_state=none meta_category=none meta_code=none
# status_source: new/legacy while a listener runs; auto uses the newer file.
status_source=auto
load_status() {
    status_path=
    if [ "$status_source" = new ]; then
        if [ -f "$status_file" ]; then status_path=$status_file; else return 1; fi
    elif [ "$status_source" = legacy ]; then
        if [ -f "$legacy_status" ]; then status_path=$legacy_status; else return 1; fi
    elif [ -f "$status_file" ] && [ -f "$legacy_status" ]; then
        if [ "$legacy_status" -nt "$status_file" ]; then status_path=$legacy_status
        else status_path=$status_file; fi
    elif [ -f "$status_file" ]; then status_path=$status_file
    elif [ -f "$legacy_status" ]; then status_path=$legacy_status
    else return 1; fi
    first= second= third=
    {
        IFS= read -r first || :
        IFS= read -r second || :
        IFS= read -r third || :
    } < "$status_path"
    meta_state=none meta_category=none meta_code=none
    case "$first" in
        state=*)
            set -f
            for field in $first; do
                case "$field" in
                    state=*) meta_state=${field#state=} ;;
                    category=*) meta_category=${field#category=} ;;
                    code=*) meta_code=${field#code=} ;;
                esac
            done
            set +f
            human=$second
            observed=$third
            ;;
        *)
            human=$first
            observed=$second
            case "$human" in
                Active:*) meta_state=active ;;
                Paused:*) meta_state=paused ;;
                Stopped:*) meta_state=stopped ;;
                Starting:*) meta_state=starting ;;
            esac
            case "$human" in
                *'recovery retryable'*) meta_category=retryable ;;
                *'recovery blocked'*) meta_category=blocked ;;
                Stopped:*) if [ "$meta_category" = none ]; then meta_category=stopped; fi ;;
            esac
            ;;
    esac
    if [ "$meta_state" = none ]; then
        case "$human" in
            Active:*) meta_state=active ;;
            Paused:*) meta_state=paused ;;
            Stopped:*) meta_state=stopped ;;
            Starting:*) meta_state=starting ;;
        esac
    fi
    return 0
}
emit_status() {
    printf '%s\n%s\n%s\n%s\n' "$1" "$2" "${3-}" "$4"
}

# The public directory is always published and retired WITH its marker.
# An interrupted private stage can be emptied only of our own marker.
blocked=
if ! "$busy"; then
    if { [ -d "$new_lock" ] && [ ! -f "$new_lock/managed" ]; } ||
        { [ -d "$old_lock" ] && [ ! -f "$old_lock/managed" ]; }; then
        blocked="unmarked legacy directory; verify the old listener before cleanup"
    elif [ -L "$stage" ] || [ -e "$stage" ]; then
        if [ -L "$stage" ] || ! { rm -f "$stage/managed" && rmdir "$stage"; } 2>/dev/null; then
            blocked="cleanup blocked; inspect $stage"
        fi
    fi
fi
if [ -n "$blocked" ]; then
    if [ "$operation" = status ]; then
        emit_status "Stopped: $blocked" "" "" "state=stopped category=none code=blocked"
        exit
    fi
    echo "$blocked" >&2
    exit 1
fi

# Never let a stale Keep choice stop a new runner or discard another record.
if [ "$operation" = keep ]; then
    token=${6-}
    if "$busy" || [ ! -f "$journal" ] || [ -z "$token" ] ||
        ! digest=$(/usr/bin/openssl dgst -sha256 < "$journal") || [ "$digest" != "$token" ]; then
        echo "Controller or journal changed; check Status again" >&2
        exit 1
    fi
    now=$(/bin/date '+%Y-%m-%d %H:%M:%S')
    rm "$journal"
    printf 'state=stopped category=kept code=kept\nStopped: kept current layout\nlast observed %s | revision - | wrapper pid -\n' "$now" > "$status_file.tmp"
    mv "$status_file.tmp" "$status_file"
    exit
fi
if [ "$operation" = status ]; then
    if "$busy"; then
        if "$busy_old"; then status_source=legacy
        elif "$busy_new"; then status_source=new; fi
        if load_status; then
            emit_status "$human" "$observed" "" "state=$meta_state category=$meta_category code=$meta_code"
        else
            emit_status "Starting: waiting for controller" "" "" "state=starting category=none code=starting"
        fi
    elif [ -f "$journal" ]; then
        status_source=auto
        token=
        if digest=$(/usr/bin/openssl dgst -sha256 < "$journal"); then token=$digest; fi
        if load_status; then
            title=
            detail=$human
            category=$meta_category
            case "$meta_category" in
                retryable)
                    title='Stopped: recovery retryable; see details'
                    ;;
                blocked)
                    title='Stopped: recovery blocked; see details'
                    ;;
                *)
                    if [ "$meta_state" = stopped ]; then
                        title='Stopped: recovery pending; see details'
                    else
                        title='Stopped: recovery pending; unexpected exit'
                        detail="Last observed: $human"
                    fi
                    category=stopped
                    ;;
            esac
            case "$detail" in
                'Stopped: recovery retryable: '*) detail=${detail#'Stopped: recovery retryable: '} ;;
                'Stopped: recovery blocked: '*) detail=${detail#'Stopped: recovery blocked: '} ;;
                'Stopped: recovery pending: '*) detail=${detail#'Stopped: recovery pending: '} ;;
            esac
            emit_status "$title" "$detail" "$token" "state=stopped category=$category code=$meta_code"
        else
            emit_status "Stopped: recovery pending; toggle to restore" "" "$token" "state=stopped category=stopped code=recovery_pending"
        fi
    elif load_status; then
        if [ "$meta_state" = stopped ]; then
            emit_status "$human" "$observed" "" "state=$meta_state category=$meta_category code=$meta_code"
        else
            lf=$log_file
            if [ ! -f "$lf" ] && [ -f "$old_lock.log" ]; then lf=$old_lock.log; fi
            emit_status "Stopped: unexpected exit; check log and layout" "log: $lf" "" "state=stopped category=stopped code=unexpected_exit"
        fi
    elif [ -d "$lock" ] || [ -f "$log_file" ] || [ -f "$old_lock.log" ]; then
        lf=$log_file
        if [ ! -f "$lf" ] && [ -f "$old_lock.log" ]; then lf=$old_lock.log; fi
        emit_status "Stopped: unexpected exit; check log and layout" "log: $lf" "" "state=stopped category=stopped code=unexpected_exit"
    else
        emit_status "Off: no controller" "" "" "state=off category=none code=off"
    fi
    exit
fi

if "$busy"; then
    # Caches may have been purged while the listener still holds the guard.
    # Recreate the public directory with its marker, serialized by the probe.
    if [ ! -d "$lock" ]; then
        if [ -L "$stage" ] || [ -e "$stage" ]; then
            echo "cleanup blocked; inspect $stage" >&2
            exit 1
        fi
        mkdir "$stage"
        : > "$stage/managed"
        mv "$stage" "$lock"
        if [ -f "$mode_file" ] && [ "$(sed -n '1p' "$mode_file")" = columns ]; then
            : > "$lock/columns"
        fi
    fi
    printf 'op=request\n'
    if [ -n "$column" ]; then
        [ -f "$lock/columns" ] && [ ! -f "$lock/stop" ] ||
            { echo "Stop the tab accordion before selecting columns" >&2; exit 1; }
        [ ! -f "$lock/stop.column" ] ||
            { echo "Column request still pending" >&2; exit 1; }
        printf '%s\n' "$column" > "$lock/request.tmp"
        mv "$lock/request.tmp" "$lock/stop.column"
    else
        stop_token=
        if [ ! -f "$lock/stop" ]; then
            stop_token=$(/usr/bin/uuidgen)
            printf '%s\n' "$stop_token" > "$lock/stop"
        fi
    fi
    # Hold the probe across the wake, including whole-tab stops. Cleanup and
    # a new startup also take it, so only this invocation can withdraw the
    # marker it just wrote or observe the listener's claim.
    # unlink(2) races the listener's rename(2): exactly one succeeds, with no
    # destination for either to trip over.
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
    # The controller reads control markers on client_connected, startup and
    # non-owner disconnect; this read-only session view just wakes it. Never
    # use a resize here.
    # Rex's --timeout does not bound a running rex do, so enforce a wall-clock
    # deadline, terminate and reap the CLI before withdrawing or retrying.
    wake_cli() {
        "$cli" --autostart=false --timeout=2s do -s "$sid" -e 'assert(rex.session.view{})' \
            6>&- 7>&- 8>&- 9>&- >/dev/null 2>&1 &
        wake_pid=$!
        n=0
        while kill -0 "$wake_pid" 2>/dev/null && [ "$n" -lt 35 ]; do
            sleep .05
            n=$((n+1))
        done
        if kill -0 "$wake_pid" 2>/dev/null; then
            # Probes and guard FDs were closed for the wake command, so
            # terminating and reaping just the launched process is enough.
            kill -9 "$wake_pid" 2>/dev/null || :
            wait "$wake_pid" 2>/dev/null || :
            return 124
        fi
        if wait "$wake_pid"; then return 0; else return $?; fi
    }
    if ! wake_cli; then
        if [ -n "$column" ]; then settle; fi
        # Withdraw only the stop marker this invocation wrote. A retry must
        # not cancel an earlier stop that is still pending for the listener.
        # Holding both probes means no other wrapper can replace the marker.
        # Old listeners do not claim by rename; leave their marker pending.
        if [ -n "$stop_token" ] && "$busy_new" && [ -f "$claim_file" ]; then
            if unlink "$lock/stop" 2>/dev/null; then
                echo "Stop request not confirmed; check Parfocal: Status" >&2
                exit 1
            fi
            if [ ! -d "$lock" ] || [ ! -x "$lock" ] || [ -e "$lock/stop" ]; then
                echo "Stop request could not be withdrawn and may still run; check Parfocal: Status" >&2
                exit 1
            fi
            printf 'Stopping: stop claimed; check Parfocal: Status\n'
            exit 0
        fi
        echo "Stop request may still run; check Parfocal: Status" >&2
        exit 1
    fi
    if [ -n "$column" ]; then
        # 30 * 0.05 s is roughly 1.8 s on macOS sleep overhead; the adapter
        # waits 8 s, leaving room for probe contention and the wake deadline.
        n=0
        while [ -f "$lock/stop.column" ] && [ "$n" -lt 30 ]; do
            sleep .05
            n=$((n+1))
        done
        settle
    fi
    printf 'Stopping: stop requested; check Parfocal: Status\n'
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
    rm -f "$lock/columns" "$lock/stop.column" "$lock/stop.column.claimed" "$lock/request.tmp" "$lock/stop" "$lock/stop.claimed" "$claim_file" "$mode_file"
}
cleanup_requests
rm -f "$status_file" "$status_file.tmp" "$legacy_status" "$legacy_status.tmp"
: > "$claim_file"
if [ -n "$column" ]; then
    printf 'columns\n' > "$mode_file"
else
    printf 'whole\n' > "$mode_file"
fi
cleanup() {
    # Serialize marker removal with publication; the lifetime guard stays held.
    # Recreate the legacy parent if Caches was purged while running.
    mkdir -p "$base" 2>/dev/null || :
    if exec 8>>"$probe" 2>/dev/null && exec 6>>"$legacy_probe" 2>/dev/null &&
        /usr/bin/lockf -s -t 2 8 && /usr/bin/lockf -s -t 2 6; then
        cleanup_requests
        if [ -d "$lock" ]; then
            mv "$lock" "$stage"
            rm -f "$stage/managed"
            # Preserve unexpected files. Status names the obstruction on next probe.
            rmdir "$stage" 2>/dev/null || :
        fi
    fi
}
trap cleanup EXIT
generation=$(/usr/bin/uuidgen)
uid=$(/usr/bin/id -u)
recover=false
if [ -f "$journal" ]; then recover=true; fi
set --
if [ -n "$chrome_rows" ]; then set -- "$chrome_rows"; fi
if [ -n "$column" ]; then
    : > "$lock/columns"
    set -- "$@" "column=$column"
fi
printf 'op=start\n'
exec 8>&- 6>&-
if [ -f "$journal" ]; then
    exec 3>>"$log_file"
else
    exec 3>"$log_file"
fi
"$cli" --autostart=false do -s "$sid" "$root/accordion.lua" --fail-fast \
    "sid=$sid" "wid=$wid" discover=true "control=$lock/stop" \
    "status=$status_file" "wrapper=$$" "journal=$journal" "recover=$recover" "generation=$generation" \
    "uid=$uid" "$@" \
    >&3 2>&3 || {
        sf=$status_file
        if [ ! -f "$sf" ]; then sf=$legacy_status; fi
        if "$recover" && [ -f "$sf" ] && grep -Eq '^state=stopped category=(blocked|retryable) ' "$sf"; then
            line=$(sed -n '2p' "$sf")
            printf '%s\n' "$line" >&2
        elif "$recover" && [ -f "$sf" ] && sed -n '1p' "$sf" | grep -Eq '^Stopped: recovery (blocked|retryable):'; then
            sed -n '1p' "$sf" >&2
        else
            tail -n 6 "$log_file" >&2
        fi
        exit 1
    }
exec 3>&-
if [ ! -f "$journal" ]; then rm -f "$log_file"; fi
