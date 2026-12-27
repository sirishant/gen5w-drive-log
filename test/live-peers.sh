#!/bin/sh
# Use the real EV script and both helpers, stub the vehicle and mount counters.
EV=$(cd "${1:?path to EV scripts}" && pwd)
ROOT=$(cd "$(dirname "$0")/.." && pwd)
ENGINE=$ROOT/drive-log/svc/drive-log.sh FLAV=$ROOT/examples/creta-electric/flavour.sh MODJSON=$ROOT/examples/creta-electric/mod.json
. "$ROOT/test/lib.sh"
for first in ev dr; do
    setup "$first"
    # Drive Log publishes its receipt only after parked backlog transfer.
    echo 1 > "$T/gear"
    export USB_PROC="$T/proc" USB_SYS="$T/sys"
    mkdir -p "$T/usb0/$F-idle" "$T/usb0/egmp-aa-ev-logs-idle" "$T/ev" "$T/src" "$USB_PROC/self" "$USB_PROC/sys/kernel/random" "$USB_SYS/dev/block/8:1"
    cp /proc/sys/kernel/random/boot_id "$USB_PROC/sys/kernel/random/"
    echo '11 1 8:1 / /mnt/media_rw/usb0 rw - vfat /dev/block/vold/8:1 rw' > "$USB_PROC/self/mountinfo"
    echo "1 0 10 0 2 0 20 0 0 0 0" > "$USB_SYS/dev/block/8:1/stat"
    echo "100.0 0" > "$USB_PROC/uptime"
    echo "EV_STATUS_FILE=$T/ev/ev-status" >> "$T/svc/flavour.sh"
    echo test > "$T/src/test.csv"
    sed "s|^DRIVES=.*|DRIVES=$T/usb0|" "$EV/offload.sh" > "$T/ev/offload.sh"
    cp "$EV/usb-idle.sh" "$T/ev/"
    dr() {
        run USB_IDLE_S=2 SEG_BYTES=1000000
        ln -s "/proc/$P" "$USB_PROC/$P"
    }
    ev() {
        env EVLOG_SRC="$T/src" USB_IDLE_S=2 HMGAPI_DATA="$T/ev" USB_DRIVE_PEER="$T/data" PATH="$T/bin" EVLOG_POLL_S=.15 "$MKSH" "$T/ev/offload.sh" >"$T/ev.log" 2>&1 &
        evpid=$!
        ln -s "/proc/$evpid" "$USB_PROC/$evpid"
    }
    "$first"
    sleep 1
    echo "103.0 0" > "$USB_PROC/uptime"
    if [ "$first" = ev ]; then
        wait_for 6 'test -s "$T/ev/idle-usb0"'
        dr
    else
        wait_for 6 'test -s "$T/data/idle-usb0"'
        ev
    fi
    # The clock stays frozen. Only a valid peer can open the second gate.
    check "$first first, both services join, logs exported" 'wait_for 8 "test -s $T/ev/idle-usb0 && test -s $T/data/idle-usb0" && cmp "$T/src/test.csv" "$T/usb0/egmp-aa-ev-logs-idle/test.csv" && test -s "$T/data/log-folder"'
    kill "$evpid" 2>/dev/null || :
    stop
done
finish
