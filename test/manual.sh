#!/bin/sh
cd "$(dirname "$0")"
ROOT=$(cd .. && pwd)
ENGINE=$ROOT/drive-log/svc/drive-log.sh FLAV=$ROOT/examples/creta-electric/flavour.sh MODJSON=$ROOT/examples/creta-electric/mod.json
. "$ROOT/test/lib.sh"
setup manual
cp "$ROOT/examples/creta-electric/export.sh" "$T/svc/"
mkdir -p "$T/run/export" "$T/proc/self" "$T/proc/sys/kernel/random" "$T/sys/dev/block/8:1"
ln -s "$T/data" "$T/run/drive-log"
echo "boot1" > "$T/proc/sys/kernel/random/boot_id"
echo '123.4 345' > "$T/proc/uptime"
echo '11 1 8:1 / /mnt/media_rw/usb0 rw - vfat /dev/block/vold/8:1 rw' > "$T/proc/self/mountinfo"
echo '1 0 10 0 2 0 20 0 0 0 0' > "$T/sys/dev/block/8:1/stat"
export USB_PROC="$T/proc" USB_SYS="$T/sys"
manual() { env HMGAPI_DATA="$T/run/export" DRIVES="$T/usb0 $T/usb1" PATH="$T/bin" "$MKSH" "$T/svc/export.sh" > "$T/result" 2>&1; }
echo 0 > "$T/gear"
manual
check 'not parked' 'grep -q " PARK$" "$T/result"'
echo 1 > "$T/gear"
manual
check 'no drive, no queued request' 'grep -q " NO_USB$" "$T/result" && [ ! -f "$T/data/manual-export" ]'
mkdir "$T/usb0/$F-idle"
seed b0001
run USB_IDLE_S=180 DATA_SEG_BYTES=16000 DATA_CAP=1000000
sleep 1
check 'automatic transfer still waiting' '[ ! -f "$T/data/log-folder" ] && alive'
manual
check 'manual export completed without 180s' 'grep -q " DONE$" "$T/result" && [ -f "$T/data/log-folder" ] && [ ! -d "$T/data/pending/b0001" ] && no_loss'
manual
check 'repeated tap keeps one logger' 'grep -q " DONE$" "$T/result" && [ "$(logcats)" = 1 ] && no_loss'
stop
finish
