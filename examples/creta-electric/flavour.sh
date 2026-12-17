# The Creta Electric India flavour (SU2IEV, 2025), the one this logger was made for. It's an example:
# a record of what was logged while we looked into wireless Android Auto and CarPlay, the cluster's
# turn-by-turn, Bluetooth, the climate mod, EV routing, sound mods and the rear camera, and why.
# NOTES.md says what each group of tags was for and what it showed. Most of it only helps when
# looking into the same things; use it as a source of tags, and of a flavour_start that does more
# than log. Copy what you need into your own flavour (AGENTS.md).

VERSION=1.2.10
DRIVE_STATUS=1
EV_STATUS_FILE=/data/hmgapi/run/egmp-aa-ev-standalone/offload/ev-status
# The folder that turns it on (the Creta's own name, so its drives keep working).
FOLDER=creta-drive-logs
# Groups, in order (NOTES.md): HMG-API, projection (DiPO, iAP2, Android Auto) and the hotspot; the
# cluster and navigation (MicomD, NAVDUMP, ClusterService, NavigationCluster); Bluetooth; climate
# and the car's system service; keys; crashes and processes; EV routing (ours and upstream's),
# Battery Watchdog and the body module's 12 V level, Button Mapper, CarPlay EV routing; the Bluetooth manager, GC pauses, skipped
# frames, the sound settings service; ccNC; the start-up screen; EQ Engine; Engine Sound and N ASS;
# the rear camera, split screen, mode manager and MICOM audio.
TAGS="HMG-API:V DiPO:D iAP2:D Iap2:D IAP2:D hostapd:I dnsmasq:I SoftapController:V Tethering:D WifiStateMachine:D wpa_supplicant:I MicomD:D NAVDUMP:D ClusterService:D NavigationCluster:V GalReceiver:V AAProjection:D CarPlay_:D DipoServiceHandler:D BTCMManager:D BluetoothHfDevice:D MobisExternalCommunicator:I DATCService:D SystemService:D ModeKeyDispatcher:V AndroidRuntime:E ActivityManager:I EvCar:V EvModelSender:V EvLiveData:V EvDriveLog:V ChargeLearn:V RoadLearn:V EvLogUsb:I EvPrecond:V BatteryWatchdog:V BCMService:D ButtonMapper:V CarPlayEV:V BTCMService:I dalvikvm:D Choreographer:I USMService:V ccncClimate:V ccncCal:V ccncBcm:V ccncUsm:V ccNCHome:V ccncSetup:V ccncVeh:V ccncEv:V ccncSplit:V ccncVol:V ccncSctl:V ccncSeats:V ccncKeys:V ccncStartup:V ccncProfile:V ccncProfiles:V ccncCleanup:V ccncDev:I ccncCarMedia:I ConsentScreen:V EQEngineApp:I EQEngine:I EQECPW:I EQEDrv:I EngineSound.audio:I EngineSound.veh:I ASD_CRETA:I ASD_RUNTIME:I ASD_WAKE:I ASD_PACK_VERIFY:I AvmMode:D RearCamera-JNI:D TCC_RearCamera_HAL:D TCC_OMX_DEC:D SplitScreen:I ModeManagerService:I MicomAudioService:I *:S"
# Left out while the car is off (NOTES.md): the cluster's frames, by far the most lines while
# driving; the rear camera app's surround-view button status (AvmMode, about 70 lines a minute with
# the screen off: 72% of an overnight charge's log) and N ASS's modelled engine once a second
# (ASD_CRETA, 13%). Without these two the system's 40 MB lasts about 6 times as long.
QUIET_OFF="MicomD:D NAVDUMP:D ClusterService:D NavigationCluster:V AvmMode:D ASD_CRETA:I"

# The rear camera's thread stacks (CAM_*: off-car tests set them shorter).
CAM_PKG=com.hkmc.system.app.rearcamera
CAM_DELAY_S=${CAM_DELAY_S:-1}
CAM_WAIT_S=${CAM_WAIT_S:-3}
CAM_GAP_S=${CAM_GAP_S:-20}
CAM_MAX=${CAM_MAX:-12}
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
    [ -f "$W/cam-off" ] || { note "camera stack $2: the camera is on again, not asked"; return 0; }
    mkdir "$W/cam-writing-$STATUS_BOOT" 2>/dev/null || return 0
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
        log -t HMG-API "[$ID] $_tok" >/dev/null 2>&1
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
