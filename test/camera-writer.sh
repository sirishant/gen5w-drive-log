#!/bin/mksh
set -e
. "$1"
W=$2/data
D=$2/usb1
STATUS_BOOT=test
lock=$W/cam-writing-test
same() { cmp "$1" "$2"; }
note() { echo "$1" >> "$W/notes"; }
sleep() {
    ticks=$((ticks + 1))
    [ "$ticks" -le 12 ] || exit 1
    case "$mode:$ticks" in
        delayed:7) rmdir "$lock" ;;
        eject:1) rm "$W/log-folder" ;;
        switch:1) echo "$W" > "$W/log-folder"; rmdir "$lock" ;;
    esac
}
echo "$D" > "$W/log-folder"
echo sample > "$W/hold"
mkdir "$lock"
mode=delayed ticks=0
cam_save_hold 2 "$D" "$W/hold"
[ "$ticks" = 7 ] && [ ! -d "$lock" ] || exit 1
cmp "$W/hold" "$D/camera-hold-2.txt"
echo changed > "$W/hold"
cam_save_hold 2 "$D" "$W/hold"
grep -qx sample "$D/camera-hold-2.txt"
grep -q "keeping existing" "$W/notes"
mkdir "$lock"
mode=busy ticks=0
cam_save_hold 3 "$D" "$W/hold"
[ "$ticks" = 12 ] && [ -d "$lock" ] && [ ! -e "$D/camera-hold-3.txt" ] || exit 1
grep -q "writer busy" "$W/notes"
mode=eject ticks=0
cam_save_hold 4 "$D" "$W/hold"
[ "$ticks" = 1 ] && [ -d "$lock" ] && [ ! -e "$D/camera-hold-4.txt" ] || exit 1
echo "$D" > "$W/log-folder"
mode=switch ticks=0
cam_save_hold 5 "$D" "$W/hold"
[ ! -e "$D/camera-hold-5.txt" ] && [ ! -e "$W/camera-hold-5.txt" ] && [ ! -d "$lock" ] || exit 1
