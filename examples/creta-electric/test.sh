#!/bin/sh
# Off-car tests of the Creta flavour: its tags, quiet without the cluster's, and its flavour_start
# (the rear camera app's thread stacks), run on the engine in drive-log/. The engine's own tests are
# drive-log/test.sh (they also check this flavour's VERSION, FOLDER and tags against its mod.json).
cd "$(dirname "$0")"
ROOT=$(cd ../.. && pwd)
ENGINE=$ROOT/drive-log/svc/drive-log.sh FLAV=$PWD/flavour.sh MODJSON=$PWD/mod.json
. "$ROOT/test/lib.sh"
camrun() { run CAM_DELAY_S=0.5 CAM_WAIT_S=0.5 CAM_GAP_S=2 TRACES="$T/traces.txt" "$@"; }

# Exercise the real Creta off-state fallback independently from hv.ready.
setup offcopy
mkdir "$T/usb0/$F-idle"
seed b0001
echo 0 > "$T/ign"
echo 1 > "$T/bcm"
echo slow > "$T/cpmode"
run SEG_BYTES=1000000
check "not READY with ignition on does not allow transfer" 'wait_for 5 "grep -q PARK_WAIT $T/svc.log" && no_loss'
echo - > "$T/bcm"
sleep .5
check "unknown ignition does not mean off" '[ -f "$T/data/pending/b0001/logcat-001.txt" ]'
echo 0 > "$T/bcm"
check "ignition off resumes despite missing gear" 'wait_for 5 "grep -q \"ignition off confirmed\" $T/notes"'
echo 1 > "$T/bcm"
check "ignition on again pauses before next file" 'wait_for 5 "[ -f $T/data/copy-park ] && [ ! -f $T/data/pending/b0001/logcat-001.txt ]" && [ -f "$T/data/pending/b0001/logcat-002.txt" ] && no_loss'
echo 0 > "$T/gear"
echo 0 > "$T/bcm"
check "ignition off without Park drains pending files" 'wait_for 5 "[ ! -d $T/data/pending/b0001 ]" && no_loss'
stop

# --- the tags ---
setup streaming
mkdir "$T/usb1/$F"
echo 1 > "$T/ign"
echo "#!/bin/sh
echo sync >> $T/global-sync" > "$T/bin/sync"
run SEG_BYTES=1000000
check "streaming starts" 'wait_for 3 "[ -s $T/usb1/$F/log1/logcat-001.txt ]"'
sleep 1
check "five polls of live USB capture need no global sync" '[ ! -e "$T/global-sync" ] && kill -0 "$P"'
stop

setup tags
mkdir "$T/usb1/$F"
echo 1 > "$T/ign"
run
check "a log on the drive's $F folder" 'wait_for 3 "[ -s \"$T/usb1/$F/log1/logcat-001.txt\" ]"'
check "info.txt names the Creta flavour and the engine" 'grep -q "^drive-log-creta 1.2.20 (drive-log engine " "$T/usb1/$F/log1/info.txt"'
A=$T/logcat.args
check "relay descriptor summaries enabled" 'grep -qw "EvRelay:I" "$A"'
check "EV live data tag recorded" 'grep -q "EvLiveData:V" "$A"'
check "tags of finished investigations gone" '! grep -q "MicomAudioService:D\|EngineSound:\|EngineSound.service" "$A"'
check "the rear camera's tags, SplitScreen and MicomAudioService at warning, ModeManagerService at info" 'grep -q "AvmMode:D RearCamera-JNI:D TCC_RearCamera_HAL:D TCC_OMX_DEC:D SplitScreen:W ModeManagerService:I MicomAudioService:W" "$A"'
check "no chatty debug SplitScreen/ModeManagerService" '! grep -q "SplitScreen:[DV]\|ModeManagerService:[DV]" "$A"'
check "ccNC 2.0.3, start-up screen, EQ and Engine Sound underrun tags" 'grep -q "ccncSctl:V.*ccncStartup:V.*ConsentScreen:V.*EQEngineApp:I.*EQECPW:I.*EngineSound.audio:I" "$A"'
check "the Bluetooth manager, GC, frames, process and USM tags" 'grep -q "BTCMService:I" "$A" && grep -q "dalvikvm:D" "$A" && grep -q "Choreographer:I" "$A" && grep -q "ActivityManager:I" "$A" && ! grep -q "ActivityManager:W" "$A" && grep -q "USMService:V" "$A"'
check "ccNC's tags" '_ok=1; for t in ccncClimate ccncCal ccncBcm ccncUsm ccNCHome ccncSetup ccncVeh ccncEv ccncSplit ccncVol; do grep -q "$t:V" "$A" || _ok=0; done; [ $_ok = 1 ]'
check "the cluster's tags while READY" 'grep -q "MicomD:W NAVDUMP:D ClusterService:W NavigationCluster:V" "$A"'
check "everything else silent, last" 'grep -q "MicomAudioService:W \*:S\$" "$A"'
echo 0 > "$T/ign"
check "car off for QUIET_AFTER_S: no cluster tags" 'wait_for 6 "grep -q \"quiet: the ignition is off\" \"$T/notes\"" && wait_for 4 "lastargs | grep -v -q MicomD"'
last=$(lastargs)
check "quiet: none of the cluster's, the others kept" '! echo "$last" | grep -q "MicomD\|ClusterService\|NavigationCluster\|NAVDUMP" && echo "$last" | grep -q "HMG-API:V.*DATCService:D.*CarPlayEV:V.*BTCMService:I.*ccncVol:V.*EQEngineApp:I.*EngineSound.audio:I.*ASD_RUNTIME:I.*RearCamera-JNI:D.*MicomAudioService:W \*:S"'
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
    python3 -c 'import os,signal,sys,time
t,q=sys.argv[1],sys.argv[2]
def h(s,f):
    open(t,"a").write(f"----- pid {os.getpid()} at test -----\nCmd line: com.hkmc.system.app.rearcamera\n  at android.hardware.Camera.release(Native Method)\n----- end {os.getpid()} -----\n")
    open(q,"a").write("q\n")
signal.signal(signal.SIGQUIT,h)
while True: time.sleep(0.05)' "$T/traces.txt" "$T/quits" &
    CAMPID=$!; echo "u0_a20 $CAMPID 172 500 50 ffffffff 00000000 S com.hkmc.system.app.rearcamera" > "$T/ps-extra"
}
setup camera
mkdir "$T/usb1/$F"
echo "$OFF" > "$T/side-old"
echo '01-01 15:00:10.110  700  801 D PgsService: SvmTyp3Value:::data.. = 3, value = 3' >> "$T/side-old"
camapp
camrun
check "camera: the watch has its own logcat, the log still one" 'wait_for 3 "[ -s \"$T/side.args\" ]" && grep -q -- "-s HMG-API:I DATCService:D" "$T/side.args" && wait_for 3 "[ \"\$(logcats)\" = 1 ]"'
sleep 1.5
check "camera: a camera-off from before the watch started: nothing asked" '[ ! -f "$T/quits" ] && [ -z "$(ls "$T"/usb1/$F/log*/camera-stack-* 2>/dev/null)" ]'
check "capture a buffered SVM reading without enabling unfiltered service logging" 'grep -q "PgsService:D" "$T/side.args" && ! grep -q PgsService "$T/logcat.args" && grep -q "camera-spec 01-01 15:00:10.110 frame 3$" "$T/notes"'
cat > "$T/side-emit" <<'LINES'
12-20 11:07:21.420  700  801 D PgsService: onEventSvmTyp3::data = -1
12-20 11:07:21.430  700  801 D PgsService: isSupportChildrenSchoolVehicleSpec SvmTyp3 Value(bit3) = 255
12-20 11:07:21.440  700  801 D PgsService: OTHER private onRearViewStatusChanged : false
12-20 11:07:21.450  700  801 D PgsService: onEventSvmTyp3::data = 3 private
12-20 11:07:21.460  700  801 D PgsService: onEventSvmTyp3::data = 256
12-20 11:07:21.470  700  801 D PgsService: onEventSvmTyp3::data = -129
private 11:07:21.480  700  801 D PgsService: onEventSvmTyp3::data = 3
LINES
check "only signed event and unsigned query retained" 'wait_for 3 "grep -q \"camera-spec .* query 255\" $T/notes" && grep -q "camera-spec .* event -1$" "$T/notes" && ! grep -q private "$T/notes" && [ "$(grep -c camera-spec "$T/notes")" = 3 ]'
for i in $(seq 1 75); do echo '12-20 11:07:22.001  700  801 D PgsService: onEventSvmTyp3::data = 3'; done > "$T/side-emit"
check "bounded service output with no camera action" 'wait_for 4 "[ \$(grep -c camera-spec $T/notes) -eq 64 ]" && sleep 0.5 && [ "$(grep -c camera-spec "$T/notes")" = 64 ] && [ ! -e "$T/quits" ]'
pkill -f "$T/bin/logcat -v threadtime -s HMG-API" 2>/dev/null || true
check "camera: its logcat ended mid-log, started again, older lines replayed: nothing asked" 'wait_for 5 "[ \$(grep -c . \"$T/side.args\") -ge 2 ]" && sleep 1.5 && [ ! -f "$T/quits" ]'
echo "$OFF" > "$T/side-emit"
check "camera off: the app asked for its stacks once" 'wait_for 4 "[ -f \"$T/quits\" ]" && [ "$(grep -c q "$T/quits")" = 1 ]'
check "camera off: what it added copied to the log folder, the older dump not" 'wait_for 4 "grep -q Camera.release $T/usb1/$F/log1/camera-stack-01.txt" && grep -q "^rear camera off at 11-04 09:10:00.000" "$T/usb1/$F/log1/camera-stack-01.txt" && ! grep -q "earlier ANR" "$T/usb1/$F/log1/camera-stack-01.txt"'
check "camera off: noted in the log" 'wait_for 4 "grep -q \"camera stack 01: .* bytes\" \"$T/notes\"" '
sleep 2.2
printf '%s\n%s\n' "$OFF" "$ON" > "$T/side-emit"
sleep 2
check "camera on again within CAM_DELAY_S: not asked" '[ "$(grep -c q "$T/quits")" = 1 ] && [ ! -f "$T/data/cam-off" ]'
sleep 2.2
printf '%s\n' "$OFF" > "$T/side-emit"; sleep 0.3; printf '%s\n' "$OFF" > "$T/side-emit"
sleep 3
check "two camera-offs within CAM_GAP_S: asked once" '[ "$(grep -c q "$T/quits")" = 2 ] && [ -f "$T/usb1/$F/log1/camera-stack-03.txt" ] && [ ! -f "$T/usb1/$F/log1/camera-stack-04.txt" ]'
check "camera app still running after its stacks" 'kill -0 $CAMPID'
JNI='12-20 11:23:37.350  1336  1336 D RearCamera-JNI:  release camera'
printf '%s\n%s\n' "$OFF" "$JNI" > "$T/side-emit"
sleep 2.2
check "fast main-thread release skips the stack request" '[ "$(grep -c q "$T/quits")" = 2 ] && [ ! -f "$T/data/cam-off" ]'
printf '%s\n%s\n' "$OFF" "12-20 11:24:37.350  1336  1405 D RearCamera-JNI:  release camera" > "$T/side-emit"
check "worker-thread release still permits the pending app stack" 'wait_for 4 "[ -s $T/usb1/$F/log1/camera-stack-05.txt ]" && [ "$(grep -c q "$T/quits")" = 3 ]'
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

setup holds
cat > "$T/bin/dumpsys" <<'DUMP'
#!/bin/sh
[ "$1" = input ] || exit 1
echo '  FocusedWindow: name=com.hkmc.system.app.rearcamera private'
echo '  FocusedApplication: name=com.google.android.projection.sink private'
echo '  DispatchFrozen: false'
echo '  PendingEvent: KeyEvent(keyCode=private)'
echo '  InboundQueue: 2 entries'
echo '  WaitQueue: <empty>'
echo '  WaitQueue: 1 entry'
echo '  secret private'
DUMP
chmod +x "$T/bin/dumpsys"
mkdir -p "$T/usb1/$F" "$T/fake/168/task/1463" "$T/fake/168/task/999"
echo Binder > "$T/fake/168/task/1463/comm"
echo pipe_read > "$T/fake/168/task/1463/wchan"
echo Worker > "$T/fake/168/task/999/comm"
echo poll > "$T/fake/168/task/999/wchan"
echo '#!/bin/sh
echo "[ 12.34] direct_display_if_start private"
echo "[ 12.35] other"
echo "[ 12.36] direct_display_if_stop"' > "$T/bin/dmesg"
chmod +x "$T/bin/dmesg"
HAL='12-20 11:23:29.690   168  1463 D TCC_RearCamera_HAL: disableMsgType = 4112'
camrun CAM_PROC="$T/fake" CAM_SAMPLE_S=0.3
D=$T/usb1/$F/log1
wait_for 4 "[ -s $T/side.args ] && [ -s $D/logcat-001.txt ]"
sleep 0.5
check "button and input tags enabled" 'grep -q "ModeKeyDispatcher:V.*InputDispatcher:I.*ccncVoiceKey:I" "$T/logcat.args" && grep -q "ccncVoice:I AudioService:D" "$T/side.args"'
cat > "$T/side-emit" <<'LINES'
12-20 11:07:21.420  4526  4526 I ccncVoice: voice blocked: rear camera
12-20 11:07:21.430  4526  4526 I ccncVoice: heard again: private
12-20 11:07:22.260   696   784 I MediaFocusControl: requestAudioFocus dev.ccnc.voice.preview private
12-20 11:07:22.280   696   784 D AudioService: dispatchMediaKeyEvent KeyEvent { keyCode=KEYCODE_MEDIA_PLAY_PAUSE, private }
12-20 11:07:22.300   696   784 D AudioService: abandonAudioFocus dev.ccnc.voice.preview private
LINES
check "voice block and focus timing" 'wait_for 3 "grep -q focus_abandon $T/notes" && grep -q "11:07:22.260 focus_request voice" "$T/notes" && grep -q "voice_camera_block voice" "$T/notes"'
check "only labelled context, no speech or focus details" 'grep -q "toggle other" "$T/notes" && ! grep -q private "$T/notes" && [ "$(grep -c button-context "$T/notes")" = 4 ]'
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do echo "$HAL"; echo "$JNI"; done > "$T/side-emit"
sleep 0.5
echo "$HAL" > "$T/side-emit"
sleep 0.1
echo "$ON" > "$T/side-emit"
sleep 1
check "fast stop and reentry both cancel" '[ -z "$(ls "$D"/camera-hold-* 2>/dev/null)" ]'
echo "$HAL" > "$T/side-emit"
check "slow stop captures both samples" 'wait_for 4 "grep -q sample=2 $D/camera-hold-14.txt"'
check "caller and peer wait channels" 'grep -q "caller tid=1463 name=Binder wait=pipe_read" "$D/camera-hold-14.txt" && grep -q "peer tid=999 name=Worker wait=poll" "$D/camera-hold-14.txt"'
check "only allowlisted kernel markers" 'grep -q direct_display_if_start "$D/camera-hold-14.txt" && grep -q direct_display_if_stop "$D/camera-hold-14.txt" && ! grep -q "private\|other" "$D/camera-hold-14.txt"'
check "input focus and queue without raw titles and keys" 'grep -q "FocusedWindow: camera" "$D/camera-hold-14.txt" && grep -q "FocusedApplication: aa" "$D/camera-hold-14.txt" && grep -q "pending=key" "$D/camera-hold-14.txt" && grep -q "InboundQueue: 2" "$D/camera-hold-14.txt" && ! grep -q private "$D/camera-hold-14.txt"'
stop

# Test the actual side reader, including Android logcat's padding of short tags.
setup prompts
start='12-27 15:14:22.320  1309  1309 I CarPlay_: [ DipoService ] --< StartAudio : NaviSound - DIPOALT'
end='12-27 15:14:29.020  1309  1309 I CarPlay_: [ DipoService ] onAudioStreamStop() audioStream: Alt, mAltSoundStatus = 1'
poll='12-27 15:14:22.400  720  765 I MicomAudioService: getStreamVolume() : vol :'
echo "$start" > "$T/side-old"
cat > "$T/status.1309" <<'STATUS'
pid=1309
name=private
eq_buffers=615
s1=card=0 device=2 dir=out rate=48000 ch=2 fmt=s16 period=512x4 state=open calls=650 idle_s=0
s2=card=0 device=1 dir=in rate=16000 ch=1 fmt=s16 period=256x2 state=open calls=6 idle_s=1
s3=card=0 device=3 dir=out rate=48000 ch=2 fmt=s16 period=512x4 state=closed calls=117 idle_s=2 fps=48001 errs=0 peak_db=-16.5
s4=card=0 device=3 dir=out rate=48000 ch=2 fmt=s16 period=512x4 state=closed calls=112 idle_s=32
s5=card=0 device=3 dir=out rate=48000 ch=2 fmt=s16 period=512x4 state=closed calls=117 idle_s=2 private
STATUS
camrun PROMPT_DIR="$T" PROMPT_WAIT_S=0.1
check "observe CarPlay and volume only on the side reader" 'wait_for 4 "[ -s $T/side.args ]" && grep -q "CarPlay_:I MicomAudioService:I" "$T/side.args" && ! grep -q "MicomAudioService:I" "$T/logcat.args"'
sleep 0.4
{
    echo "$poll 15"
    echo "$start"
    echo "$poll private"
    echo "$end" | sed s/1309/1310/g
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17; do echo "$poll 0"; done
    echo "$end"
} > "$T/events"
mv "$T/events" "$T/side-emit"
check "only matched prompt stops collect recent output counters" 'wait_for 4 "grep -q peak_db=-16.5 $T/notes" && grep -q "cp-prompt 1 15:14:29.020 eq_buffers=615" "$T/notes" && grep -q "s1=card" "$T/notes"'
check "prior volume and three polls, no old, input or private records" 'grep -q "cp-prompt 1 15:14:22.320 start prior=15" "$T/notes" && [ "$(grep -c "read=.* vol=0" "$T/notes")" = 3 ] && ! grep -Eq "private|dir=in|s4=|cp-prompt 2" "$T/notes"'
echo "pid=9999" > "$T/status.1309"
echo "eq_buffers=999" >> "$T/status.1309"
{ echo "$start"; echo "$end"; } > "$T/side-emit"
check "missing matching EQ status is explicit" 'wait_for 4 "grep -q output=unavailable $T/notes" && ! grep -q eq_buffers=999 "$T/notes"'
{ for i in $(seq 1 32); do echo "$start"; echo "$start failed"; done; echo "$end"; echo "$HAL"; } > "$T/events"
mv "$T/events" "$T/side-emit"
check "capture capped at 32 prompts and failed starts never schedule a read" 'wait_for 4 "grep -q \"cp-prompt 32 \" $T/notes" && sleep 0.4 && [ "$(grep -c "start prior=" "$T/notes")" = 32 ] && [ "$(grep -c output=unavailable "$T/notes")" = 1 ]'
stop

# Simulate seconds without slowing the test or racing a real stack writer.
setup writer
check "delayed writer, bounded wait, no overwrite and no writes across eject" '"$MKSH" "$ROOT/test/camera-writer.sh" "$FLAV" "$T"'
finish
