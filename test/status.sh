#!/bin/sh
cd "$(dirname "$0")"
ROOT=$(cd .. && pwd)
ENGINE=$ROOT/drive-log/svc/drive-log.sh FLAV=$ROOT/test/flavour-fixture.sh MODJSON=$ROOT/drive-log/mod.json
. "$ROOT/test/lib.sh"
setup status
wait_line() {
    i=0
    while [ "$i" -lt 60 ]; do
        grep -Eq "$1" "$T/svc.log" && return 0
        sleep .1
        i=$((i + 1))
    done
    tail -8 "$T/svc.log"
    return 1
}
mkdir -p "$T/proc/self" "$T/sys/dev/block/8:1"
echo '100.4 345' > "$T/proc/uptime"
echo '11 1 8:1 / /mnt/media_rw/usb0 rw - vfat /dev/block/vold/8:1 rw' > "$T/proc/self/mountinfo"
echo '1 0 10 0 2 0 20 0 0 0 0' > "$T/sys/dev/block/8:1/stat"
export USB_PROC="$T/proc" USB_SYS="$T/sys" DRIVE_STATUS=1 EV_STATUS_FILE="$T/peer"
boot=$(cat /proc/sys/kernel/random/boot_id)
seed b0001
echo "EV1 wrongboot 22 CURRENT usb0 1234" > "$T/peer"
run USB_IDLE_S=180 COPY_RETRY_S=3 DATA_SEG_BYTES=100000 DATA_CAP=200000
check 'counts open internal segment and rejects stale EV data' 'wait_line "^DL1 [0-9]+ INTERNAL - 0 180 4 0 0 $boot 0 UNKNOWN - 0$"'
mkdir "$T/usb0/$F-idle"
check 'initial waiting period' 'wait_line " WAIT usb0 0 180 "'
echo "EV1 $boot 55 CURRENT usb0 9999" > "$T/peer"
echo '195.1 345' > "$T/proc/uptime"
sleep .4
echo '210.1 345' > "$T/proc/uptime"
check 'elapsed since last activity and matching peer snapshot' 'wait_line " WAIT usb0 15 180 .* $boot 55 CURRENT usb0 9999$"'
: > "$T/svc.log"
echo '2 0 11 0 2 0 20 0 0 0 0' > "$T/sys/dev/block/8:1/stat"
echo "EV1 $boot 55 CURRENT usb8 9999" > "$T/peer"
echo '220.1 345' > "$T/proc/uptime"
check 'invalid peer rejected' 'wait_line " WAIT usb0 0 180 .* $boot 0 UNKNOWN - 0$"'
stop
echo corrupt > "$T/cpmode"
run COPY_RETRY_S=3
check 'failed file stays pending until retry' 'wait_line " RETRY usb0 0 0 [1-9]+ [0-9]+ [1-3] " && no_loss'
echo ok > "$T/cpmode"
check 'verified and live' 'wait_line " LIVE usb0 0 0 0 [1-9][0-9]{9} 0 " && no_loss'
stop
last=$(cat "$T/data/last-verified")
mv "$T/usb0" "$T/pulled"
run
check 'last verified persists after restart' 'wait_line " INTERNAL - 0 0 [0-9]+ $last 0 "'
stop
run DRIVE_STATUS=0
sleep .6
check 'base flavour silent' 'alive && ! grep -q "^DL1 " "$T/svc.log"'
stop
# A valid hold covers only the current mount and a bounded future interval.
mv "$T/pulled" "$T/usb0"
echo '300.1 345' > "$T/proc/uptime"
echo slow > "$T/cpmode"
run USB_IDLE_S=1 SEG_BYTES=100000 DATA_SEG_BYTES=100000 DATA_CAP=200000
check 'returning drive starts unarmed' 'wait_line " WAIT usb0 0 1 "'
echo '302.1 345' > "$T/proc/uptime"
check 'copy started' 'wait_line " COPYING usb0 "'
hold="$T/data/eject-hold"
ack="$T/data/eject-paused"
mount=usb0.11-8:1
echo "$boot $mount 362" > "$hold"
sleep .3
check 'no acknowledgement during copy' '[ ! -e "$ack" ] && [ -s "$T/data/log-folder" ]'
rm "$hold"
echo ok > "$T/cpmode"
check 'worker finished' 'wait_line " LIVE usb0 1 1 0 " && no_loss'
for bad in "other $mount 362" "$boot usb0.12-8:1 362" "$boot $mount 302" "$boot $mount 423" "$boot $mount wrong"; do
    echo "$bad" > "$hold"
    sleep .4
    check 'invalid hold ignored' '[ ! -e "$ack" ] && [ -s "$T/data/log-folder" ] && alive'
done
mkdir "$T/data/cam-writing-$boot"
echo "$boot $mount 362" > "$hold"
sleep .45
check 'active camera writer blocks pause' '[ ! -e "$ack" ] && [ -s "$T/data/log-folder" ]'
rmdir "$T/data/cam-writing-$boot"
check 'paused after writers closed, buffering on internal storage' 'wait_line " PAUSED usb0 " && cmp "$hold" "$ack" && [ ! -e "$T/data/log-folder" ] && [ ! -e "$T/data/usb-ready" ] && [ "$(logcats)" = 1 ]'
echo "$mount 321 $boot" > "$T/data/manual-export"
sleep .5
check 'manual export rejected during pause' '[ ! -e "$T/data/manual-export" ] && [ ! -e "$T/data/log-folder" ] && alive'
: > "$T/svc.log"
rm "$hold"
check 'cancelled hold resumes without another idle wait' 'wait_line " LIVE usb0 1 1 0 " && [ ! -e "$ack" ] && no_loss'
echo "$boot $mount 362" > "$hold"
check 'second hold acknowledged' 'wait_line " PAUSED usb0 " && cmp "$hold" "$ack"'
echo '362.4 345' > "$T/proc/uptime"
: > "$T/svc.log"
check 'expired hold resumes' 'wait_line " LIVE usb0 1 1 0 " && [ ! -e "$ack" ] && no_loss'
stop
finish
