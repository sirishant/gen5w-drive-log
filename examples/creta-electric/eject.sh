#!/system/bin/sh
# Manual only. The stock MountService callback always passes force=true.
# Use vold's normal volume command with NO force flag. Unknowns fail closed.
umask 077
HERE=${0%/*}
. "$HERE/usb-idle.sh"
. "$HERE/flavour.sh"
W=${HMGAPI_DATA%/*}/drive-log
E=${EV_STATUS_FILE%/*}
slot=-
status() { echo "EJECT $$ $slot $1"; }
finish() { status "$1"; exit 0; }
parked() { [ "$(hmgapid vehicle gear.park 2>/dev/null)" = "gear.park 1" ]; }
same_drive() {
    usb_measure "$slot" && [ "$USB_ID" = "$mount" ] &&
        [ "$USB_NOW" -lt "$limit" ] && [ -d "$folder" ]
}
ack() {
    local row
    [ -s "$1" ] && read -r row < "$1" && [ "$row" = "$request" ]
}
# Confirm the same named port in vold's list, not a guessed disk device.
listed() {
    local result line
    result=$(vdc volume list 2>/dev/null)
    while read -r line; do
        case "$line " in
            "110 "*" $slot /storage/$slot $1 "*) return 0 ;;
        esac
    done <<END_LIST
$result
END_LIST
    return 1
}
absent() {
    local a b c d path rest seen=
    [ -r "$USB_PROC/self/mountinfo" ] || return 1
    while read -r a b c d path rest; do
        case "$path" in
            /storage/"$slot"|/mnt/media_rw/"$slot") return 1 ;;
            /) seen=1 ;;
        esac
    done < "$USB_PROC/self/mountinfo"
    [ "$seen" = 1 ]
}
status CHECKING
[ -n "$HMGAPI_DATA" ] && [ -s "$W/log-folder" ] && [ -s "$W/usb-ready" ] || finish BUSY
parked || finish PARK
[ ! -e /dev/.hmgapi-install ] || finish BUSY
read -r logdir < "$W/log-folder" || finish BUSY
folder=${logdir%/*}
port=${folder%/*}
slot=${port##*/}
case "$slot" in usb0|usb1|usb2) ;; *) finish MOUNT ;; esac
[ "${HMGAPI_DATA##*/}" = "eject-$slot" ] || finish MOUNT
case "${folder##*/}" in "$FOLDER"|"$FOLDER-idle") ;; *) finish MOUNT ;; esac
set -- "$W"/pending/b*/logcat-*.txt
[ ! -f "$1" ] && [ -d "$logdir" ] && [ ! -f "$W/manual-export" ] || finish BUSY
read -r boot < "$USB_PROC/sys/kernel/random/boot_id" || finish MOUNT
read -r mount id pid < "$W/usb-ready" || finish MOUNT
[ "$boot" = "$id" ] && usb_measure "$slot" && [ "$USB_ID" = "$mount" ] || finish MOUNT
listed 4 || finish UNSUPPORTED
limit=$((USB_NOW + 90))
request="$boot $mount $limit"
# The EV writer is independent. Both must acknowledge this mount and deadline.
if [ -s "$W/eject-hold" ] && read -r prev_boot prev_id prev_until < "$W/eject-hold"; then
    case "$prev_until" in *[!0-9]*|"") finish BUSY ;; esac
    if [ "$prev_boot" = "$boot" ] && [ "$prev_id" = "$mount" ] && [ "$prev_until" -gt "$USB_NOW" ]; then finish BUSY; fi
fi
rm -f "$W/eject-paused" || finish BUSY
echo "$request" > "$W/eject-hold.new" && mv "$W/eject-hold.new" "$W/eject-hold" || finish BUSY
trap 'rm -f "$W/eject-hold"' EXIT
status PAUSING
n=0
while ! ack "$W/eject-paused" || ! ack "$E/eject-paused"; do
    [ "$n" -lt 40 ] || finish TIMEOUT
    sleep 1
    n=$((n+1))
    same_drive || finish MOUNT
done
status FLUSHING
sync || finish BUSY
same_drive || finish MOUNT
before=$USB_IO
sleep 3
parked || finish PARK
[ ! -e /dev/.hmgapi-install ] && [ ! -s "$W/log-folder" ] &&
    ack "$W/eject-hold" && ack "$W/eject-paused" && ack "$E/eject-paused" || finish BUSY
same_drive && [ "$USB_BUSY" = 0 ] && [ "$before" = "$USB_IO" ] &&
    [ $((limit - USB_NOW)) -gt 20 ] || finish BUSY
status EJECTING
reply=$(vdc volume unmount "/storage/$slot" 2>/dev/null)
case "$reply" in "200 "*"volume operation succeeded"*) ;; *) finish BUSY ;; esac
n=0
while [ "$n" -lt 6 ]; do
    sleep 1
    if absent && listed 1 && absent; then
        read -r stamp rest < "$USB_PROC/uptime" || finish UNCONFIRMED
        status "SAFE ${stamp%%.*}"
        exit 0
    fi
    n=$((n+1))
done
finish UNCONFIRMED
