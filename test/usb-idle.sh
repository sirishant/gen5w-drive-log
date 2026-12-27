#!/bin/sh
set -e
cd "$(dirname "$0")"
. "${1:-../drive-log/svc/usb-idle.sh}"
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
USB_PROC=$D/proc USB_SYS=$D/sys USB_IDLE_PEER=$D/peer
mkdir -p "$USB_PROC/self" "$USB_SYS/dev/block/8:1" "$USB_IDLE_PEER" "$USB_PROC/sys/kernel/random"
echo boot1 > "$USB_PROC/sys/kernel/random/boot_id"
mountusb() {
  echo "$1 1 8:1 / /mnt/media_rw/usb0 $2 - vfat /dev/block/vold/8:1 rw" > "$USB_PROC/self/mountinfo"
  echo "14 1 0:5 / /storage/usb0 rw - fuse fuse rw" >> "$USB_PROC/self/mountinfo"
}
sample() {
  echo "$1.5 55" > "$USB_PROC/uptime"
  echo "$2 0 10 0 $3 0 20 0 $4 0 0" > "$USB_SYS/dev/block/8:1/stat"
  if usb_idle /storage/usb0; then result=open; else result=wait; fi
  [ "$result" = "$5" ] || { echo "FAIL at $1, got $result, wanted $5"; exit 1; }
}
mountusb 11 rw
sample 0 10 0 0 wait
sample 40 10 0 0 wait
sample 80 11 0 0 wait
sample 120 11 1 0 wait
sample 160 11 1 1 wait
sample 200 11 1 0 wait
sample 240 11 1 0 wait
sample 280 11 1 0 wait
sample 320 11 1 0 wait
sample 339 11 1 0 wait
sample 340 11 1 0 wait
sample 380 11 1 0 open
sample 381 12 3 0 open
mountusb 12 rw
sample 382 12 3 0 wait
mountusb 12 ro
sample 383 12 3 0 wait
mountusb 13 rw
sample 384 12 3 0 wait
mkdir -p "$USB_PROC/$$"
cp "/proc/$$/stat" "$USB_PROC/$$/stat"
usb_birth $$
echo "$USB_ID wrong $$ $USB_BIRTH 180" > "$USB_IDLE_PEER/idle-usb0"
sample 385 12 3 0 wait
echo "$USB_ID boot1 $$ $USB_BIRTH 180" > "$USB_IDLE_PEER/idle-usb0"
sample 386 12 4 0 open
mountusb 14 rw
sample 390 12 4 0 wait
sample 590 12 4 0 wait
rm "$USB_SYS/dev/block/8:1/stat"
echo "8 1 sda1 12 0 10 0 4 0 20 0 0 0 0" > "$USB_PROC/diskstats"
usb_measure usb0 2>/dev/null
[ "$USB_IO" = 12:10:4:20:0 ]
echo "PASS attach, reads, writes, in-flight, 180s, own writes, remount, RO, peer, boot ID and poll gap"
req=$D/export
grant() { echo "$1 $2 $3" > "$req"; }
blocked() { if usb_idle /storage/usb0 "$req"; then echo "FAIL unexpected export"; exit 1; fi; }
grant "$USB_ID" 589 boot1
blocked
grant "$USB_ID" 600 wrong
blocked
grant wrong 600 boot1
blocked
grant "$USB_ID" 600 boot1
echo "8 1 sda1 12 0 10 0 4 0 20 0 1 0 0" > "$USB_PROC/diskstats"
blocked
echo "8 1 sda1 12 0 10 0 4 0 20 0 0 0 0" > "$USB_PROC/diskstats"
usb_idle /storage/usb0 "$req"
[ ! -e "$req" ]
mountusb 22 rw
blocked
echo "PASS one-use export, expiry, boot, busy, mount identity and reconnect"
