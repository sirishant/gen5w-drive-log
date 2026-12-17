#!/system/bin/sh
# This service only signals the existing logger and watches its verified backlog.
umask 077
HERE=${0%/*}
. "$HERE/usb-idle.sh"
. "$HERE/flavour.sh"
W=${HMGAPI_DATA%/*}/drive-log
status() { echo "EXPORT $$ $1"; }
finish() { status "$1"; exit 0; }
status CHECKING
[ -n "$HMGAPI_DATA" ] || finish LOGGER
[ "$(hmgapid vehicle gear.park 2>/dev/null)" = "gear.park 1" ] || finish PARK
[ -d "$W" ] || finish LOGGER
for d in ${DRIVES:-/storage/usb0 /storage/usb1 /storage/usb2 /mnt/media_rw/usb0 /mnt/media_rw/usb1 /mnt/media_rw/usb2}; do
    if [ -d "$d/$FOLDER-idle" ]; then dest=$d/$FOLDER-idle; break; fi
    if [ -d "$d/$FOLDER" ]; then dest=$d/$FOLDER; break; fi
done
[ -n "$dest" ] || finish NO_USB
slot=${d##*/}
usb_measure "$slot" || finish MOUNT
mount_id=$USB_ID
if [ -s "$W/eject-hold" ] && read -r prev_boot prev_id until_time < "$W/eject-hold" &&
   [ "$prev_id" = "$USB_ID" ] && [ "$prev_boot" = "$(cat "$USB_PROC/sys/kernel/random/boot_id")" ] &&
   [ "$until_time" -gt "$USB_NOW" ]; then finish LOGGER; fi
read -r boot < "$USB_PROC/sys/kernel/random/boot_id" || finish LOGGER
deadline=$((USB_NOW + 20))
if [ ! -s "$W/log-folder" ]; then
    echo "$USB_ID $deadline $boot" > "$W/manual-export.new" &&
        mv "$W/manual-export.new" "$W/manual-export" || finish LOGGER
fi
status WAITING
# Never grant the next drive a request, even when the path is reused.
trap 'rm -f "$W/manual-export"' EXIT
n=0
while [ "$n" -lt 90 ]; do
    sleep 1
    n=$((n+1))
    usb_measure "$slot" && [ "$mount_id" = "$USB_ID" ] && [ -d "$dest" ] || finish MOUNT
    if [ ! -s "$W/log-folder" ]; then
        [ "$n" -lt 22 ] || finish LOGGER
        continue
    fi
    read -r active < "$W/log-folder" || continue
    [ "${active%/*}" = "$dest" ] && [ -d "$active" ] || finish MOUNT
    if [ -z "$watching" ]; then status COPYING; watching=1; fi
    set -- "$W"/pending/b*/logcat-*.txt
    [ ! -f "$1" ] || continue
    sync || finish PENDING
    usb_measure "$slot" && [ "$mount_id" = "$USB_ID" ] && [ -d "$active" ] &&
        [ "$(cat "$W/log-folder")" = "$active" ] || finish MOUNT
    finish DONE
done
finish PENDING
