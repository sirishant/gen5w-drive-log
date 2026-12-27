#!/bin/sh
# Run under mksh with a second logger's actual helper as the first argument.
set -e
drive=$(dirname "$0")/../drive-log/svc/usb-idle.sh
ev=${1:-$drive}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
USB_PROC=$tmp/proc
mkdir -p "$USB_PROC/sys/kernel/random" "$USB_PROC/$$" "$tmp/dr" "$tmp/ev"
echo boot1 > "$USB_PROC/sys/kernel/random/boot_id"
cp "/proc/$$/stat" "$USB_PROC/$$/stat"
start_logger() {
    . "$1"
    HMGAPI_DATA=$tmp/$2 USB_IDLE_PEER=$tmp/$3
    usb_measure() { USB_ID=usb0.15-8:1 USB_BUSY=$busy USB_IO=$writes USB_NOW=$now; }
    usb_reset all
}
expect_wait() { if usb_idle /storage/usb0; then echo "Expected wait at $now"; exit 1; fi; }
for first in dr ev; do
    rm -f "$tmp/dr/idle-usb0" "$tmp/ev/idle-usb0"
    if [ "$first" = dr ]; then a=$drive b=$ev second=ev; else a=$ev b=$drive second=dr; fi
    start_logger "$a" "$first" "$second"
    busy=0 writes=0
    for now in 0 30 60 90 120 150 179; do expect_wait; done
    now=180
    usb_idle /mnt/media_rw/usb0
    usb_publish /mnt/media_rw/usb0
    marker=$tmp/$first/idle-usb0
    test -s "$marker"
    start_logger "$b" "$second" "$first"
    writes=100 now=181 busy=1
    expect_wait
    busy=0
    cp "$marker" "$tmp/good"
    for field in 1 2 3 4 5; do
        awk -v i=$field '{$i=0;print}' "$tmp/good" > "$marker"
        expect_wait
    done
    cp "$tmp/good" "$marker"
    usb_idle /storage/usb0
    usb_publish /storage/usb0
    # Even if the first service restarts it can rejoin the same session.
    rm "$marker"
    start_logger "$a" "$first" "$second"
    now=201 writes=200
    usb_idle /storage/usb0
    echo "PASS $first started first, busy gating, invalid tokens and service restart"
done
rm -f "$tmp/dr/idle-usb0" "$tmp/ev/idle-usb0"
start_logger "$drive" dr ev
echo 'usb0.15-8:1 211 boot1' > "$tmp/manual"
usb_idle /storage/usb0 "$tmp/manual"
usb_idle /storage/usb0
usb_publish /storage/usb0
test ! -e "$tmp/dr/idle-usb0"
start_logger "$ev" ev dr
expect_wait
echo "PASS Drive manual export remains local"
