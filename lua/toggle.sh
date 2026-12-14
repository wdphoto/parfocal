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
# Serialize guard probes so a status reader can never look like a running
# controller to a concurrent toggle. Only the lifetime guard survives exec.
if [ "$#" = 4 ] || [ "${5-}" = status ]; then
    exec /usr/bin/perl -MFcntl=:flock -e '
        my $base = shift;
        open my $gate, ">>", "$base.probe" or die $!;
        flock($gate, LOCK_EX) or die $!;
        $^F = 255;
        open my $guard, ">>", "$base.guard" or die $!;
        my $live = !flock($guard, LOCK_EX | LOCK_NB);
        die $! if $live && !$!{EWOULDBLOCK};
        if (@ARGV == 5) {
            # The listener can outlive its wrapper. Both inherit the guard.
            exec "/bin/sh", @ARGV, ($live ? "busy" : "guarded") or die $!;
        }
        my ($state, $meta);
        if (open my $fh, "<", "$base.status") {
            ($state, $meta) = (scalar <$fh>, scalar <$fh>);
        }
        if ($live) {
            print $state // "Starting: waiting for controller\n";
        } elsif ($state && $state =~ /^Stopped:/) {
            print $state;
        } elsif ($state || -d $base || -f "$base.log") {
            print "Stopped: unexpected exit or legacy controller; check log and layout\n";
        } else {
            print "Off: no controller\n";
        }
        print $meta if defined $meta;
    ' "$lock" "$0" "$@"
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
rm -f "$lock/stop" "$lock.status" "$lock.status.tmp"
trap 'rm -f "$lock/stop" "$lock/managed"; rmdir "$lock"' EXIT
"$cli" --autostart=false do -s "$sid" "$root/accordion.lua" --fail-fast \
    "sid=$sid" "wid=$wid" discover=true minimum_rows=6 "control=$lock/stop" \
    "status=$lock.status" "wrapper=$$" \
    >"$lock.log" 2>&1 || { tail -n 6 "$lock.log" >&2; exit 1; }
rm -f "$lock.log"
