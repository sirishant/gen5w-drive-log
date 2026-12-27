#!/system/bin/sh
# drive-log engine: records the head unit's log (logcat) on a USB drive, for a Gen5W head unit with
# HMG-API (a service of the mod). What it records is the flavour's: svc/flavour.sh beside this file
# sets FOLDER, TAGS and QUIET_OFF and may add flavour_start. This file is the plumbing every flavour
# shares; AGENTS.md at the repository root says how to make a flavour and what must not change here.
#
# Where:
# - A USB drive with a FOLDER folder (the folder is the switch: a drive without it is never
#   written to): each start, or each time such a drive comes, gets its own logN folder; nothing on
#   it is ever overwritten. No new log below 300 MB free, a running one stops below 100.
# - No such drive (or it's nearly full): the head unit's own storage, this service's folder
#   (HMGAPI_DATA, root only) under pending/bNNNN, at most DATA_CAP bytes (40 MB) in DATA_SEG_BYTES
#   (4 MB) files, the oldest file deleted first, and only while /data keeps DATA_MIN_MB (300 MB)
#   free (a new log there needs DATA_START_MB, 340).
# - A drive comes: those logs move to it, each to the next logN with a FROM-SYSTEM.txt, every file
#   checked (same size, then the same md5, or byte for byte with cmp when there's no md5) before
#   its copy on the system is deleted. A file that doesn't check out stays on the system and is
#   copied again next time. A move cut short (drive pulled) carries on into the same logN.
# - A drive pulled mid-log: the log carries on on the system, in a new pending folder.
# - A drive pulled and back within a check (on a Creta, 2.6 s): its folder is there again, but
#   logcat still writes to the file on the old, dead mount. Seen by logcat's own position in its
#   file (/proc/<pid>/fdinfo/1) being past the file's size on the drive, twice in a row; the log
#   ends (a line in its info.txt) and a new logN starts, whose logcat replays the system's buffer.
# The log goes to logcat-001.txt, -002 ... a new file every SEG_BYTES (20 MB) on a drive; nothing is
# dropped there (the unit's logcat caps its own -r/-n rotation at 1 MB x 10).
# Quiet: with the car not READY for QUIET_AFTER_S (2 min; HMG-API's hv.ready reading, asked every
# IGN_EVERY_S in the background), the QUIET_OFF tags are left out until it's READY again. On the
# system's storage (no drive) also after QUIET_AFTER_S in P (gear.park 1, asked every GEAR_EVERY_S).
# No answer from a reading counts as on and not in P (everything logged). With QUIET_OFF empty
# there's no quiet. Each new hv.ready and gear.park value is noted in the log (HMG-API tag).
# Why quiet: on a Creta, an overnight charge with the head unit on logged 179 MB, 93% of it the
# cluster's frames; a 4-hour charge with no drive filled the 40 MB cap and deleted 5 hours of logs.
# The variables below with a default can be set by the flavour or for off-car tests.
export PATH=/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin
umask 077
ENGINE_VERSION=2.1.11
ID=${HMGAPI_MOD:-drive-log}
case "$0" in */*) HERE=${0%/*} ;; *) HERE=. ;; esac
# The flavour may replace this: it runs once, in the background, when the service starts.
flavour_start() { :; }
flavour_ignition_off() { return 1; }
. "$HERE/flavour.sh"
. "$HERE/usb-idle.sh"
[ -z "$EV_STATUS_FILE" ] || USB_IDLE_PEER=${EV_STATUS_FILE%/*}
FOLDER=${FOLDER:-drive-logs}
# Prefer the public view. Some head units expose the marker only on the vold mount.
# folder returns one path, so aliases never start a second writer.
DRIVES=${DRIVES:-/storage/usb0 /storage/usb1 /storage/usb2 /mnt/media_rw/usb0 /mnt/media_rw/usb1 /mnt/media_rw/usb2}
POLL_S=${POLL_S:-5}
SEG_BYTES=${SEG_BYTES:-20971520}
W=${HMGAPI_DATA:-/data/hmgapi/run/$ID/drive-log}
PD=$W/pending
DATA_SEG_BYTES=${DATA_SEG_BYTES:-4194304}
DATA_CAP=${DATA_CAP:-41943040}
DATA_MIN_MB=${DATA_MIN_MB:-300}
DATA_START_MB=${DATA_START_MB:-340}
IGN_EVERY_S=${IGN_EVERY_S:-30}
QUIET_AFTER_S=${QUIET_AFTER_S:-120}
GEAR_EVERY_S=${GEAR_EVERY_S:-5}
BACKOFF_S=${BACKOFF_S:-60}
COPY_RETRY_S=${COPY_RETRY_S:-60}

toast() {
    am broadcast -a com.hkmc.intent.action.TOAST -e com.hkmc.intent.extra.TOAST_MESSAGE "$1" --ez com.hkmc.intent.extra.TOAST_POPUPSHOWING true >/dev/null 2>&1
}

# to the service's log and the HMG-API tag (so into the drive log as well)
note() {
    echo "$(date) $1"
    log -t HMG-API "[$ID] $1" >/dev/null 2>&1
}

# free space in MB (toolbox df: Filesystem Size Used Free Blksize, with K/M/G);
# empty when df's output isn't understood
free_mb() {
    _fm=$(df "$1" 2>/dev/null | { read -r _h; read -r _a _b _c _d _e; echo "$_d"; })
    case "$_fm" in
        *G) _fm=${_fm%G}; echo $(( ${_fm%.*} * 1024 )) ;;
        *M) _fm=${_fm%M}; echo "${_fm%.*}" ;;
        *K) echo 0 ;;
    esac
}

low() {
    _m=$(free_mb "$1")
    [ -n "$_m" ] && [ "$_m" -lt "$2" ]
}

# file size via ls -l (no stat on the unit); empty if missing or not understood
size_of() {
    _l=$(ls -l "$1" 2>/dev/null) || return 0
    set -- $_l
    case "$4" in
        ''|*[!0-9]*) ;;
        *) echo "$4" ;;
    esac
}

# md5 of a file (toolbox md5: "<hash>  <file>"); empty when there's no md5 or it failed
sum_of() {
    _o=$(md5 "$1" 2>/dev/null) || return 0
    set -- $_o
    case "$1" in
        *[!0-9a-f]*) ;;
        ????????????????????????????????) echo "$1" ;;
    esac
}

# the same bytes in both files: size, then md5, or cmp when there's no md5; SAME_HOW says how
same() {
    _a=$(size_of "$1")
    [ -n "$_a" ] || return 1
    [ "$_a" = "$(size_of "$2")" ] || return 1
    _h=$(sum_of "$1")
    if [ -n "$_h" ]; then
        [ "$_h" = "$(sum_of "$2")" ] || return 1
        SAME_HOW="$_a bytes, md5 $_h"
    else
        cmp "$1" "$2" >/dev/null 2>&1 || return 1
        SAME_HOW="$_a bytes, compared byte for byte"
    fi
}

# SEGF: segment $2 of folder $1 (logcat-001.txt ...)
segf() {
    case $2 in
        ?) SEGF=$1/logcat-00$2.txt ;;
        ??) SEGF=$1/logcat-0$2.txt ;;
        *) SEGF=$1/logcat-$2.txt ;;
    esac
}

pad4() {
    case $1 in
        ?) echo "000$1" ;;
        ??) echo "00$1" ;;
        ???) echo "0$1" ;;
        *) echo "$1" ;;
    esac
}

# a number without its leading zeros (0012 is octal to some shells)
num() {
    _k=$1
    while :; do
        case $_k in
            0?*) _k=${_k#0} ;;
            *) break ;;
        esac
    done
    echo "$_k"
}

# how far logcat ($1) has written into its file (/proc/<pid>/fdinfo/1, root only); empty when it
# can't be read
written() {
    _w=
    { while read -r _k _v; do
        case "$_k" in pos:) _w=$_v; break ;; esac
    done < "/proc/$1/fdinfo/1"; } 2>/dev/null
    case "$_w" in ''|*[!0-9]*) ;; *) echo "$_w" ;; esac
}

# true when logcat has been past the end of the file it should be writing ($1) twice in a row: the
# file it writes isn't that one (the drive went and came back). Its position is read first, then the size, so on the
# same file the size is never less. STALE counts the checks in a row.
stale() {
    _w=$(written "$L")
    _z=$(size_of "$1")
    if [ -z "$FDNOTE" ]; then
        if [ -n "$_w" ]; then FDNOTE=1; else FDNOTE=0; fi
        if [ $FDNOTE = 1 ]; then
            note "drive check: by logcat's position in its file"
        else
            note "drive check: logcat's position can't be read, so a drive pulled and back within $POLL_S s isn't noticed"
        fi
    fi
    if [ -n "$_w" ] && [ -n "$_z" ] && [ "$_w" -gt "$_z" ]; then
        STALE=$((STALE + 1))
    else
        STALE=0
    fi
    [ "$STALE" -ge 2 ]
}

has_segments() {
    for _g in "$1"/logcat-*.txt; do
        [ -f "$_g" ] && return 0
    done
    return 1
}

tick() {
    { read -r _u _r < /proc/uptime; } 2>/dev/null
    UP=${_u%%.*}
    [ -n "$UP" ] || UP=0
}

# the tags for now: all of them, or without QUIET_OFF while quiet
tags_now() {
    set -f
    if [ "$QUIET" = 1 ]; then
        _t=
        for _w in $TAGS; do
            case " $QUIET_OFF " in
                *" $_w "*) ;;
                *) _t="$_t $_w" ;;
            esac
        done
        echo "$_t"
    else
        echo "$TAGS"
    fi
    set +f
}

# logcat to standard output: the car's logcat never rotates or drops that
start_logcat() {
    _tags=$(tags_now)
    set -f
    logcat -v threadtime $_tags > "$1" 2>/dev/null &
    L=$!
    set +f
}

folder() {
    for _d in $DRIVES; do
        if [ -d "$_d/$FOLDER-idle" ]; then
            echo "$_d/$FOLDER-idle"
            return 0
        fi
        if [ -d "$_d/$FOLDER" ]; then
            echo "$_d/$FOLDER"
            return 0
        fi
    done
    return 1
}

# A short-lived request for this mount only. Never acknowledge on behalf
# of a writer that hasn't closed its files, or grant an eject to a new USB.
eject_hold() {
    local boot mount until_time extra
    [ "$DRIVE_STATUS" = 1 ] && [ -s "$W/eject-hold" ] && [ ! -L "$W/eject-hold" ] || return 1
    read -r boot mount until_time extra < "$W/eject-hold" || return 1
    [ -z "$extra" ] && [ "$boot" = "$STATUS_BOOT" ] && [ "$boot" != - ] &&
        [ -n "$mount" ] && [ "$mount" = "$USB_ID" ] || return 1
    case "$until_time" in ''|0*|*[!0-9]*) return 1 ;; esac
    [ "${#until_time}" -le 9 ] && [ "$until_time" -gt "$USB_NOW" ] &&
        [ "$until_time" -le $((USB_NOW + 120)) ] || return 1
    EJECT_LINE="$boot $mount $until_time"
}

can_pause() {
    local pending
    eject_hold || return 1
    [ ! -d "$W/cam-writing-$STATUS_BOOT" ] && ! kill -0 "$M" 2>/dev/null || return 1
    for pending in "$PD"/b*/logcat-*.txt; do [ ! -f "$pending" ] || return 1; done
    EJECT_REQUEST=$EJECT_LINE
}

# DRV: a drive folder to log on, if there is one with room (not one that refused a write)
usable_drive() {
    STATUS_KIND=INTERNAL STATUS_SLOT=- USB_WAITED=0
    DRV=$(folder)
    if [ -z "$DRV" ]; then
        usb_reset all
        BAD= FULL=
        CAUSE="no mounted drive with $FOLDER"
        return 1
    fi
    STATUS_SLOT=${DRV%/*}
    STATUS_SLOT=${STATUS_SLOT##*/}
    STATUS_KIND=BLOCKED
    if [ "$DRIVE_STATUS" = 1 ] && [ -s "$W/eject-hold" ]; then
        if ! usb_measure "$STATUS_SLOT" 2>/dev/null; then
            CAUSE="USB mount unavailable during eject" DRV=
            usb_reset "$STATUS_SLOT"
            return 1
        fi
        if eject_hold; then
            STATUS_KIND=PAUSED CAUSE="eject in progress" DRV=
            [ ! -f "$W/manual-export" ] || rm -f "$W/manual-export"
            return 1
        fi
    fi
    [ ! -e "$W/eject-paused" ] || rm -f "$W/eject-paused"
    if ! usb_idle "${DRV%/*}" "$W/manual-export"; then
        [ "$USB_WAITING" != 1 ] || STATUS_KIND=WAIT
        CAUSE=$USB_REASON DRV=
        return 1
    fi
    if low "$DRV" 300; then
        CAUSE="below 300 MB free on $DRV"
        if [ "$FULL" != "$DRV" ]; then
            toast "Drive log: the drive is nearly full, logging on the system"
            note "the drive is nearly full (below 300 MB): logging on the system"
        fi
        STATUS_KIND=FULL FULL=$DRV DRV=
        return 1
    fi
    if [ "$DRV" = "$BAD" ]; then
        CAUSE="write failed on $DRV, retrying every $BACKOFF_S s"
        tick
        if [ "$UP" -lt "$RETRY_AT" ]; then DRV=; return 1; fi
        RETRY_AT=$((UP + BACKOFF_S))
        # Keep internal capture running while the mount is read-only. Only
        # remove a directory that this probe created, never an existing one.
        _probe=$DRV/.drive-log-check-$$-$UP
        if ! mkdir "$_probe" 2>/dev/null; then DRV=; return 1; fi
        rmdir "$_probe" 2>/dev/null
        note "the drive accepts writes again"
        BAD=
    fi
    return 0
}

# the car's READY state (hv.ready: HMG-API has no ignition reading), asked in the background
# (never holds up the log): WANT 1 once it has read 0 for QUIET_AFTER_S, 0 on anything else (ready,
# another value, no answer, no vehicle service). Each new value is noted. On the Creta (260902, 4 Dec
# 2026) it reads 1 while driving and 0 about a minute after the car is parked and switched off.
ignition() {
    tick
    [ "$UP" -ge "${IGN_NEXT:-0}" ] || return 0
    IGN_NEXT=$((UP + IGN_EVERY_S))
    if [ -n "$IP" ] && kill -0 "$IP" 2>/dev/null; then
        kill "$IP" 2>/dev/null   # no answer in IGN_EVERY_S: counts as on
        IP= OFF_AT= WANT=0
        return 0
    fi
    _n= _v=
    [ -n "$IP" ] && { read -r _n _v < "$W/ignition"; } 2>/dev/null
    if [ -n "$IP" ] && [ "$_n $_v" != "$READY" ]; then
        READY="$_n $_v"
        note "hv.ready: ${_v:-no reading ($_n)}"
    fi
    case "$_n $_v" in
        "hv.ready 0") [ -n "$OFF_AT" ] || OFF_AT=$UP ;;
        *) OFF_AT= ;;
    esac
    hmgapid vehicle hv.ready > "$W/ignition" 2>/dev/null &
    IP=$!
    if [ -n "$OFF_AT" ] && [ $((UP - OFF_AT)) -ge "$QUIET_AFTER_S" ]; then WANT=1; else WANT=0; fi
}

# the gear.park reading, asked in the background like the ignition; noted when it differs from
# GEAR (the last one noted, empty at each log's start): "gear.park 1", "gear.park 0", "gear.park -"
# (the car didn't answer), "gear.park: no answer" or "gear.park: no reading (<hmgapid's answer>)"
gear() {
    tick
    [ "$UP" -ge "${GEAR_NEXT:-0}" ] || return 0
    GEAR_NEXT=$((UP + GEAR_EVERY_S))
    _g=
    if [ -n "$GP" ] && kill -0 "$GP" 2>/dev/null; then
        kill "$GP" 2>/dev/null
        _g=": no answer"
    elif [ -n "$GP" ]; then
        _l=
        { read -r _l < "$W/gear"; } 2>/dev/null
        case "$_l" in
            "gear.park "*) _g=" ${_l#gear.park }" ;;
            *) _g=": no reading (${_l:-nothing})" ;;
        esac
    fi
    case "$_g" in
        " 1") [ -n "$PARK_AT" ] || PARK_AT=$UP ;;
        "") ;;
        *) PARK_AT= ;;   # out of P, no answer or no reading: not parked
    esac
    if [ -n "$_g" ] && [ "$_g" != "$GEAR" ]; then
        GEAR=$_g
        note "gear.park$GEAR"
    fi
    hmgapid vehicle gear.park > "$W/gear" 2>/dev/null &
    GP=$!
}

# bytes in the system's logs (PB) and the oldest file there (OLDEST)
pending_scan() {
    PB=0 OLDEST=
    for _p in "$PD"/b*; do
        [ -d "$_p" ] || continue
        for _f in "$_p"/logcat-*.txt; do
            [ -f "$_f" ] || continue
            _s=$(size_of "$_f")
            PB=$((PB + ${_s:-0}))
            if [ -z "$OLDEST" ]; then   # the lowest number in the first folder (logcat-1000 sorts before -101)
                _i=1
                while [ $_i -le 9999 ]; do
                    segf "$_p" $_i
                    [ -f "$SEGF" ] && break
                    _i=$((_i + 1))
                done
                if [ -f "$SEGF" ]; then OLDEST=$SEGF; else OLDEST=$_f; fi
            fi
        done
    done
}

# room for a new file of $1 bytes under DATA_CAP: the oldest files go first, never the one being written ($2)
trim() {
    while :; do
        pending_scan
        [ $((PB + $1)) -gt "$DATA_CAP" ] || return 0
        [ -n "$OLDEST" ] && [ "$OLDEST" != "$2" ] || return 0
        _p=${OLDEST%/*}
        rm "$OLDEST" || return 0
        echo "cap: deleted ${_p##*/}/${OLDEST##*/} (the system keeps $DATA_CAP bytes) $(date)" >> "$R/info.txt"
        if [ "$_p" != "$R" ] && ! has_segments "$_p"; then
            rm -r "$_p"
        fi
    done
}

# the system's logs, each to a logN on the drive (MOVES: "<pending folder>:<N> ...")
reserve() {
    MOVES=
    { read -r BOOT < /proc/sys/kernel/random/boot_id; } 2>/dev/null || BOOT=
    [ -n "$BOOT" ] || BOOT=$(date +%s)
    for _p in "$PD"/b*; do
        [ -d "$_p" ] || continue
        if ! has_segments "$_p"; then
            rm -r "$_p"
            continue
        fi
        _id=
        { read -r _id < "$_p/id"; } 2>/dev/null
        if [ -z "$_id" ]; then
            _id=$BOOT-x${_p##*/b}
            echo "$_id" > "$_p/id" || return 0
        fi
        _n=
        { read -r _n < "$_p/dest"; } 2>/dev/null
        _same=
        if [ -n "$_n" ] && [ -f "$DRV/log$_n/FROM-SYSTEM.txt" ]; then
            { read -r _a _i < "$DRV/log$_n/FROM-SYSTEM.txt"; } 2>/dev/null
            [ "$_a $_i" = "id $_id" ] && _same=1
        fi
        if [ -z "$_same" ]; then
            _n=1
            while [ -d "$DRV/log$_n" ]; do _n=$((_n + 1)); done
            mkdir "$DRV/log$_n" || return 0
            if ! { echo "id $_id"; echo "Written on the head unit's own storage while USB logging was unavailable; moved here by $ID $VERSION, each file checked before the system's copy was deleted."; } > "$DRV/log$_n/FROM-SYSTEM.txt"; then
                return 0
            fi
            echo "$_n" > "$_p/dest" || return 0
        fi
        { echo "log $_n from the system (moved from the head unit, see FROM-SYSTEM.txt)"; cat "$_p/info.txt"; } > "$DRV/log$_n/info.txt" 2>/dev/null
        # Keep log numbers chronological but deliver the current capture before
        # older sessions. A short diagnostic shouldn't queue behind 40 MiB.
        if [ "$_p" = "$CURRENT_PENDING" ]; then
            MOVES="$_p:$_n $MOVES"
        else
            MOVES="$MOVES $_p:$_n"
        fi
    done
}

# A USB path can be reused between polls. Match the pending session to its
# original receipt before touching the destination and again before unlinking.
move_target() {
    _source_id= _header= _dest_id=
    read -r _source_id < "$_mp/id" || return 1
    read -r _header _dest_id < "$_mx" || return 1
    [ -n "$_source_id" ] && [ "$_header $_dest_id" = "id $_source_id" ]
}

# Optional peer snapshot. Never follow a link or evaluate any field as shell input.
peer_status() {
    local tag boot sampled state slot verified extra
    STATUS_EV="0 UNKNOWN - 0"
    [ -n "$EV_STATUS_FILE" ] && [ -f "$EV_STATUS_FILE" ] && [ ! -L "$EV_STATUS_FILE" ] || return
    read -r tag boot sampled state slot verified extra < "$EV_STATUS_FILE" || return
    [ "$tag" = EV1 ] && [ "$boot" != - ] && [ "$boot" = "$STATUS_BOOT" ] && [ -z "$extra" ] || return
    case $sampled in ''|*[!0-9]*) return ;; esac
    case $verified in ''|*[!0-9]*) return ;; esac
    [ "${#sampled}" -le 10 ] && [ "${#verified}" -le 10 ] || return
    case $slot in usb[012]|-) ;; *) return ;; esac
    case $state in INTERNAL|WAIT|COPYING|CURRENT|ERROR|STREAM|PAUSED) ;; *) return ;; esac
    STATUS_EV="$sampled $state $slot $verified"
}

# Service stdout only. No logcat feedback, USB reads or subprocess per poll.
# DL1 uptime state slot elapsed required pending last-verified-unix retry-in boot-id [EV uptime state slot last-verified-unix]
# A pending count includes the open internal log. LIVE still writes to the drive.
drive_status() {
    [ "$DRIVE_STATUS" = 1 ] || return 0
    local kind=$1 pending=0 last=0 retry=0 target end path waited=0
    tick
    for path in "$PD"/b*/logcat-*.txt; do
        [ ! -f "$path" ] || pending=$((pending + 1))
    done
    if [ -s "$W/last-verified" ]; then
        read -r last < "$W/last-verified" || last=0
        case $last in ''|*[!0-9]*) last=0 ;; esac
    fi
    case "$kind" in
        WAIT) waited=$USB_WAITED ;;
        drive)
            kind=LIVE waited=$USB_IDLE_S
            if [ "$pending" -gt 0 ]; then
                kind=COPYING
                if [ -s "$W/retry-at" ] && read -r target end < "$W/retry-at" &&
                        [ "$target" = "$R" ] && [ "$end" -gt "$UP" ]; then
                    retry=$((end - UP)) kind=RETRY
                elif [ -f "$W/copy-park" ] && read -r target < "$W/copy-park" &&
                        [ "$target" = "$R" ] && kill -0 "$M" 2>/dev/null; then
                    kind=PARK_WAIT
                elif ! kill -0 "$M" 2>/dev/null; then
                    kind=LIVE_BLOCKED
                fi
            fi ;;
    esac
    peer_status
    echo "DL1 $UP $kind $STATUS_SLOT $waited $USB_IDLE_S $pending $last $retry $STATUS_BOOT $STATUS_EV"
}

# Run on the transfer worker only. A busy vehicle service must never
# stall live capture. Recheck the mount and receipt after waiting.
copy_ready() {
    [ "$COPY_IN_PARK" = 1 ] || return 0
    local answer paused= reason
    while :; do
        reason=
        if answer=$(hmgapid vehicle gear.park 2>/dev/null) && [ "$answer" = "gear.park 1" ]; then
            reason=Park
        elif flavour_ignition_off; then
            reason="ignition off"
        fi
        if [ -n "$reason" ]; then
            if [ -n "$paused" ]; then
                rm -f "$W/copy-park"
                note "backlog: $reason confirmed, resuming"
            fi
            return 0
        fi
        if [ -z "$paused" ]; then
            paused=1
            echo "$R" > "$W/copy-park"
            note "backlog: waiting for Park or ignition off, live capture continues"
        fi
        sleep "$POLL_S" || return 1
        [ -d "$R" ] && usb_idle "${DRV%/*}" || return 1
    done
}

# Use uptime to correlate slow flushes with the kernel's camera timestamps.
drive_sync() {
    [ "$COPY_IN_PARK" = 1 ] || { sync; return $?; }
    local start end unused result
    read -r start unused < /proc/uptime
    sync
    result=$?
    read -r end unused < /proc/uptime
    if [ "${end%%.*}" != "${start%%.*}" ] || [ "$1" = backlog ] || [ "$result" != 0 ]; then
        note "sync $1 uptime $start to $end result $result"
    fi
    return "$result"
}

# runs in the background while the drive log runs; the system's copy is deleted only after a check
move_all() {
    _mok=0 _mbad=0 _mlogs=0
    for _mv in $MOVES; do
        _mp=${_mv%:*} _mr=$DRV/log${_mv##*:}
        [ -d "$_mp" ] || continue   # already completed on an earlier pass
        _mx=$_mr/FROM-SYSTEM.txt
        for _mf in "$_mp"/logcat-*.txt; do
            [ -f "$_mf" ] || continue
            copy_ready || return 1
            [ -d "$_mr" ] || return 1
            if low "$DRV" 300; then
                return 2   # retry the space check without writing to a full drive
            fi
            if ! move_target; then
                note "USB receipt missing or changed: stopped copying, remaining logs stay on the system"
                return 1
            fi
            _mt=$_mr/${_mf##*/}
            if ! same "$_mf" "$_mt"; then
                move_target || return 1
                rm "$_mt" 2>/dev/null
                cp "$_mf" "$_mt" 2>/dev/null
                _copy_rc=$?
            else
                _copy_rc=0
            fi
            # Even a byte-identical destination can be cached after a failed flush.
            # Require a successful sync and comparison on this pass before unlinking.
            if ! drive_sync backlog; then
                note "USB sync failed: stopped copying, remaining logs stay on the system"
                return 2
            fi
            if [ "$_copy_rc" != 0 ] || ! same "$_mf" "$_mt"; then
                move_target || return 1
                echo "NOT moved ${_mf##*/}: verification failed, keeping original for retry ($(date))" >> "$_mx"
                _mbad=$((_mbad + 1))
                continue
            fi
            if ! move_target || [ ! -f "$_mt" ]; then
                note "USB changed during verification: remaining logs stay on the system"
                return 1
            fi
            if rm "$_mf"; then
                echo "moved ${_mf##*/}: $SAME_HOW, $(date)" >> "$_mx"
                if [ "$DRIVE_STATUS" = 1 ]; then
                    date +%s > "$W/last-verified.new" && mv "$W/last-verified.new" "$W/last-verified"
                fi
                _mok=$((_mok + 1))
            else
                _mbad=$((_mbad + 1))
            fi
        done
        if ! has_segments "$_mp"; then
            rm -r "$_mp"
            echo "complete $(date)" >> "$_mx" && _mlogs=$((_mlogs + 1))
        fi
    done
    sync
    if [ $_mlogs -gt 0 ]; then
        note "moved $_mlogs log(s) from the system to the drive ($_mok files checked, $_mbad kept)"
        toast "Drive log: $_mlogs log(s) moved from the system to the drive"
    fi
    return 0
}

# One background worker per drive session. Reuse reservations, never reopen the
# initial idle gate or queue concurrent retries behind a slow transfer.
move_pending() {
    _announced= _attempt=0
    while :; do
        _rc=0 _mbad=0
        if [ -n "$MOVES" ]; then move_all || _rc=$?; fi
        case $_rc in
            0)
                if [ -z "$_announced" ] && [ -n "$USB_ID" ] && read -r _boot < /proc/sys/kernel/random/boot_id; then
                    usb_publish "${DRV%/*}"
                    # Marker for the eject handshake. Legacy readers must not treat
                    # this as permission to start copying on a manual request.
                    echo "$USB_ID $_boot $$ local" > "$W/usb-ready"
                    _announced=1
                fi
                [ "$_mbad" -gt 0 ] || return 0 ;;
            2) ;;   # transient sync failure or low space
            *) return 1 ;;   # receipt mismatch or missing destination
        esac
        _attempt=$((_attempt + 1))
        if [ "$_attempt" = 1 ]; then
            note "pending log copies retained; retrying every $COPY_RETRY_S s after each pass"
        fi
        if [ "$DRIVE_STATUS" = 1 ]; then
            tick
            echo "$R $((UP + COPY_RETRY_S))" > "$W/retry-at"
        fi
        sleep "$COPY_RETRY_S" || return 1
        [ -d "$R" ] && usb_idle "${DRV%/*}" || return 1
    done
}

next_segment() {
    O=$L
    segf "$R" $S
    _cur=$SEGF
    S=$((S + 1))
    [ "$MODE" = data ] && trim "$DATA_SEG_BYTES" "$_cur"
    segf "$R" $S   # (trim's scan sets SEGF too)
    start_logcat "$SEGF"
    kill "$O" 2>/dev/null
    if [ "$DRIVE_STATUS" = 1 ] && [ "$MODE" = drive ]; then wait "$O" 2>/dev/null || :; fi
}

# one log: $1 drive (on DRV) or data (on the system), until the place goes or something better comes
session() {
    MODE=$1 M= WHY=
    rm -f "$W/usb-ready"
    if [ $MODE = drive ]; then
        reserve
        N=1
        while [ -d "$DRV/log$N" ]; do N=$((N + 1)); done
        R=$DRV/log$N MAX=$SEG_BYTES
        if ! mkdir -p "$R" || ! { echo "log $N date $(date) uptime $(cat /proc/uptime)"; getprop ro.build.product; echo "$ID $VERSION (drive-log engine $ENGINE_VERSION)"; } > "$R/info.txt"; then
            note "the drive refused a write: logging on the system and retrying in $BACKOFF_S s"
            tick
            RETRY_AT=$((UP + BACKOFF_S))
            BAD=$DRV
            return
        fi
    else
        mkdir -p "$PD"
        K=0
        for _p in "$PD"/b*; do
            [ -d "$_p" ] || continue
            _k=$(num "${_p##*/b}")
            case $_k in ''|*[!0-9]*) continue ;; esac
            [ "$_k" -gt $K ] && K=$_k
        done
        K=$((K + 1))
        R=$PD/b$(pad4 $K) MAX=$DATA_SEG_BYTES
        CURRENT_PENDING=$R
        if ! mkdir -p "$R" || ! { echo "date $(date) uptime $(cat /proc/uptime)"; getprop ro.build.product; echo "$ID $VERSION (drive-log engine $ENGINE_VERSION), on the system: $CAUSE"; } > "$R/info.txt"; then
            note "can't write to $R: not logging"
            drive_status STOPPED
            sleep "$BACKOFF_S"
            return
        fi
        { read -r _b < /proc/sys/kernel/random/boot_id; } 2>/dev/null || _b=
        [ -n "$_b" ] || _b=$(date +%s)
        echo "$_b-$K" > "$R/id"
        note "logging on the system ($R, at most $DATA_CAP bytes there)"
    fi
    [ "$QUIET" = 1 ] && echo "quiet (without $QUIET_OFF): ${QWHY:-the ignition is off}" >> "$R/info.txt"
    tick
    T0=$UP S=1
    [ $MODE = data ] && trim "$MAX" -
    segf "$R" 1
    start_logcat "$SEGF"
    [ "$BUFFER_LIVE" = 1 ] || sync
    if [ $MODE = drive ]; then
        echo "$R" > "$W/log-folder"   # for the flavour: the drive log being written
        toast "Drive log running"
        [ "$DRIVE_STATUS" != 1 ] || rm -f "$W/retry-at"
        rm -f "$W/copy-park"
        move_pending &
        M=$!
    fi
    DATA_FLUSH_AT=$((T0 + 15))
    GEAR= GEAR_NEXT=0 PARK_AT= STALE=0
    while :; do
        if [ "$MODE" = drive ]; then drive_status drive; else drive_status "$STATUS_KIND"; fi
        sleep "$POLL_S"
        # Global sync also stalls camera teardown. Creta streams use kernel writeback.
        # Keep sync for verified transfers, explicit eject and closing the session.
        if [ "$BUFFER_LIVE" != 1 ]; then
            if [ "$MODE" = drive ]; then
                drive_sync live
            else
                tick
                if [ "$UP" -ge "$DATA_FLUSH_AT" ]; then
                    sync
                    DATA_FLUSH_AT=$((UP + 15))
                fi
            fi
        fi
        if [ ! -d "$R" ]; then WHY=gone; break; fi
        if ! kill -0 "$L" 2>/dev/null; then WHY=died; break; fi
        if [ $MODE = drive ]; then
            if ! usb_idle "${DRV%/*}"; then WHY=gone; break; fi
            if can_pause; then WHY=eject; break; fi
            if low "$DRV" 100; then
                toast "Drive log: the drive is nearly full, logging on the system"
                note "the drive is nearly full (below 100 MB): logging on the system"
                FULL=$DRV WHY=full
                break
            fi
            segf "$R" $S
            if stale "$SEGF"; then WHY=swapped; break; fi
        else
            if usable_drive; then WHY=drive; break; fi
            if low "$W" "$DATA_MIN_MB"; then
                note "the system has less than $DATA_MIN_MB MB free: logging stopped"
                WHY=low
                break
            fi
        fi
        ignition
        gear
        QWHY="the ignition is off"
        if [ "$WANT" = 0 ] && [ $MODE = data ] && [ -n "$PARK_AT" ] && [ $((UP - PARK_AT)) -ge "$QUIET_AFTER_S" ]; then
            WANT=1 QWHY="in P, logging on the system"
        fi
        [ -n "$QUIET_OFF" ] || WANT=0
        if [ "$WANT" != "${QUIET:-0}" ]; then
            QUIET=$WANT
            if [ "$QUIET" = 1 ]; then
                note "quiet: $QWHY, without $QUIET_OFF until it's on"
                echo "quiet from file $((S + 1)) $(date): $QWHY" >> "$R/info.txt"
            else
                note "everything logged again (ignition on, or out of P)"
                echo "everything again from file $((S + 1)) $(date)" >> "$R/info.txt"
            fi
            next_segment
            continue
        fi
        segf "$R" $S
        _s=$(size_of "$SEGF")
        if [ -n "$_s" ] && [ "$_s" -gt "$MAX" ]; then
            next_segment
        fi
    done
    rm -f "$W/log-folder"
    kill "$L" 2>/dev/null
    if [ "$WHY" = eject ]; then
        wait "$L" 2>/dev/null || :
        rm -f "$W/usb-ready" "$W/manual-export"
        if [ ! -e "$W/log-folder" ] && [ ! -e "$W/usb-ready" ] &&
           [ ! -d "$W/cam-writing-$STATUS_BOOT" ] && ! kill -0 "$L" 2>/dev/null &&
           sync && usb_measure "$STATUS_SLOT" 2>/dev/null && eject_hold &&
           [ "$EJECT_LINE" = "$EJECT_REQUEST" ]; then
            echo "$EJECT_REQUEST" > "$W/eject-paused.new" &&
                mv "$W/eject-paused.new" "$W/eject-paused"
        fi
        # Keep the gate open for this mount if the system refuses to unmount.
        return
    fi
    [ -n "$M" ] && kill "$M" 2>/dev/null
    rm -f "$W/usb-ready"
    [ "$MODE" != drive ] || usb_reset all
    sync
    case $WHY in
        gone) [ $MODE = drive ] && note "the drive went away: logging on the system" ;;
        swapped)
            echo "ended $(date): the drive went away and came back, logcat was still writing to the old one (${SEGF##*/} stops early), the log carries on in the next logN" >> "$R/info.txt" 2>/dev/null
            note "the drive went away and came back: a new log"
            ;;
        died)
            tick
            if [ $((UP - T0)) -lt "$BACKOFF_S" ]; then   # ended soon after it started: not again at once
                note "logcat ended: again in $BACKOFF_S s"
                drive_status STOPPED
                sleep "$BACKOFF_S"
            else
                note "logcat ended: starting it again"
            fi
            ;;
    esac
}

mkdir -p "$PD"
rm -f "$W/log-folder" "$W/usb-ready" "$W/eject-paused"
# TAGS end with the default for every other tag: *:S (silent) normally, *:I or *:W for a short
# capture to find which tags a problem shows up under (far more lines: AGENTS.md)
case "$TAGS" in
    *"*:"[VDIWEFS]) ;;
    *) note "flavour.sh: TAGS must end with a *:LEVEL default, normally *:S: not logging"
       while :; do sleep "$BACKOFF_S"; done ;;
esac
STATUS_BOOT=-
if [ "$DRIVE_STATUS" = 1 ]; then
    { read -r STATUS_BOOT < /proc/sys/kernel/random/boot_id; } 2>/dev/null || STATUS_BOOT=-
fi
flavour_start &
QUIET=0 WANT=0
while :; do
    if usable_drive; then
        session drive
    elif ! low "$W" "$DATA_START_MB"; then
        session data
    else
        if [ -z "$LOWNOTE" ]; then
            note "the system has less than $DATA_START_MB MB free and there's no drive: not logging"
            LOWNOTE=1
        fi
        drive_status STOPPED
        sleep "$POLL_S"
        continue
    fi
    LOWNOTE=
    # Revalidate the mount immediately after closing the internal segment.
    if [ "$WHY" = drive ] || [ "$WHY" = eject ]; then continue; fi
    sleep "$POLL_S"
done
