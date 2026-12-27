#!/system/bin/sh
# Two manual services. Only the second can create folders, using a one-shot
# preview kept off USB. Never take a path from the app or the preview.
umask 077
. "${0%/*}/usb-idle.sh"
slot=-
finish() { echo "SETUP $$ $slot $1"; exit 0; }
[ -n "$HMGAPI_DATA" ] || finish ERROR
run=${HMGAPI_DATA%/*}
offer=$run/check-usb/offer
read -r boot < "$USB_PROC/sys/kernel/random/boot_id" && [ -n "$boot" ] || finish ERROR

scan() {
    local mid parent dev root path options rest raw= public= block=
    slot=-
    while read -r mid parent dev root path options rest; do
        case "$path" in
            /storage/usb[012]|/mnt/media_rw/usb[012]) ;;
            /storage/usb[0-9]*|/mnt/media_rw/usb[0-9]*) finish MULTIPLE ;;
            *) continue ;;
        esac
        [ "$slot" = - ] || [ "$slot" = "${path##*/}" ] || finish MULTIPLE
        slot=${path##*/}
        [ "$root" = / ] || finish MOUNT
        case ",$options," in *,rw,*) ;; *) finish MOUNT ;; esac
        case "$path" in
            /storage/*) [ -z "$public" ] || finish MULTIPLE; public=$path ;;
            *) [ -z "$raw" ] || finish MULTIPLE; raw=$path ;;
        esac
        case "$dev" in 0:*) [ "$path" = "$public" ] && continue; finish MOUNT ;; esac
        case " $rest " in *" - vfat /dev/block/"*" rw"*) ;; *) finish MOUNT ;; esac
        [ -z "$block" ] || [ "$block" = "$dev" ] || finish MULTIPLE
        block=$dev
    done < "$USB_PROC/self/mountinfo" || finish MOUNT
    [ -n "$block" ] && usb_measure "$slot" || finish MOUNT
    folder=${raw:-$public}
    [ -w "$folder" ] && [ -d "$folder" ] && [ ! -L "$folder" ] || finish MOUNT
    [ ! -e /dev/.hmgapi-install ] && [ ! -s "$run/drive-log/eject-hold" ] || finish BUSY
    [ "$(hmgapid vehicle gear.park 2>/dev/null)" = "gear.park 1" ] || finish PARK
}

# Conflicting live-copy markers must never silently change logging modes.
markers() {
    missing=
    for base in creta-drive-logs egmp-aa-ev-logs; do
        [ ! -e "$base" ] && [ ! -L "$base" ] && [ ! -L "$base-idle" ] || finish CONFLICT
        if [ -e "$base-idle" ]; then
            [ -d "$base-idle" ] && [ -w "$base-idle" ] || finish CONFLICT
        else
            missing=1
        fi
    done
}
same() {
    scan
    [ "$boot" = "$oldboot" ] && [ "$USB_ID" = "$id" ] && [ "$folder" = "$(pwd -P)" ] &&
        [ "$USB_NOW" -ge "$start" ] && [ "$USB_NOW" -lt $((start+30)) ] || finish CHANGED
    markers
}

case "${HMGAPI_DATA##*/}" in
    check-usb)
        scan
        cd -P "$folder" && [ "$(pwd -P)" = "$folder" ] || finish MOUNT
        markers
        [ -n "$missing" ] || finish EXISTS
        # Do not retarget a still-open confirmation on another drive.
        if [ -f "$offer" ] && read -r oldboot id start < "$offer" &&
           [ "$oldboot" = "$boot" ] && [ "$id" != "$USB_ID" ] &&
           [ "$USB_NOW" -lt $((start+30)) ]; then finish CHANGED; fi
        echo "$boot $USB_ID $USB_NOW" > "$offer.new" && mv "$offer.new" "$offer" || finish ERROR
        finish READY ;;
    setup-usb)
        request=$HMGAPI_DATA/request.$$
        mv "$offer" "$request" 2>/dev/null || finish CHANGED
        read -r oldboot id start < "$request" || finish ERROR
        rm -f "$request"
        scan
        # Pin the working directory. A detach cannot redirect a relative mkdir
        # onto a new stick or onto the head unit's empty mount point.
        cd -P "$folder" || finish MOUNT
        for name in creta-drive-logs-idle egmp-aa-ev-logs-idle; do
            same
            if [ ! -d "$name" ]; then mkdir "$name" || finish ERROR; fi
        done
        sync || finish ERROR
        same
        [ -z "$missing" ] || finish ERROR
        finish DONE ;;
    *) finish ERROR ;;
esac
