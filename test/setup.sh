#!/bin/sh
cd "$(dirname "$0")"
ROOT=$(cd .. && pwd)
ENGINE=$ROOT/drive-log/svc/drive-log.sh FLAV=$ROOT/examples/creta-electric/flavour.sh MODJSON=$ROOT/examples/creta-electric/mod.json
. "$ROOT/test/lib.sh"
setup setup
mkdir -p "$T/run/check-usb" "$T/run/setup-usb" "$T/proc/self" "$T/proc/sys/kernel/random" "$T/sys/dev/block/8:1"
export USB_PROC="$T/proc" USB_SYS="$T/sys" T
sed 's|^    folder=|    folder=$T|' "$ROOT/examples/creta-electric/setup.sh" > "$T/svc/setup.sh"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/sync"
u=$T/mnt/media_rw/usb0
mkdir -p "$u"
d=$u/creta-drive-logs-idle
e=$u/egmp-aa-ev-logs-idle
m=$USB_PROC/self/mountinfo
echo boot > "$USB_PROC/sys/kernel/random/boot_id"
echo '123.4 345' > "$USB_PROC/uptime"
echo '1 0 10 0 2 0 20 0 0 0 0' > "$USB_SYS/dev/block/8:1/stat"
echo '11 1 8:1 / /mnt/media_rw/usb0 rw - vfat /dev/block/vold/8:1 rw' > "$T/raw"
echo '12 1 0:1 / /storage/usb0 rw - fuse /dev/fuse rw' >> "$T/raw"
request() {
    env HMGAPI_DATA="$T/run/$1-usb" PATH="$T/bin" "$MKSH" "$T/svc/setup.sh" > "$T/result" 2>&1
    expected=$2
    check "$1 $2" 'grep -q " $expected$" "$T/result" || { cat "$T/result"; false; }'
}
: > "$m"
request check MOUNT
sed 's/rw/ro/g;s/media_ro/media_rw/' "$T/raw" > "$m"
request check MOUNT
sed 's/vfat/tmpfs/' "$T/raw" > "$m"
request check MOUNT
sed 's/usb0/usb1/g' "$T/raw" > "$m"
cat "$T/raw" >> "$m"
request check MULTIPLE
cp "$T/raw" "$m"
echo 0 > "$T/gear"
request check PARK
echo 1 > "$T/gear"
request setup CHANGED
request check READY
echo 0 > "$T/gear"
request setup PARK
echo 1 > "$T/gear"
request check READY
sed -i 's/^11 /13 /' "$m"
request setup CHANGED
request check READY
echo '155.5 348' > "$USB_PROC/uptime"
request setup CHANGED
echo block > "$e"
request check CONFLICT
rm "$e"
ln -s "$T/data" "$e"
request check CONFLICT
rm "$e"
mkdir "$u/creta-drive-logs"
request check CONFLICT
rmdir "$u/creta-drive-logs"
request check READY
check 'no premature writes' '[ -z "$(ls -A "$u")" ]'
request setup DONE
check 'only both idle folders created' '[ -d "$d" ] && [ -d "$e" ] && [ "$(ls -A "$u" | wc -l)" = 2 ]'
request setup CHANGED
request check EXISTS
echo test > "$d/existing"
rmdir "$e"
request check READY
request setup DONE
check 'existing data intact' '[ "$(cat "$d/existing")" = test ] && [ -d "$e" ]'
finish
