#!/bin/sh
# Off-car tests of the Creta flavour: its tags, quiet without the cluster's, and its flavour_start
# (the rear camera app's thread stacks), run on the engine in drive-log/. The engine's own tests are
# drive-log/test.sh (they also check this flavour's VERSION, FOLDER and tags against its mod.json).
cd "$(dirname "$0")"
ROOT=$(cd ../.. && pwd)
ENGINE=$ROOT/drive-log/svc/drive-log.sh FLAV=$PWD/flavour.sh MODJSON=$PWD/mod.json
. "$ROOT/test/lib.sh"
camrun() { run CAM_DELAY_S=0.5 CAM_WAIT_S=0.5 CAM_GAP_S=2 TRACES="$T/traces.txt" "$@"; }

# --- the tags ---
setup tags
mkdir "$T/usb1/$F"
echo 1 > "$T/ign"
run
check "a log on the drive's $F folder" 'wait_for 3 "[ -s \"$T/usb1/$F/log1/logcat-001.txt\" ]"'
check "info.txt names the Creta flavour and the engine" 'grep -q "^drive-log-creta 1.2.10 (drive-log engine " "$T/usb1/$F/log1/info.txt"'
A=$T/logcat.args
check "EV live data tag recorded" 'grep -q "EvLiveData:V" "$A"'
check "tags of finished investigations gone" '! grep -q "MicomAudioService:D\|EngineSound:\|EngineSound.service" "$A"'
check "the rear camera's tags, SplitScreen/ModeManagerService/MicomAudioService at info" 'grep -q "AvmMode:D RearCamera-JNI:D TCC_RearCamera_HAL:D TCC_OMX_DEC:D SplitScreen:I ModeManagerService:I MicomAudioService:I" "$A"'
check "no chatty debug SplitScreen/ModeManagerService" '! grep -q "SplitScreen:[DV]\|ModeManagerService:[DV]" "$A"'
check "ccNC 2.0.3, start-up screen, EQ and Engine Sound underrun tags" 'grep -q "ccncSctl:V.*ccncStartup:V.*ConsentScreen:V.*EQEngineApp:I.*EQECPW:I.*EngineSound.audio:I" "$A"'
check "the Bluetooth manager, GC, frames, process and USM tags" 'grep -q "BTCMService:I" "$A" && grep -q "dalvikvm:D" "$A" && grep -q "Choreographer:I" "$A" && grep -q "ActivityManager:I" "$A" && ! grep -q "ActivityManager:W" "$A" && grep -q "USMService:V" "$A"'
check "ccNC's tags" '_ok=1; for t in ccncClimate ccncCal ccncBcm ccncUsm ccNCHome ccncSetup ccncVeh ccncEv ccncSplit ccncVol; do grep -q "$t:V" "$A" || _ok=0; done; [ $_ok = 1 ]'
check "the cluster's tags while READY" 'grep -q "MicomD:D NAVDUMP:D ClusterService:D NavigationCluster:V" "$A"'
check "everything else silent, last" 'grep -q "MicomAudioService:I \*:S\$" "$A"'
echo 0 > "$T/ign"
check "car off for QUIET_AFTER_S: no cluster tags" 'wait_for 6 "grep -q \"quiet: the ignition is off\" \"$T/notes\"" && wait_for 4 "lastargs | grep -v -q MicomD"'
last=$(lastargs)
check "quiet: none of the cluster's, the others kept" '! echo "$last" | grep -q "MicomD\|ClusterService\|NavigationCluster\|NAVDUMP" && echo "$last" | grep -q "HMG-API:V.*DATCService:D.*CarPlayEV:V.*BTCMService:I.*ccncVol:V.*EQEngineApp:I.*EngineSound.audio:I.*ASD_RUNTIME:I.*RearCamera-JNI:D.*MicomAudioService:I \*:S"'
check "quiet: no rear camera button status or modelled engine, the camera's other tags kept" '! echo "$last" | grep -q "AvmMode\|ASD_CRETA" && echo "$last" | grep -q "RearCamera-JNI:D TCC_RearCamera_HAL:D TCC_OMX_DEC:D"'
check "upstream mods' tags and the body module's kept while quiet" 'echo "$last" | grep -q "RoadLearn:V.*BatteryWatchdog:V BCMService:D ButtonMapper:V"'
check "N ASS's other tags kept while quiet" 'echo "$last" | grep -q "EngineSound.veh:I ASD_RUNTIME:I ASD_WAKE:I ASD_PACK_VERIFY:I"'
stop

# --- flavour_start: the rear camera app's stacks after the camera goes off ---
OFF='11-04 09:10:00.000   698   775 D DATCService: onRearViewStatusChanged : false'
ON='11-04 09:10:00.000   698   775 D DATCService: onRearViewStatusChanged : true'
# a stand-in camera app: on SIGQUIT it appends "stacks" to the traces file, as Dalvik does, and counts them
camapp() {
    echo "----- earlier ANR dump -----" > "$T/traces.txt"
    # (python: a shell started with & ignores SIGQUIT and can't trap it)
    python3 -c 'import signal,sys,time
t,q=sys.argv[1],sys.argv[2]
def h(s,f):
    open(t,"a").write("----- pid stacks -----\n  at android.hardware.Camera.release(Native Method)\n")
    open(q,"a").write("q\n")
signal.signal(signal.SIGQUIT,h)
while True: time.sleep(0.05)' "$T/traces.txt" "$T/quits" &
    CAMPID=$!; echo "u0_a20 $CAMPID 172 500 50 ffffffff 00000000 S com.hkmc.system.app.rearcamera" > "$T/ps-extra"
}
setup camera
mkdir "$T/usb1/$F"
echo "$OFF" > "$T/side-old"
camapp
camrun
check "camera: the watch has its own logcat, the log still one" 'wait_for 3 "[ -s \"$T/side.args\" ]" && grep -q -- "-s HMG-API:I DATCService:D" "$T/side.args" && wait_for 3 "[ \"\$(logcats)\" = 1 ]"'
sleep 1.5
check "camera: a camera-off from before the watch started: nothing asked" '[ ! -f "$T/quits" ] && [ -z "$(ls "$T"/usb1/$F/log*/camera-stack-* 2>/dev/null)" ]'
pkill -f "$T/bin/logcat -v threadtime -s HMG-API" 2>/dev/null || true
check "camera: its logcat ended mid-log, started again, older lines replayed: nothing asked" 'wait_for 5 "[ \$(grep -c . \"$T/side.args\") -ge 2 ]" && sleep 1.5 && [ ! -f "$T/quits" ]'
echo "$OFF" > "$T/side-emit"
check "camera off: the app asked for its stacks once" 'wait_for 4 "[ -f \"$T/quits\" ]" && [ "$(grep -c q "$T/quits")" = 1 ]'
check "camera off: what it added copied to the log folder, the older dump not" 'wait_for 4 "grep -q Camera.release $T/usb1/$F/log1/camera-stack-01.txt" && grep -q "^rear camera off at 11-04 09:10:00.000" "$T/usb1/$F/log1/camera-stack-01.txt" && ! grep -q "earlier ANR" "$T/usb1/$F/log1/camera-stack-01.txt"'
check "camera off: noted in the log" 'wait_for 4 "grep -q \"camera stack 01: .* bytes\" \"$T/notes\"" '
sleep 2.2
printf '%s\n%s\n' "$OFF" "$ON" > "$T/side-emit"
sleep 2
check "camera on again within CAM_DELAY_S: not asked" '[ "$(grep -c q "$T/quits")" = 1 ] && grep -q "camera stack 02: the camera is on again, not asked" "$T/notes"'
sleep 2.2
printf '%s\n' "$OFF" > "$T/side-emit"; sleep 0.3; printf '%s\n' "$OFF" > "$T/side-emit"
sleep 3
check "two camera-offs within CAM_GAP_S: asked once" '[ "$(grep -c q "$T/quits")" = 2 ] && [ -f "$T/usb1/$F/log1/camera-stack-03.txt" ] && [ ! -f "$T/usb1/$F/log1/camera-stack-04.txt" ]'
check "camera app still running after its stacks" 'kill -0 $CAMPID'
stop; kill $CAMPID 2>/dev/null || true

setup camera-nodrive
camapp
camrun
check "camera, no drive: the watch runs" 'wait_for 3 "[ -s \"$T/side.args\" ]" && wait_for 3 "[ -s \"$T/data/pending/b0001/logcat-001.txt\" ]"'
sleep 0.5
echo "$OFF" > "$T/side-emit"
sleep 2
check "camera, logging on the system only: nothing asked" '[ ! -f "$T/quits" ]'
stop; kill $CAMPID 2>/dev/null || true

setup camera-max
mkdir "$T/usb1/$F"
camapp
camrun CAM_GAP_S=0 CAM_MAX=2
wait_for 3 "[ -s \"$T/side.args\" ]"; sleep 0.5
for i in 1 2 3; do echo "$OFF" > "$T/side-emit"; sleep 1.2; done
sleep 1.5
check "camera: at most CAM_MAX a start" '[ "$(grep -c q "$T/quits")" = 2 ]'
stop; kill $CAMPID 2>/dev/null || true

finish
