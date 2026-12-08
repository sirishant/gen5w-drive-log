#!/system/bin/sh
# Records the cluster frames, navigation, projection, Wi-Fi, Bluetooth, climate and EV log lines.
#
# Your own flavour: this logger is made for one car (Creta Electric India) and for what we were
# looking into, so it is published as source to copy, not as a package for every car. What is meant
# to carry over is the plumbing: the drive folder as the switch, the capped fallback on the system,
# the checked move to a drive, quiet while the car is off. To debug something else, copy the mod
# under a new id and change:
# - TAGS: the logcat tags and levels you want (logcat's TAG:LEVEL, *:S last). Debug or verbose on a
#   busy tag is tens of thousands of lines an hour; QUIET_OFF lists the tags dropped while quiet.
# - FOLDER: the folder name on the drive that turns logging on (and "usb" in mod.json to match).
# - DATA_CAP and the other sizes below, if the system's 40 MB is too little or too much.
# - mod.json: the id, the name, and "system", which holds it to the SU2IEV, IND unit; remove that
#   to install on any unit HMG-API maps.
# - cam_watch/cam_snap: a one-off for the Creta's rear camera (its package and a DATCService line);
#   remove them if you don't need them.
# - Quiet needs HMG-API's hv.ready reading (and gear.park on the system); a car that doesn't answer
#   them is never quiet, so the system's cap fills sooner and its oldest logs go first.
# Then package and sign it with your own author key (tools/mkmodpkg.sh). Logcat can hold Bluetooth
# addresses, phone names and places from navigation: look before you share a log.
#
# Where (1.1.0: the drive when there is one, the system only otherwise, and the system cleans up):
# - A USB drive with a creta-drive-logs folder (the folder is the switch: a drive without it is
#   never written to): each start, or each time such a drive comes, gets its own logN folder;
#   nothing on it is ever overwritten. No new log below 300 MB free, a running one stops below 100.
# - No such drive (or it's nearly full): the head unit's own storage, this service's folder
#   (HMGAPI_DATA, root only) under pending/bNNNN, at most DATA_CAP bytes (40 MB) in DATA_SEG_BYTES
#   (4 MB) files, the oldest file deleted first, and only while /data keeps DATA_MIN_MB (300 MB)
#   free (a new log there needs DATA_START_MB, 340).
# - A drive comes: those logs move to it, each to the next logN with a FROM-SYSTEM.txt, every file
#   checked (same size, then the same md5, or byte for byte with cmp when there's no md5) before
#   its copy on the system is deleted. A file that doesn't check out stays on the system and is
#   copied again next time. A move cut short (drive pulled) carries on into the same logN.
# - A drive pulled mid-log: the log carries on on the system, in a new pending folder.
# The log goes to logcat-001.txt, -002 ... a new file every SEG_BYTES (20 MB) on a drive; nothing is
# dropped there (the car's logcat caps its own -r/-n rotation at 1 MB x 10).
# Quiet: with the car not READY for QUIET_AFTER_S (2 min; HMG-API's hv.ready reading, asked every
# IGN_EVERY_S in the background), the cluster tags (QUIET_OFF) are left out until the ignition is
# on again: an overnight charge with the head unit on made 179 MB, 93% of it cluster frames.
# No answer from the reading counts as on (everything logged).
# 1.1.1 tags: BTCMService:I back (the car's Bluetooth manager paging absent phones, which held up
# Android Auto's pairing answer on 26 Nov), dalvikvm:D (GC pauses), Choreographer:I (skipped frames),
# ActivityManager:I (process starts and deaths), USMService:V (the [SND] FUNC lines) and ccNC's tags.
# 1.1.4: HMG-API's gear.park reading, asked every GEAR_EVERY_S in the background and noted (HMG-API tag)
# at each log's start and whenever it changes. HMG-API 2.0 only installs, updates and restarts when it
# reads 1 (in P), with no override: these notes show whether it reads right on this car.
# 1.1.7: on the system's storage (no drive, DATA_CAP 40 MB), quiet also after QUIET_AFTER_S in P
# (gear.park 1), even with the car READY: on 6 Dec 2026 a 4-hour charge with the head unit on and no
# drive filled the cap with cluster frames and deleted about 5 hours of logs. With a drive in,
# everything is still logged while parked (a route start in P is worth having).
# The variables below with a default can be set for off-car tests.
export PATH=/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin
umask 077
FOLDER=creta-drive-logs
DRIVES=${DRIVES:-/storage/usb0 /storage/usb1 /storage/usb2}
POLL_S=${POLL_S:-5}
SEG_BYTES=${SEG_BYTES:-20971520}
W=${HMGAPI_DATA:-/data/hmgapi/run/drive-log-creta/drive-log}
PD=$W/pending
DATA_SEG_BYTES=${DATA_SEG_BYTES:-4194304}
DATA_CAP=${DATA_CAP:-41943040}
DATA_MIN_MB=${DATA_MIN_MB:-300}
DATA_START_MB=${DATA_START_MB:-340}
IGN_EVERY_S=${IGN_EVERY_S:-30}
QUIET_AFTER_S=${QUIET_AFTER_S:-120}
GEAR_EVERY_S=${GEAR_EVERY_S:-5}
BACKOFF_S=${BACKOFF_S:-60}
TAGS="HMG-API:V DiPO:D iAP2:D Iap2:D IAP2:D hostapd:I dnsmasq:I SoftapController:V Tethering:D WifiStateMachine:D wpa_supplicant:I MicomD:D NAVDUMP:D ClusterService:D NavigationCluster:V GalReceiver:V AAProjection:D CarPlay_:D DipoServiceHandler:D BTCMManager:D BluetoothHfDevice:D MobisExternalCommunicator:I DATCService:D SystemService:D ModeKeyDispatcher:V AndroidRuntime:E ActivityManager:I EvCar:V EvModelSender:V EvLiveData:V EvDriveLog:V ChargeLearn:V RoadLearn:V EvLogUsb:I EvPrecond:V BatteryWatchdog:V ButtonMapper:V CarPlayEV:V BTCMService:I dalvikvm:D Choreographer:I USMService:V ccncClimate:V ccncCal:V ccncBcm:V ccncUsm:V ccNCHome:V ccncSetup:V ccncVeh:V ccncEv:V ccncSplit:V ccncVol:V ccncSctl:V ccncSeats:V ccncKeys:V ccncStartup:V ccncProfile:V ccncProfiles:V ccncCleanup:V ccncDev:I ccncCarMedia:I ConsentScreen:V EQEngineApp:I EQEngine:I EQECPW:I EQEDrv:I EngineSound.audio:I EngineSound.veh:I ASD_CRETA:I ASD_RUNTIME:I ASD_WAKE:I ASD_PACK_VERIFY:I AvmMode:D RearCamera-JNI:D TCC_RearCamera_HAL:D TCC_OMX_DEC:D SplitScreen:I ModeManagerService:I MicomAudioService:I *:S"
# 1.1.2 tags: ccNC 2.0.3 (smart control, seats, keys, start-up profile screen, uninstall cleanup), the start-up
# screen itself (ConsentScreen), EQ Engine (is EQ on CarPlay active?) and Engine Sound underruns (EngineSound.audio).
# 1.1.3 tags: the rear camera's own lines (AvmMode: "CameraClosing Time", "load releaseDisplay in N ms"; its JNI, HAL and
# the video decoder), SplitScreen and ModeManagerService at info and up (debug is ~55,000 lines an hour), MicomAudioService
# at info: the camera app's main thread stalls 1 to 11 s after the camera goes off with Android Auto on screen (29 Nov).
# 1.1.5 tags: upstream EV routing's learning and USB log (ChargeLearn, RoadLearn, EvLogUsb, EvPrecond), Battery
# Watchdog and Button Mapper. Upstream Wireless logs as HMG-API.
# 1.1.6 tags: N ASS (Creta port): its modeled engine once a second (ASD_CRETA: speed, pedal, motor kW, load, regen,
# revs, gear), runtime, wake and sound pack lines, and the car readings it shares with Engine Sound (EngineSound.veh).
DL_VERSION=1.1.7
QUIET_OFF="MicomD:D NAVDUMP:D ClusterService:D NavigationCluster:V"
# 1.1.3, the rear camera's stacks: see cam_watch
CAM_PKG=com.hkmc.system.app.rearcamera
CAM_DELAY_S=${CAM_DELAY_S:-1}
CAM_WAIT_S=${CAM_WAIT_S:-3}
CAM_GAP_S=${CAM_GAP_S:-20}
CAM_MAX=${CAM_MAX:-12}
CAM_BYTES_MAX=${CAM_BYTES_MAX:-2097152}
TRACES=${TRACES:-/data/anr/traces.txt}

toast() {
    am broadcast -a com.hkmc.intent.action.TOAST -e com.hkmc.intent.extra.TOAST_MESSAGE "$1" --ez com.hkmc.intent.extra.TOAST_POPUPSHOWING true >/dev/null 2>&1
}

# to the service's log and the HMG-API tag (so into the drive log as well)
note() {
    echo "$(date) $1"
    log -t HMG-API "[drive-log-creta] $1" >/dev/null 2>&1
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
        if [ -d "$_d/$FOLDER" ]; then
            echo "$_d/$FOLDER"
            return 0
        fi
    done
    return 1
}

# DRV: a drive folder to log on, if there is one with room (not one that refused a write)
usable_drive() {
    DRV=$(folder)
    if [ -z "$DRV" ]; then
        BAD= FULL=
        return 1
    fi
    if [ "$DRV" = "$BAD" ]; then
        DRV=
        return 1
    fi
    if low "$DRV" 300; then
        if [ "$FULL" != "$DRV" ]; then
            toast "Drive log: the drive is nearly full, logging on the system"
            note "the drive is nearly full (below 300 MB): logging on the system"
        fi
        FULL=$DRV DRV=
        return 1
    fi
    return 0
}

# the car's READY state (hv.ready: upstream HMG-API has no ignition reading), asked in the background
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

# 1.1.4: the gear.park reading, asked in the background like the ignition; noted when it differs from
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
            if ! { echo "id $_id"; echo "Written on the head unit's own storage while no drive was in; moved here by drive-log-creta $DL_VERSION, each file checked before the system's copy was deleted."; } > "$DRV/log$_n/FROM-SYSTEM.txt"; then
                return 0
            fi
            echo "$_n" > "$_p/dest" || return 0
        fi
        { echo "log $_n from the system (moved from the head unit, see FROM-SYSTEM.txt)"; cat "$_p/info.txt"; } > "$DRV/log$_n/info.txt" 2>/dev/null
        MOVES="$MOVES $_p:$_n"
    done
}

# runs in the background while the drive log runs; the system's copy is deleted only after a check
move_all() {
    _mok=0 _mbad=0 _mlogs=0
    for _mv in $MOVES; do
        _mp=${_mv%:*} _mr=$DRV/log${_mv##*:}
        _mx=$_mr/FROM-SYSTEM.txt
        for _mf in "$_mp"/logcat-*.txt; do
            [ -f "$_mf" ] || continue
            [ -d "$_mr" ] || return 1
            if low "$DRV" 300; then
                echo "stopped $(date): the drive is nearly full, the rest stays on the system" >> "$_mx"
                return 1
            fi
            _mt=$_mr/${_mf##*/}
            if ! same "$_mf" "$_mt"; then
                rm "$_mt" 2>/dev/null
                cp "$_mf" "$_mt" 2>/dev/null
                sync
                if ! same "$_mf" "$_mt"; then
                    echo "NOT moved ${_mf##*/}: the copy didn't check out, kept on the system for next time ($(date))" >> "$_mx"
                    _mbad=$((_mbad + 1))
                    continue
                fi
            fi
            if rm "$_mf"; then
                echo "moved ${_mf##*/}: $SAME_HOW, $(date)" >> "$_mx"
                _mok=$((_mok + 1))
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
    elif [ $_mbad -gt 0 ]; then
        note "$_mbad file(s) didn't check out on the drive: kept on the system"
    fi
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
}

# 1.1.3, the rear camera: after the camera goes off with Android Auto on screen, the camera app's main thread
# stalls 1 to 11 s and its window stays on top (Creta logs 26-29 Nov). While logging to a drive, CAM_DELAY_S
# after each camera-off (DATCService "onRearViewStatusChanged : false") the camera app is asked for its threads'
# stacks with SIGQUIT, as Android itself does for every ANR: Dalvik appends them to $TRACES and the app carries on.
# What it added is copied into the log folder as camera-stack-NN.txt: the main thread's stack names the call it
# waits in. Never while the camera is on again (checked just before the signal), at most CAM_MAX a start and
# CAM_GAP_S apart. Older buffered lines are skipped: the watch logs a marker first and acts only on lines after it.
cam_snap() {   # $1: the camera-off line's date and time, $2: its number
    sleep "$CAM_DELAY_S"
    [ -f "$W/cam-off" ] || { note "camera stack $2: the camera is on again, not asked"; return 0; }
    _cf=
    read -r _cf < "$W/cam-folder" 2>/dev/null
    [ -n "$_cf" ] && [ -d "$_cf" ] || return 0
    _cp=
    ps > "$W/ps.txt" 2>/dev/null
    while read -r _a _b _c; do
        case "$_c" in *" $CAM_PKG") _cp=$_b ;; esac
    done < "$W/ps.txt"
    case "$_cp" in ''|*[!0-9]*) note "camera stack $2: $CAM_PKG isn't running"; return 0 ;; esac
    _s0=$(size_of "$TRACES"); [ -n "$_s0" ] || _s0=0
    [ -f "$W/cam-off" ] || { note "camera stack $2: the camera is on again, not asked"; return 0; }
    kill -3 "$_cp" 2>/dev/null || { note "camera stack $2: the signal was refused"; return 0; }
    sleep "$CAM_WAIT_S"
    _s1=$(size_of "$TRACES"); [ -n "$_s1" ] || _s1=0
    _o=$_cf/camera-stack-$2.txt
    echo "rear camera off at $1 (log time); stacks asked $CAM_DELAY_S s later, pid $_cp; $TRACES grew from $_s0 to $_s1 bytes" > "$_o" || return 0
    _g=$((_s1 - _s0))
    if [ "$_g" -gt 0 ]; then
        [ "$_g" -gt "$CAM_BYTES_MAX" ] && _g=$CAM_BYTES_MAX
        dd if="$TRACES" bs=1 skip="$_s0" count="$_g" >> "$_o" 2>/dev/null
    else
        echo "(nothing added to $TRACES: the stacks may be in the log, tag dalvikvm)" >> "$_o"
    fi
    sync
    note "camera stack $2: $_g bytes (rear camera off at $1)"
}

cam_watch() {
    while :; do
        read -r _u0 _x < /proc/uptime
        _tok="camera watch $$ $_u0"
        log -t HMG-API "[drive-log-creta] $_tok" >/dev/null 2>&1
        logcat -v threadtime -s HMG-API:I DATCService:D 2>/dev/null | {
            _seen= _k=0 _last=-100000
            while read -r _d _t _p _i _v _g _r; do
                if [ -z "$_seen" ]; then
                    case "$_r" in *"$_tok"*) _seen=1 ;; esac
                    continue
                fi
                case "$_r" in
                    *"onRearViewStatusChanged : true"*) rm -f "$W/cam-off" ;;
                    *"onRearViewStatusChanged : false"*)
                        : > "$W/cam-off"
                        [ "$_k" -lt "$CAM_MAX" ] || continue
                        [ -s "$W/cam-folder" ] || continue
                        read -r _u _x < /proc/uptime
                        _u=${_u%.*}
                        [ $((_u - _last)) -ge "$CAM_GAP_S" ] || continue
                        _k=$((_k + 1)) _last=$_u
                        case $_k in ?) _kk=0$_k ;; *) _kk=$_k ;; esac
                        cam_snap "$_d $_t" "$_kk" &
                        ;;
                esac
            done
        }
        sleep "$BACKOFF_S"
    done
}

# one log: $1 drive (on DRV) or data (on the system), until the place goes or something better comes
session() {
    MODE=$1 M= WHY=
    if [ $MODE = drive ]; then
        reserve
        N=1
        while [ -d "$DRV/log$N" ]; do N=$((N + 1)); done
        R=$DRV/log$N MAX=$SEG_BYTES
        if ! mkdir -p "$R" || ! { echo "log $N date $(date) uptime $(cat /proc/uptime)"; getprop ro.build.product; echo "drive-log-creta $DL_VERSION"; } > "$R/info.txt"; then
            note "the drive refused a write: logging on the system until it's plugged in again"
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
        if ! mkdir -p "$R" || ! { echo "date $(date) uptime $(cat /proc/uptime)"; getprop ro.build.product; echo "drive-log-creta $DL_VERSION, on the system: no drive with a $FOLDER folder (or it was nearly full)"; } > "$R/info.txt"; then
            note "can't write to $R: not logging"
            sleep "$BACKOFF_S"
            return
        fi
        { read -r _b < /proc/sys/kernel/random/boot_id; } 2>/dev/null || _b=
        [ -n "$_b" ] || _b=$(date +%s)
        echo "$_b-$K" > "$R/id"
        note "logging on the system ($R, at most $DATA_CAP bytes there)"
    fi
    [ "$QUIET" = 1 ] && echo "quiet (no cluster frames): ${QWHY:-the ignition is off}" >> "$R/info.txt"
    tick
    T0=$UP S=1
    [ $MODE = data ] && trim "$MAX" -
    segf "$R" 1
    start_logcat "$SEGF"
    sync
    if [ $MODE = drive ]; then
        echo "$R" > "$W/cam-folder"
        toast "Drive log running"
        if [ -n "$MOVES" ]; then
            move_all &
            M=$!
        fi
    fi
    GEAR= GEAR_NEXT=0 PARK_AT=
    while :; do
        sleep "$POLL_S"
        sync
        if [ ! -d "$R" ]; then WHY=gone; break; fi
        if ! kill -0 "$L" 2>/dev/null; then WHY=died; break; fi
        if [ $MODE = drive ]; then
            if low "$DRV" 100; then
                toast "Drive log: the drive is nearly full, logging on the system"
                note "the drive is nearly full (below 100 MB): logging on the system"
                FULL=$DRV WHY=full
                break
            fi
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
        if [ "$WANT" != "${QUIET:-0}" ]; then
            QUIET=$WANT
            if [ "$QUIET" = 1 ]; then
                note "quiet: $QWHY, no cluster frames ($QUIET_OFF) until it's on"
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
    rm -f "$W/cam-folder"
    kill "$L" 2>/dev/null
    [ -n "$M" ] && kill "$M" 2>/dev/null
    sync
    case $WHY in
        gone) [ $MODE = drive ] && note "the drive went away: logging on the system" ;;
        died)
            tick
            if [ $((UP - T0)) -lt "$BACKOFF_S" ]; then   # ended soon after it started: not again at once
                note "logcat ended: again in $BACKOFF_S s"
                sleep "$BACKOFF_S"
            else
                note "logcat ended: starting it again"
            fi
            ;;
    esac
}

mkdir -p "$PD"
rm -f "$W/cam-folder" "$W/cam-off"
cam_watch &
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
        sleep "$POLL_S"
        continue
    fi
    LOWNOTE=
    sleep "$POLL_S"
done
