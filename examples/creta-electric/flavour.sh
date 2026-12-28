# The Creta Electric India flavour (SU2IEV, 2025), the one this logger was made for. It's an example:
# a record of what was logged while we looked into wireless Android Auto and CarPlay, the cluster's
# turn-by-turn, Bluetooth, the climate mod, EV routing, sound mods and the rear camera, and why.
# NOTES.md says what each group of tags was for and what it showed. Most of it only helps when
# looking into the same things; use it as a source of tags, and of a flavour_start that does more
# than log. Copy what you need into your own flavour (AGENTS.md).

VERSION=1.2.20
DRIVE_STATUS=1
COPY_IN_PARK=1
# Use normal kernel writeback for streaming. Explicit sync remains mandatory for transfer and eject.
BUFFER_LIVE=1
# The Creta can lose its gear reading while the head unit is awake in ACC.
# Require an explicit BCM reading. EV readiness alone is ambiguous.
flavour_ignition_off() {
    local reading
    reading=$(hmgapid vehicle ignition 2>/dev/null) && [ "$reading" = "ignition 0" ]
}
EV_STATUS_FILE=/data/hmgapi/run/egmp-aa-ev-standalone/offload/ev-status
# The folder that turns it on (the Creta's own name, so its drives keep working).
FOLDER=creta-drive-logs
# Groups, in order (NOTES.md): HMG-API, projection (DiPO, iAP2, Android Auto) and the hotspot; the
# cluster and navigation (MicomD, NAVDUMP, ClusterService, NavigationCluster); Bluetooth; climate
# and the car's system service; keys; crashes and processes; EV routing (ours and upstream's),
# Battery Watchdog and the body module's 12 V level, Button Mapper, CarPlay EV routing; the Bluetooth manager, GC pauses, skipped
# frames, the sound settings service; ccNC; the start-up screen; EQ Engine; Engine Sound and N ASS;
# the rear camera, split screen, mode manager and MICOM audio.
# Daily profile. Use the detailed profile for raw cluster and audio diagnostics.
TAGS="HMG-API:V DiPO:D iAP2:D Iap2:D IAP2:D hostapd:I dnsmasq:I SoftapController:V Tethering:D WifiStateMachine:D wpa_supplicant:I MicomD:W NAVDUMP:D ClusterService:W NavigationCluster:V GalReceiver:V AAProjection:D CarPlay_:D DipoServiceHandler:D BTCMManager:D BluetoothHfDevice:D MobisExternalCommunicator:I DATCService:D SystemService:D ModeKeyDispatcher:V AndroidRuntime:E ActivityManager:I InputDispatcher:I InputReader:W WindowManager:W ccncVoiceKey:I AudioService:I EvCar:V EvModelSender:V EvRelay:I EvLiveData:V EvDriveLog:V ChargeLearn:V RoadLearn:V EvLogUsb:I EvPrecond:V BatteryWatchdog:V BCMService:D ButtonMapper:V CarPlayEV:V BTCMService:I dalvikvm:D Choreographer:I USMService:V ccncClimate:V ccncCal:V ccncBcm:V ccncUsm:V ccNCHome:V ccncSetup:V ccncVeh:V ccncEv:V ccncSplit:V ccncVol:V ccncSctl:V ccncSeats:V ccncKeys:V ccncStartup:V ccncProfile:V ccncProfiles:V ccncCleanup:V ccncDev:I ccncCarMedia:I ConsentScreen:V EQEngineApp:I EQEngine:I EQECPW:I EQEDrv:I EngineSound.audio:I EngineSound.veh:I ASD_CRETA:I ASD_RUNTIME:I ASD_WAKE:I ASD_PACK_VERIFY:I AvmMode:D RearCamera-JNI:D TCC_RearCamera_HAL:D TCC_OMX_DEC:D SplitScreen:W ModeManagerService:I MicomAudioService:W *:S"
# Left out while the car is off (NOTES.md): the cluster's frames, by far the most lines while
# driving; the rear camera app's surround-view button status (AvmMode, about 70 lines a minute with
# the screen off: 72% of an overnight charge's log) and N ASS's modelled engine once a second
# (ASD_CRETA, 13%). Without these two the system's 40 MB lasts about 6 times as long.
QUIET_OFF="MicomD:W NAVDUMP:D ClusterService:W NavigationCluster:V AvmMode:D ASD_CRETA:I"

# The rear camera's thread stacks (CAM_*: off-car tests set them shorter).
CAM_PKG=com.hkmc.system.app.rearcamera
CAM_DELAY_S=${CAM_DELAY_S:-1}
CAM_WAIT_S=${CAM_WAIT_S:-3}
CAM_GAP_S=${CAM_GAP_S:-20}
CAM_MAX=${CAM_MAX:-12}
CAM_STOPS_MAX=${CAM_STOPS_MAX:-48}
CAM_BYTES_MAX=${CAM_BYTES_MAX:-2097152}
TRACES=${TRACES:-/data/anr/traces.txt}

# The rear camera: after the camera goes off with Android Auto on screen, the camera app's main thread
# stalls 1 to 11 s and its window stays on top (Creta logs 26-29 Nov). While logging to a drive, CAM_DELAY_S
# after each camera-off (DATCService "onRearViewStatusChanged : false") the camera app is asked for its threads'
# stacks with SIGQUIT, as Android itself does for every ANR: Dalvik appends them to $TRACES and the app carries on.
# What it added is copied into the log folder as camera-stack-NN.txt: the main thread's stack names the call it
# waits in. Never while the camera is on again (checked just before the signal), at most CAM_MAX a start and
# CAM_GAP_S apart. Older buffered lines are skipped: the watch logs a marker first and acts only on lines after it.
cam_snap() {   # $1: the camera-off line's date and time, $2: its number
    sleep "$CAM_DELAY_S"
    [ -f "$W/cam-off" ] || return 0
    mkdir "$W/cam-writing-$STATUS_BOOT" 2>/dev/null || { note "camera stack $2: writer busy"; return 0; }
    if [ -s "$W/log-folder" ]; then cam_write "$@"; fi
    rmdir "$W/cam-writing-$STATUS_BOOT"
}

cam_write() {
    _cf=
    read -r _cf < "$W/log-folder" 2>/dev/null
    [ -n "$_cf" ] && [ -d "$_cf" ] || return 0
    _cp=
    ps > "$W/ps.txt" 2>/dev/null
    while read -r _a _b _c; do
        case "$_c" in *" $CAM_PKG") _cp=$_b ;; esac
    done < "$W/ps.txt"
    case "$_cp" in ''|*[!0-9]*) note "camera stack $2: $CAM_PKG isn't running"; return 0 ;; esac
    _s0=$(size_of "$TRACES"); [ -n "$_s0" ] || _s0=0
    [ -f "$W/cam-off" ] || return 0
    kill -3 "$_cp" 2>/dev/null || { note "camera stack $2: the signal was refused"; return 0; }
    sleep "$CAM_WAIT_S"
    _s1=$(size_of "$TRACES"); [ -n "$_s1" ] || _s1=0
    _o=$_cf/camera-stack-$2.txt
    [ ! -e "$_o" ] || return 0
    _g=$((_s1 - _s0))
    _stack=$W/camera-section
    _actual=0
    if [ "$_g" -gt 0 ] && [ "$_g" -le "$CAM_BYTES_MAX" ] &&
       dd if="$TRACES" bs=1 skip="$_s0" count="$_g" 2>/dev/null | cam_extract "$_cp" > "$_stack"; then
        echo "rear camera off at $1 (log time); stacks asked $CAM_DELAY_S s later, pid $_cp" > "$_o" &&
            cat "$_stack" >> "$_o" && _actual=$(size_of "$_o")
        if [ "${_actual:-0}" -gt "$(size_of "$_stack")" ] && grep -q "^----- end $_cp -----" "$_o"; then
            note "camera stack $2: $_actual bytes (rear camera off at $1)"
        else
            note "camera stack $2: incomplete copy"
        fi
    else
        note "camera stack $2: missing or incomplete target section"
    fi
    rm -f "$_stack"
}

# Binder caller first, then up to 127 peers. Read only names and wait channels.
# Never signal the service. A zero or missing channel is common on locked kernels.
cam_thread() {
    _name=? _wait=?
    { IFS= read -r _name < "$1/comm"; } 2>/dev/null
    { IFS= read -r _wait < "$1/wchan"; } 2>/dev/null
    echo "$2 tid=${1##*/} name=${_name:-?} wait=${_wait:-?}"
}

# Keep only the marker and a validated kernel timestamp, never the raw ring.
cam_display() {
    dmesg 2>/dev/null | grep 'direct_display_if_' | (
        set --
        while IFS= read -r _line; do
            case $_line in
                *direct_display_if_start*) _edge=start ;;
                *direct_display_if_stop*) _edge=stop ;;
                *) continue ;;
            esac
            _ts=${_line#*\[}; _ts=${_ts%%\]*}
            case $_ts in ''|*[!0-9.\ ]*) _ts=? ;; esac
            [ "$#" -lt 32 ] || shift
            set -- "$@" "kernel [$_ts] direct_display_if_$_edge"
        done
        [ "$#" -gt 0 ] || echo "kernel markers unavailable or absent"
        for _marker do echo "$_marker"; done
    )
}

# Only emit known component classes. Do not copy window titles, focus IDs,
# spoken text, media metadata or a raw dumpsys listing into the log.
component_role() {
    case "$1" in
        *com.hkmc.system.app.rearcamera*|*AvmCamera*) _role=camera ;;
        *com.google.android.projection.sink*) _role=aa ;;
        *com.daudio.app.dipo*) _role=carplay ;;
        *dev.ccnc.voice*) _role=voice ;;
        *dev.ccnc.home*) _role=home ;;
        *com.hkmc.av.app.radiodrm*) _role=radio ;;
        *) _role=other ;;
    esac
}

# During a slow close only. KitKat dump formats differ. Never infer an empty
# queue from missing data. The caller runs in a worker outside the watch loop.
input_snapshot() {
    dumpsys input 2>/dev/null | grep -E 'Focused(Window|Application):|InboundQueue:|PendingEvent:|DispatchFrozen:|WaitQueue:' | (
        _found=0
        while read -r _field _value; do
            case "$_field" in
                FocusedWindow:|FocusedApplication:)
                    component_role "$_value"
                    echo "input $_field $_role" ;;
                DispatchFrozen:)
                    case "$_value" in true|false|0|1) echo "input frozen=$_value" ;; *) continue ;; esac ;;
                PendingEvent:)
                    case "$_value" in
                        *KeyEvent*) _kind=key ;;
                        *MotionEvent*) _kind=motion ;;
                        '<none>'|'<empty>') _kind=none ;;
                        *) _kind=unknown ;;
                    esac
                    echo "input pending=$_kind" ;;
                InboundQueue:|WaitQueue:)
                    case "$_value" in '<empty>') continue ;; esac
                    _count=${_value%% *}
                    case "$_count" in ''|*[!0-9]*) _count=nonempty_or_unknown ;; esac
                    echo "input $_field $_count" ;;
                *) continue ;;
            esac
            _found=$((_found + 1))
            [ "$_found" -lt 12 ] || break
        done
        [ "$_found" -gt 0 ] || echo "input snapshot unavailable"
    )
}

# These tags can contain private details. Reduce to a bounded set of labels
# with original logcat time, even while USB logging waits for an idle drive.
button_context() {
    case "$1 $2" in
        "ccncVoice: voice blocked: rear camera"*) _event=voice_camera_block ;;
        "ccncVoice: voice blocked: call"*|"ccncVoice: voice button ignored: call"*) _event=voice_call_block ;;
        "ccncVoice: voice button again"*) _event=voice_repeat ;;
        "ccncVoice: closed") _event=voice_closed ;;
        "ccncVoice: car audio: "*) _event=voice_audio ;;
        "AudioService: "*| "MediaFocusControl: "*|"AudioFocus: "*|"MediaButtonReceiver: "*)
            case "$2" in
                *abandonAudioFocus*) _event=focus_abandon ;;
                *requestAudioFocus*) _event=focus_request ;;
                *dispatchMediaKeyEvent*|*dispatchMediaKey*|*sendMediaKeyEvent*)
                    case "$2" in
                        *KEYCODE_MEDIA_PLAY_PAUSE*|*keyCode=85,*) _event=toggle ;;
                        *KEYCODE_MEDIA_PAUSE*|*keyCode=127,*) _event=pause ;;
                        *KEYCODE_MEDIA_PLAY*|*keyCode=126,*) _event=play ;;
                        *) return ;;
                    esac ;;
                *) return ;;
            esac ;;
        *) return ;;
    esac
    component_role "$2"
    case "$1" in ccncVoice:) _role=voice ;; esac
    log -t HMG-API "[$ID] button-context $_d $_t $_event $_role" >/dev/null 2>&1
    _events=$((_events + 1))
    [ "$_events" -ne 512 ] || note "button-context limit reached"
}

cam_pending() {
    [ -f "$W/cam-stop" ] && read -r _active < "$W/cam-stop" && [ "$_active" = "$1" ] &&
        read -r _where < "$W/log-folder" && [ "$_where" = "$2" ]
}

cam_hold() {
    # $1 unique stop token, $2 PID, $3 TID, $4 log time, $5 USB log directory
    _tasks=${CAM_PROC:-/proc}/$2/task
    _tmp=$W/hold-$1
    for _round in 1 2; do
        sleep "${CAM_SAMPLE_S:-1}"
        cam_pending "$1" "$5" || break
        read -r _up _rest < /proc/uptime
        {
            echo "stop $4 service=$2 caller=$3 sample=$_round uptime=$_up"
            cam_thread "$_tasks/$3" caller
            _left=127
            for _task in "$_tasks"/*; do
                [ -d "$_task" ] && [ "$_task" != "$_tasks/$3" ] || continue
                cam_thread "$_task" peer
                _left=$((_left - 1))
                [ "$_left" -gt 0 ] || { echo "thread limit"; break; }
            done
            if [ "$_round" = 1 ]; then
                cam_display
            else
                input_snapshot
            fi
        } >> "$_tmp"
    done
    if [ -s "$_tmp" ]; then
        cam_save_hold "$1" "$5" "$_tmp"
        rm -f "$_tmp"
    fi
}

# The stack worker can keep the eject interlock through a slow preview stop.
# Wait only in this background worker, without holding the interlock. A release
# ends sampling, but the samples already collected are still worth saving.
cam_save_hold() {
    _tries=12
    while ! mkdir "$W/cam-writing-$STATUS_BOOT" 2>/dev/null; do
        [ -s "$W/log-folder" ] && read -r _where < "$W/log-folder" && [ "$_where" = "$2" ] || return 0
        [ "$_tries" -gt 0 ] || { note "camera hold $1: writer busy, sample skipped"; return 0; }
        _tries=$((_tries - 1))
        sleep 1
    done
    # Recheck the session under the lock before touching the USB.
    if [ -s "$W/log-folder" ] && read -r _where < "$W/log-folder" && [ "$_where" = "$2" ]; then
        _dest=$2/camera-hold-$1.txt
        if [ -e "$_dest" ]; then
            note "camera hold $1: keeping existing sample"
        else
            cp "$3" "$_dest" && same "$3" "$_dest" || note "camera hold $1: incomplete copy"
        fi
    fi
    rmdir "$W/cam-writing-$STATUS_BOOT"
}

# A concurrent ANR can replace the trace file. Publish only a complete target section.
cam_extract() {
    _state=seek
    while IFS= read -r _line; do
        case "$_line" in
            "----- pid $1 at "*) [ "$_state" != target ] || return 1; _header=$_line; _state=pid ;;
            "----- pid "*) [ "$_state" != target ] || return 1; _state=seek ;;
            "Cmd line: $CAM_PKG")
                if [ "$_state" = pid ]; then echo "$_header"; _state=target; fi ;;
            "Cmd line: "*) [ "$_state" != target ] || return 1; _state=seek ;;
            "----- end $1 -----")
                if [ "$_state" = target ]; then echo "$_line"; return 0; fi
                _state=seek ;;
            "----- end "*) _state=seek ;;
        esac
        case $_state in target) echo "$_line" ;; esac
    done
    return 1
}

# Observe only the three numeric SVM configuration records. The first read may
# predate the watcher marker. Never feed service text into the camera triggers.
cam_spec() {
    case "$1" in
        "SvmTyp3Value:::data.. = "*,\ value\ =\ *) _kind=frame; _value=${1##* = } ;;
        "onEventSvmTyp3::data = "*) _kind=event; _value=${1#* = } ;;
        "isSupportChildrenSchoolVehicleSpec SvmTyp3 Value(bit3) = "*) _kind=query; _value=${1#* = } ;;
        *) return 0 ;;
    esac
    case "$_value" in
        0|[1-9]|[1-9][0-9]|1[0-9][0-9]|2[0-4][0-9]|25[0-5]|-[1-9]|-[1-9][0-9]|-1[01][0-9]|-12[0-8]) ;;
        *) return 0 ;;
    esac
    case "$_d $_t" in
        [0-9][0-9]-[0-9][0-9]\ [0-9][0-9]:[0-9][0-9]:[0-9][0-9].[0-9][0-9][0-9]) ;;
        *) return 0 ;;
    esac
    log -t HMG-API "[$ID] camera-spec $_d $_t $_kind $_value" >/dev/null 2>&1
    _specs=$((_specs + 1))
}

# The EQ port publishes a 4 KiB status file once per second on stream changes.
# Wait off the watch loop for the final write counters. Do not read audio, the
# control file, the live meter or the microphone entries. A missing file or
# sample is inconclusive. A recent stream can belong to an adjacent prompt.
prompt_outputs() {
    local file bytes row found=0 pid_ok= count=0
    sleep "${PROMPT_WAIT_S:-2}"
    file=${PROMPT_DIR:-/data/hmgapi/mods/eq-engine/var/cpw}/status.$1
    if [ -f "$file" ] && [ ! -L "$file" ]; then
        bytes=$(size_of "$file")
        if [ -n "$bytes" ] && [ "$bytes" -le 4096 ]; then
            # Only numeric fields in the known status format may reach logcat.
            grep -E '^(pid=[0-9]+|eq_buffers=[0-9]+|s[0-9]+=card=[0-9]+ device=[0-9]+ dir=out rate=[0-9]+ ch=[0-9]+ fmt=s(8|16|24|32) period=[0-9]+x[0-9]+ state=(open|closed) calls=[0-9]+ idle_s=(-1|[0-5])( fps=[0-9]+ errs=[0-9]+( peak_db=-?[0-9]+[.][0-9])?)?)$' "$file" 2>/dev/null | {
                while read -r row; do
                    case "$row" in
                        "pid=$1") pid_ok=1; continue ;;
                        pid=*) break ;;
                    esac
                    [ -n "$pid_ok" ] && [ "${#row}" -le 220 ] || continue
                    case "$row" in s*) found=1 ;; esac
                    log -t HMG-API "[$ID] cp-prompt $2 $3 $row" >/dev/null 2>&1
                    count=$((count+1))
                    [ "$count" -lt 6 ] || break
                done
                [ "$found" = 1 ]
            } && return 0
        fi
    fi
    log -t HMG-API "[$ID] cp-prompt $2 $3 output=unavailable" >/dev/null 2>&1
}

# The existing ccNC volume poll has no stream number in the service log.
# Keep its numeric readings as timed observations only. No added audio calls.
prompt_event() {
    local level
    case "$_g $_r" in
        "CarPlay_: [ DipoService ] --< StartAudio : NaviSound - DIPOALT")
            _cp_pid=
            [ "$_cp_count" -lt 32 ] || return 0
            case "$_p" in ''|*[!0-9]*|0*) return 0 ;; esac
            [ "${#_p}" -le 7 ] || return 0
            _cp_pid=$_p _cp_count=$((_cp_count+1)) _cp_reads=0
            log -t HMG-API "[$ID] cp-prompt $_cp_count $_t start prior=${_cp_level:-unknown}" >/dev/null 2>&1 ;;
        "CarPlay_: [ DipoService ] onAudioStreamStop() audioStream: Alt,"*)
            [ -n "$_cp_pid" ] && [ "$_cp_pid" = "$_p" ] || return 0
            prompt_outputs "$_cp_pid" "$_cp_count" "$_t" </dev/null &
            _cp_pid= ;;
        "CarPlay_: [ DipoService ] --< StartAudio : NaviSound - DIPOALT failed"|"CarPlay_: [ DipoService ] --< StartAudio : AltSound -"*)
            if [ "$_cp_pid" = "$_p" ]; then _cp_pid=; fi ;;
        "MicomAudioService: getStreamVolume() : vol : "*)
            level=${_r##* : }
            case "$level" in -1|[0-9]|[1-9][0-9]|1[0-9][0-9]|2[0-4][0-9]|25[0-5]) ;; *) return 0 ;; esac
            _cp_level=$level
            [ -n "$_cp_pid" ] && [ "$_cp_reads" -lt 16 ] || return 0
            _cp_reads=$((_cp_reads+1))
            case "$_cp_reads" in 2|6|16)
                log -t HMG-API "[$ID] cp-prompt $_cp_count $_t read=$_cp_reads vol=$level" >/dev/null 2>&1 ;;
            esac ;;
    esac
}

cam_watch() {
    _seq=0
    note "capture: buttons-v2 and camera waits enabled"
    while :; do
        read -r _u0 _x < /proc/uptime
        _tok="camera watch $$ $_u0"
        log -t HMG-API "[$ID] $_tok" >/dev/null 2>&1
        logcat -v threadtime -s HMG-API:I DATCService:D TCC_RearCamera_HAL:D RearCamera-JNI:D ccncVoice:I AudioService:D MediaFocusControl:I AudioFocus:I MediaButtonReceiver:I PgsService:D CarPlay_:I MicomAudioService:I 2>/dev/null | {
            _events=0 _seen= _k=0 _last=-100000 _holds=0 _specs=0
            _cp_count=0 _cp_pid= _cp_level= _cp_reads=0
            rm -f "$W/cam-stop"
            while read -r _d _t _p _i _v _g _r; do
                if [ "$_g" = PgsService: ]; then
                    if [ "$_specs" -lt 64 ]; then cam_spec "$_r"; fi
                    continue
                fi
                if [ -z "$_seen" ]; then
                    case "$_r" in *"$_tok"*) _seen=1 ;; esac
                    continue
                fi
                case "$_g" in
                    CarPlay_:|MicomAudioService:)
                        case "$_t" in [0-9][0-9]:[0-9][0-9]:[0-9][0-9].[0-9][0-9][0-9]) prompt_event ;; esac
                        continue ;;
                    ccncVoice:|AudioService:|MediaFocusControl:|AudioFocus:|MediaButtonReceiver:)
                        if [ "$_events" -lt 512 ]; then button_context "$_g" "$_r"; fi
                        continue ;;
                esac
                case "$_g $_r" in
                    "RearCamera-JNI: release camera"*)
                        rm -f "$W/cam-stop"
                        # A main-thread release already passed stopPreview.
                        # Ignore unrelated worker-thread releases for the app stack.
                        if [ "$_p" = "$_i" ]; then rm -f "$W/cam-off"; fi
                        ;;
                    "TCC_RearCamera_HAL: disableMsgType = 4112")
                        rm -f "$W/cam-stop"
                        case $_p:$_i in *[!0-9:]*|:*|*:) continue ;; esac
                        [ "$_holds" -lt "$CAM_STOPS_MAX" ] && [ -s "$W/log-folder" ] || continue
                        read -r _folder < "$W/log-folder" || continue
                        _seq=$((_seq + 1))
                        echo "$_seq" > "$W/cam-stop"
                        _holds=$((_holds + 1))
                        cam_hold "$_seq" "$_p" "$_i" "$_d $_t" "$_folder" &
                        ;;
                    *"onRearViewStatusChanged : true"*) rm -f "$W/cam-off" "$W/cam-stop" ;;
                    *"onRearViewStatusChanged : false"*)
                        : > "$W/cam-off"
                        [ "$_k" -lt "$CAM_MAX" ] || continue
                        [ -s "$W/log-folder" ] || continue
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

flavour_start() {
    rm -f "$W/cam-off"
    cam_watch
}
