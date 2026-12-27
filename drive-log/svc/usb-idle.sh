# Initial USB transfer gate. Sourced by the service, not a background poller.
# Use the underlying vold partition even when /storage is a FUSE mount.
# Keep the opened gate until detach: our own log writes must not restart it.
USB_IDLE_S=${USB_IDLE_S:-180}
USB_PROC=${USB_PROC:-/proc}
USB_SYS=${USB_SYS:-/sys}
usb_reset() {
    case "$1" in
        usb0) USB0= ;; usb1) USB1= ;; usb2) USB2= ;;
        *) USB0= USB1= USB2= ;;
    esac
}

usb_measure() {
    local slot=$1 mid parent dev root path options rest token= block= t
    local reads rmrg sectors rt writes wmrg written wt busy major minor name found=
    read -r t rest < "$USB_PROC/uptime" || return 1
    USB_NOW=${t%%.*}
    case "$USB_NOW" in ''|*[!0-9]*) return 1 ;; esac
    while read -r mid parent dev root path options rest; do
        case "$path" in "/storage/$slot"|"/mnt/media_rw/$slot") ;; *) continue ;; esac
        case ",$options," in *,ro,*) return 1 ;; esac
        token=$token.$mid-$dev
        case "$dev" in 0:*|*[!0-9:]*) continue ;; esac
        block=$dev
        if [ "$path" = "/mnt/media_rw/$slot" ]; then break; fi
    done < "$USB_PROC/self/mountinfo" || return 1
    [ -n "$block" ] || return 1
    if ! read -r reads rmrg sectors rt writes wmrg written wt busy rest < "$USB_SYS/dev/block/$block/stat"; then
        while read -r major minor name reads rmrg sectors rt writes wmrg written wt busy rest; do
            if [ "$major:$minor" = "$block" ]; then found=1; break; fi
        done < "$USB_PROC/diskstats"
        [ -n "$found" ] || return 1
    fi
    for t in "$reads" "$sectors" "$writes" "$written" "$busy"; do
        case "$t" in ''|*[!0-9]*) return 1 ;; esac
    done
    USB_ID=$slot$token
    USB_IO=$reads:$sectors:$writes:$written:$busy
    USB_BUSY=$busy
}

# Publish only a measured idle session, after initial copying. A fresh
# service may join a live peer on the same mount, never a manual override.
# Keep these records in root-only run storage, off the USB.
usb_birth() {
    local line
    read -r line < "$USB_PROC/$1/stat" || return 1
    # Strip through the final ')' of comm. Start time is field 22.
    set -- ${line##*) }
    case "$1" in Z|X|'') return 1 ;; esac
    shift 19 || return 1
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    USB_BIRTH=$1
}

usb_publish() {
    local slot=${1##*/} state boot file entry old
    [ -n "$HMGAPI_DATA" ] && [ "$USB_IDLE_S" != 0 ] || return 0
    case "$slot" in usb0) state=$USB0 ;; usb1) state=$USB1 ;; usb2) state=$USB2 ;; *) return 0 ;; esac
    case "$state" in "$USB_ID "*' open') ;; *) return 0 ;; esac
    read -r boot < "$USB_PROC/sys/kernel/random/boot_id" && [ -n "$boot" ] || return 0
    usb_birth $$ || return 0
    file=$HMGAPI_DATA/idle-$slot
    entry="$USB_ID $boot $$ $USB_BIRTH $USB_IDLE_S"
    if [ -r "$file" ] && read -r old < "$file" && [ "$old" = "$entry" ]; then return 0; fi
    (umask 077; echo "$entry" > "$file.new") && mv "$file.new" "$file" || return 0
}

usb_peer() {
    local file=$USB_IDLE_PEER/idle-$1 id boot pid born duration extra here
    [ -n "$USB_IDLE_PEER" ] && [ -r "$file" ] && [ "$USB_BUSY" = 0 ] || return 1
    read -r id boot pid born duration extra < "$file" && [ -z "$extra" ] &&
        [ "$id" = "$USB_ID" ] && [ "$duration" = "$USB_IDLE_S" ] &&
        read -r here < "$USB_PROC/sys/kernel/random/boot_id" &&
        [ -n "$here" ] && [ "$boot" = "$here" ] || return 1
    case "$pid" in ''|0*|*[!0-9]*) return 1 ;; esac
    usb_birth "$pid" 2>/dev/null && [ "$USB_BIRTH" = "$born" ]
}

usb_idle() {
    local slot=${1##*/} state prev io start last gate
    USB_WAITED=0 USB_WAITING=
    [ "$USB_IDLE_S" = 0 ] && return 0
    case "$slot" in
        usb0) state=$USB0 ;; usb1) state=$USB1 ;; usb2) state=$USB2 ;; *) return 1 ;;
    esac
    if ! usb_measure "$slot" 2>/dev/null; then
        usb_reset "$slot"
        USB_REASON="USB activity counters unavailable or mount read-only"
        return 1
    fi
    IFS=' ' read -r prev io start last gate <<END_STATE
$state
END_STATE
    if [ "$prev" != "$USB_ID" ] || [ "$USB_NOW" -lt "$last" ]; then
        start=$USB_NOW gate=wait
    elif [ "$gate" = open ] || [ "$gate" = manual ]; then
        return 0
    elif [ "$io" != "$USB_IO" ] || [ "$USB_BUSY" != 0 ] || [ $((USB_NOW - last)) -gt 45 ]; then
        start=$USB_NOW
    fi
    if [ "$USB_BUSY" = 0 ] && [ $((USB_NOW - start)) -ge "$USB_IDLE_S" ]; then gate=open; fi
    # The optional manual service grants one short-lived request for this mount.
    # Still require a writable measured drive and no I/O in flight.
    if [ "$gate" != open ] && [ "$USB_BUSY" = 0 ] && [ -n "${2:-}" ] && [ -f "$2" ]; then
        local wanted until_time boot_id this_boot
        if read -r wanted until_time boot_id < "$2" &&
           read -r this_boot < "$USB_PROC/sys/kernel/random/boot_id" &&
           [ "$boot_id" = "$this_boot" ] && [ "$wanted" = "$USB_ID" ] &&
           [ "$USB_NOW" -le "$until_time" ] && [ "$until_time" -le $((USB_NOW + 20)) ]; then
            gate=manual
            rm -f "$2"
        fi
    fi
    if [ "$gate" = wait ] && usb_peer "$slot"; then gate=open; fi
    state="$USB_ID $USB_IO $start $USB_NOW $gate"
    case "$slot" in usb0) USB0=$state ;; usb1) USB1=$state ;; usb2) USB2=$state ;; esac
    USB_WAITED=$((USB_NOW - start)) USB_WAITING=1
    USB_REASON="waiting for $USB_IDLE_S s of USB inactivity"
    [ "$gate" = open ] || [ "$gate" = manual ]
}
