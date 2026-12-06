#!/bin/sh
# Off-car test of the logger under mksh, with a toolbox-only PATH (no printf, head, tail, sed, awk,
# wc, stat, md5sum, basename: the head unit's mksh + KitKat toolbox), stand-ins for logcat, df, md5,
# am, log, getprop and hmgapid, folders as the drives and as the system's storage.
# Each case runs the service on its own; a must-fail control runs a broken copy (the system's
# file deleted before its copy is checked) and expects the no-loss check to catch it.
set -e
cd "$(dirname "$0")"
command -v mksh >/dev/null || { echo "FAIL  needs mksh"; exit 1; }
TOP=$(mktemp -d)
P=
cleanup() {
    [ -n "$P" ] && kill $P 2>/dev/null
    pkill -f "$TOP/" 2>/dev/null || true
    [ -n "$KEEP" ] && echo "kept $TOP" || rm -rf "$TOP"
}
trap cleanup EXIT
fail=0 n=0
check() { n=$((n + 1)); if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; fail=1; fi; }
# wait up to $1 seconds for a condition
wait_for() {
    _i=0
    while [ $_i -lt $(($1 * 10)) ]; do
        eval "$2" && return 0
        sleep 0.1
        _i=$((_i + 1))
    done
    return 1
}

# a fresh case: $T with bin/ (toolbox-only), usb0, usb1, data (HMGAPI_DATA)
setup() {
    T=$TOP/$1
    mkdir -p "$T/bin" "$T/usb0" "$T/usb1" "$T/data"
    # toolbox commands the script uses, from the host; nothing else on PATH
    # (wrappers, not links: the host's coreutils may be one multicall binary)
    for c in cat cp mv rm ls mkdir rmdir sleep date grep sync cmp; do
        echo "#!/bin/sh
exec $(PATH=/usr/bin:/bin command -v $c) \"\$@\"" > "$T/bin/$c.host"
    done
    for c in cat mkdir rmdir sleep date grep sync; do echo "#!/bin/sh
exec $T/bin/$c.host \"\$@\"" > "$T/bin/$c"; done
    H="PATH=/usr/bin:/bin"
    # rm, mv and cp: the toolbox's (cp: CPMODE slow = 0.4 s a file, corrupt = a short copy of logcat-002)
    printf '#!/bin/sh\nexec %s/bin/rm.host "$@"\n' "$T" > "$T/bin/rm"
    printf '#!/bin/sh\nexec %s/bin/mv.host "$@"\n' "$T" > "$T/bin/mv"
    cat > "$T/bin/cp" <<EOF
#!/bin/sh
$H
m=\$(cat "$T/cpmode" 2>/dev/null)
[ "\$m" = slow ] && sleep 0.4
case "\$m:\$1" in
    corrupt:*logcat-002.txt) head -c 100 "\$1" > "\$2"; exit 0 ;;
esac
exec cp "\$1" "\$2"
EOF
    # toolbox cmp (no -s), only while $T/no_cmp is absent; toolbox md5 while $T/no_md5 is absent
    printf '#!/bin/sh\n[ -f %s/no_cmp ] && { echo "cmp: not found" >&2; exit 127; }\nexec %s/bin/cmp.host "$@"\n' "$T" "$T" > "$T/bin/cmp"
    printf '#!/bin/sh\n%s\n[ -f %s/no_md5 ] && { echo "md5: not found" >&2; exit 127; }\nmd5sum "$1"\n' "$H" "$T" > "$T/bin/md5"
    # the car's toolbox ls -l: perms owner group size date time name (no link count)
    printf '#!/bin/sh\n%s\nls -l "$2" | while read -r p n o g s r; do echo "$p $o $g $s $r"; done\n' "$H" > "$T/bin/ls"
    # df: the drives' free space from $T/free_usb, the system's from $T/free_data
    printf '#!/bin/sh\n%s\necho "Filesystem Size Used Free Blksize"\ncase "$1" in *usb*) f=$(cat %s/free_usb) ;; *) f=$(cat %s/free_data) ;; esac\necho "$1 7.5G 1.2G $f 32768"\n' "$H" "$T" "$T" > "$T/bin/df"
    echo 6.3G > "$T/free_usb"
    echo 730.7M > "$T/free_data"
    # logcat: the camera watch's own (-s HMG-API:I DATCService:D) replays $T/cam-old (lines from before it
    # started), then its marker from the log stand-in, then whatever the test puts in $T/cam-emit
    cat > "$T/bin/logcat" <<STUB
#!/bin/sh
$H
case "\$*" in
*"-s HMG-API:I DATCService:D"*)
    echo "\$@" >> $T/cam.args
    [ -f $T/cam-old ] && cat $T/cam-old
    m=\$(grep "camera watch" $T/notes | tail -n 1 | sed 's/^-t HMG-API //')
    echo "11-04 09:00:00.000 1 1 I HMG-API : \$m"
    while :; do
        if [ -f $T/cam-emit ]; then cat $T/cam-emit; rm -f $T/cam-emit; fi
        sleep 0.05
    done ;;
esac
echo "\$@" >> $T/logcat.args
echo \$\$ >> $T/logcat.pids
while :; do echo "11-04 09:00:00.000 1 1 I HMG-API : a line of the log"; echo "11-04 09:00:00.000 1 1 D MicomD  : another line of the log"; sleep 0.02; done
STUB
    # ps and dd: the toolbox's; ps shows $T/campid (a stand-in for the camera app) under the camera's name
    printf '#!/bin/sh\necho "USER PID PPID VSIZE RSS WCHAN PC NAME"\necho "root 1 0 100 10 ffffffff 00000000 S /init"\n[ -s %s/campid ] && echo "u0_a20 $(cat %s/campid) 172 500 50 ffffffff 00000000 S com.hkmc.system.app.rearcamera"\nexit 0\n' "$T" "$T" > "$T/bin/ps"
    printf '#!/bin/sh\nexec %s "$@"\n' "$(PATH=/usr/bin:/bin command -v dd)" > "$T/bin/dd"
    printf '#!/bin/sh\necho "$*" >> %s/toasts\n' "$T" > "$T/bin/am"
    printf '#!/bin/sh\necho "$*" >> %s/notes\n' "$T" > "$T/bin/log"
    printf '#!/bin/sh\necho test\n' > "$T/bin/getprop"
    # hmgapid vehicle ignition: $T/ign, vehicle gear.park: $T/gear ("0", "1", "hang" or missing: no vehicle service)
    printf '#!/bin/sh\n%s\nf=ign; [ "$2" = gear.park ] && f=gear\ni=$(cat %s/$f 2>/dev/null)\n[ "$i" = hang ] && exec %s/bin/sleep 100\n[ -n "$i" ] || { echo "the vehicle service is not running (yet)"; exit 69; }\necho "$2 $i"\n' "$H" "$T" "$T" > "$T/bin/hmgapid"
    chmod +x "$T/bin/"*
    S=$T/drive-log.sh
    while IFS= read -r l; do
        case "$l" in export\ PATH=*) echo "export PATH=$T/bin" ;; *) printf '%s\n' "$l" ;; esac
    done < svc/drive-log.sh > "$S"
}

# start the service ($S) with test timings; extra VAR=value arguments go first
run() {
    env HMGAPI_DATA="$T/data" DRIVES="$T/usb0 $T/usb1" POLL_S=0.2 SEG_BYTES=2000 DATA_SEG_BYTES=3000 DATA_CAP=100000 \
        IGN_EVERY_S=1 QUIET_AFTER_S=1 BACKOFF_S=1 CAM_DELAY_S=0.5 CAM_WAIT_S=0.5 CAM_GAP_S=2 TRACES="$T/traces.txt" "$@" mksh "$S" > "$T/svc.log" 2>&1 &
    P=$!
}
stop() { kill $P 2>/dev/null; wait $P 2>/dev/null || true; pkill -f "$T/bin/" 2>/dev/null || true; P=; }
alive() { kill -0 $P 2>/dev/null; }
logcats() { n=0; for p in $(cat "$T/logcat.pids" 2>/dev/null); do kill -0 "$p" 2>/dev/null && n=$((n + 1)); done; echo $n; }
pending_bytes() { t=0; for f in "$T"/data/pending/b*/logcat-*.txt; do [ -f "$f" ] && t=$((t + $(stat -c %s "$f"))); done; echo $t; }
# a log from an earlier start on the system: 3 files of known bytes, a copy kept in $T/orig
seed() {
    mkdir -p "$T/data/pending/$1" "$T/orig/$1"
    echo "date then uptime 1 1" > "$T/data/pending/$1/info.txt"
    echo "oldboot-$1" > "$T/data/pending/$1/id"
    for s in 001 002 003; do
        i=0; while [ $i -lt 40 ]; do echo "$1 $s line $i of an earlier start's log"; i=$((i + 1)); done > "$T/data/pending/$1/logcat-$s.txt"
        cp "$T/data/pending/$1/logcat-$s.txt" "$T/orig/$1/"
    done
}
# no loss: each seeded file is on the system unchanged, or on a drive (or a pulled one) unchanged
no_loss() {
    for o in "$T"/orig/*/logcat-*.txt; do
        b=${o#$T/orig/}; f=${b##*/}; k=${b%%/*}
        if cmp -s "$o" "$T/data/pending/$k/$f"; then continue; fi
        found=
        for d in "$T"/usb1/creta-drive-logs/log* "$T"/pulled/log*; do
            [ -f "$d/$f" ] && grep -q "^id oldboot-$k\$" "$d/FROM-SYSTEM.txt" 2>/dev/null && cmp -s "$o" "$d/$f" && found=1
        done
        [ -n "$found" ] || { echo "      lost: $b"; return 1; }
    done
}

# --- the shell the unit has ---
setup shell
MKSH=$(command -v mksh)
check "toolbox-only PATH: no printf, head, tail, sed, awk, wc, stat, md5sum, basename" \
    '! PATH=$T/bin "$MKSH" -c "command -v printf || command -v head || command -v tail || command -v sed || command -v awk || command -v wc || command -v stat || command -v md5sum || command -v basename" >/dev/null'
check "the script calls no command the unit lacks" '! grep -n -E "(^|[|;&({]|\\\$\\()[[:space:]]*(printf|head|tail|sed|awk|wc|stat|md5sum|basename|expr|tr|cut|find|xargs)([[:space:]]|$)|mv -f" svc/drive-log.sh'

# --- a drive with the folder: as before ---
setup drive
run
sleep 0.6
check "no folder on any drive: nothing on the drives" '[ -z "$(ls "$T/usb0")" ] && [ -z "$(ls "$T/usb1")" ]'
check "no folder: logging on the system instead" 'wait_for 3 "[ -s \"$T/data/pending/b0001/logcat-001.txt\" ]"'
mkdir "$T/usb1/creta-drive-logs"
check "folder: a log on the drive" 'wait_for 3 "[ -s \"$T/usb1/creta-drive-logs/log2/logcat-001.txt\" ]"'
check "drive without the folder untouched" '[ -z "$(ls "$T/usb0")" ]'
check "logcat to its own numbered files, no logcat rotation" '! grep -q -- "-f\|-r \|-n " "$T/logcat.args" && grep -q "MicomD:D" "$T/logcat.args" && grep -q "\*:S" "$T/logcat.args"'
check "a new file every SEG_BYTES" 'wait_for 4 "[ -s \"$T/usb1/creta-drive-logs/log2/logcat-002.txt\" ]"'
check "one logcat running" '[ "$(logcats)" = 1 ]'
check "said so" 'grep -q "Drive log running" "$T/toasts"'
check "EV live data tag recorded" 'grep -q "EvLiveData:V" "$T/logcat.args"'
check "tags of finished investigations gone" '! grep -q "MicomAudioService:D\|EngineSound:\|EngineSound.service" "$T/logcat.args"'
check "1.1.3: the rear camera's tags, SplitScreen/ModeManagerService/MicomAudioService at info" 'grep -q "AvmMode:D RearCamera-JNI:D TCC_RearCamera_HAL:D TCC_OMX_DEC:D SplitScreen:I ModeManagerService:I MicomAudioService:I" "$T/logcat.args"'
check "1.1.3: no chatty debug SplitScreen/ModeManagerService" '! grep -q "SplitScreen:[DV]\|ModeManagerService:[DV]" "$T/logcat.args"'
check "1.1.2: ccNC 2.0.3, start-up screen, EQ and Engine Sound underrun tags" 'grep -q "ccncSctl:V.*ccncStartup:V.*ConsentScreen:V.*EQEngineApp:I.*EQECPW:I.*EngineSound.audio:I" "$T/logcat.args"'
check "1.1.1: the Bluetooth manager, GC, frames, process and USM tags" 'grep -q "BTCMService:I" "$T/logcat.args" && grep -q "dalvikvm:D" "$T/logcat.args" && grep -q "Choreographer:I" "$T/logcat.args" && grep -q "ActivityManager:I" "$T/logcat.args" && ! grep -q "ActivityManager:W" "$T/logcat.args" && grep -q "USMService:V" "$T/logcat.args"'
check "1.1.1: ccNC's tags" '_ok=1; for t in ccncClimate ccncCal ccncBcm ccncUsm ccNCHome ccncSetup ccncVeh ccncEv ccncSplit ccncVol; do grep -q "$t:V" "$T/logcat.args" || _ok=0; done; [ $_ok = 1 ]'
check "everything else still silent, last" 'grep -q "MicomAudioService:I \*:S\$" "$T/logcat.args"'
rm -rf "$T/usb1/creta-drive-logs/log2"
check "log folder deleted: a new log" 'wait_for 4 "[ -s \"$T/usb1/creta-drive-logs/log2/logcat-001.txt\" ] || [ -s \"$T/usb1/creta-drive-logs/log3/logcat-001.txt\" ]"'
echo 50M > "$T/free_usb"
check "drive nearly full: the drive log stops and says so" 'wait_for 3 "grep -q \"nearly full, logging on the system\" \"$T/toasts\""'
nlogs=$(ls "$T/usb1/creta-drive-logs" | grep -c log)
check "drive nearly full: logging on the system" 'wait_for 3 "[ -d \"$T/data/pending/b0002\" ] || [ -d \"$T/data/pending/b0001\" ]" && wait_for 3 "[ \$(logcats) = 1 ]"'
sleep 1
check "drive nearly full: no new log on it" '[ "$(ls "$T/usb1/creta-drive-logs" | grep -c log)" = "$nlogs" ]'
check "service still running" 'alive'
stop

# --- no drive: the system's log stays under its cap ---
setup cap
run DATA_CAP=12000
sleep 4
check "no drive: nothing on the drives" '[ -z "$(ls "$T/usb0")" ] && [ -z "$(ls "$T/usb1")" ]'
check "no drive: files on the system" '[ "$(ls "$T/data/pending/b0001" | grep -c logcat-)" -ge 2 ]'
check "the system's log under its cap (12000 + one poll)" '[ "$(pending_bytes)" -le 16000 ]'
check "oldest file deleted first" '[ ! -f "$T/data/pending/b0001/logcat-001.txt" ] && grep -q "cap: deleted b0001/logcat-001.txt" "$T/data/pending/b0001/info.txt"'
check "one logcat running" '[ "$(logcats)" = 1 ]'
check "the system's folder is root-only" '[ "$(stat -c %a "$T/data/pending/b0001")" = 700 ]'
stop

# --- a drive comes: the system's logs move, checked, then deleted (md5) ---
setup plug
seed b0001
run
check "no drive: a new log on the system next to the earlier one" 'wait_for 3 "[ -s \"$T/data/pending/b0002/logcat-001.txt\" ]"'
mkdir "$T/usb1/creta-drive-logs"
check "plug: the system's logs moved (log1 earlier start, log2 this one), live log3" 'wait_for 5 "[ ! -d \"$T/data/pending/b0001\" ] && [ ! -d \"$T/data/pending/b0002\" ]" && [ -s "$T/usb1/creta-drive-logs/log3/logcat-001.txt" ]'
check "plug: the earlier start's files on the drive, the same bytes" 'no_loss'
check "plug: marked as from the system, each file checked by md5" 'grep -q "^Written on the head unit" "$T/usb1/creta-drive-logs/log1/FROM-SYSTEM.txt" && [ "$(grep -c "md5" "$T/usb1/creta-drive-logs/log1/FROM-SYSTEM.txt")" = 3 ] && grep -q "^complete" "$T/usb1/creta-drive-logs/log2/FROM-SYSTEM.txt"'
check "plug: info.txt says log N from the system" 'grep -q "^log 1 from the system" "$T/usb1/creta-drive-logs/log1/info.txt" && grep -q "^log 2 from the system" "$T/usb1/creta-drive-logs/log2/info.txt"'
V_MOD=$(sed -n 's/.*"version": "\(.*\)".*/\1/p' mod.json)
check "info.txt and FROM-SYSTEM.txt name this version (mod.json)" 'grep -q "drive-log-creta $V_MOD" "$T/usb1/creta-drive-logs/log3/info.txt" && grep -q "drive-log-creta $V_MOD" "$T/usb1/creta-drive-logs/log1/FROM-SYSTEM.txt"'
check "plug: the system is clean" '[ -z "$(ls "$T/data/pending")" ]'
check "plug: said so" 'grep -q "2 log(s) moved from the system" "$T/toasts"'
check "plug: one logcat, on the drive" '[ "$(logcats)" = 1 ]'
stop

# --- the same without md5: byte compare ---
setup cmp
touch "$T/no_md5"
seed b0001
mkdir "$T/usb1/creta-drive-logs"
run
check "no md5: moved, checked byte for byte" 'wait_for 5 "[ ! -d \"$T/data/pending/b0001\" ]" && [ "$(grep -c "byte for byte" "$T/usb1/creta-drive-logs/log1/FROM-SYSTEM.txt")" = 3 ] && no_loss'
stop

# --- no md5 and no cmp: nothing can be checked, so nothing is deleted ---
setup nocheck
touch "$T/no_md5" "$T/no_cmp"
seed b0001
mkdir "$T/usb1/creta-drive-logs"
run
check "no way to check: the system keeps its files" 'wait_for 4 "[ \"\$(grep -c \"NOT moved\" \"$T/usb1/creta-drive-logs/log1/FROM-SYSTEM.txt\" 2>/dev/null)\" = 3 ]" && [ -f "$T/data/pending/b0001/logcat-001.txt" ] && no_loss && ! grep -q "moved from the system" "$T/toasts" 2>/dev/null'
stop

# --- a bad copy: kept on the system; and the must-fail control ---
setup corrupt
echo corrupt > "$T/cpmode"
seed b0001
mkdir "$T/usb1/creta-drive-logs"
run
check "bad copy: the others moved, the bad one kept on the system" 'wait_for 5 "grep -q \"NOT moved logcat-002\" \"$T/usb1/creta-drive-logs/log1/FROM-SYSTEM.txt\" 2>/dev/null" && [ ! -f "$T/data/pending/b0001/logcat-001.txt" ] && [ -f "$T/data/pending/b0001/logcat-002.txt" ] && no_loss'
check "bad copy: no 'moved' toast" '! grep -q "moved from the system" "$T/toasts" 2>/dev/null'
stop
setup control
echo corrupt > "$T/cpmode"
seed b0001
mkdir "$T/usb1/creta-drive-logs"
# the broken copy: the system's file deleted right after cp, before the check
grep -q '^                cp "$_mf" "$_mt" 2>/dev/null$' "$S" || { echo "FAIL  control: the cp line moved"; fail=1; }
while IFS= read -r l; do
    case "$l" in '                cp "$_mf" "$_mt" 2>/dev/null') printf '%s\n' "$l" '                rm "$_mf"' ;; *) printf '%s\n' "$l" ;; esac
done < "$S" > "$S.mut" && mv "$S.mut" "$S"
run
wait_for 5 "grep -q 'NOT moved logcat-002' '$T/usb1/creta-drive-logs/log1/FROM-SYSTEM.txt' 2>/dev/null" || true
check "must-fail control: deleting before the check loses a file, and the no-loss check sees it" '! no_loss >/dev/null'
stop

# --- the drive pulled mid-log, and mid-move ---
setup pull
mkdir "$T/usb1/creta-drive-logs"
run
check "drive log running" 'wait_for 3 "[ -s \"$T/usb1/creta-drive-logs/log1/logcat-001.txt\" ]"'
mv "$T/usb1/creta-drive-logs" "$T/pulled"
check "pulled mid-log: logging on the system" 'wait_for 4 "[ -s \"$T/data/pending/b0001/logcat-001.txt\" ]"'
check "pulled mid-log: one logcat, service running" 'wait_for 3 "[ \$(logcats) = 1 ]" && alive'
check "pulled mid-log: said so in the log" 'grep -q "the drive went away" "$T/notes"'
stop
setup pullmove
echo slow > "$T/cpmode"
seed b0001
seed b0002
run
sleep 0.5
mkdir "$T/usb1/creta-drive-logs"
wait_for 4 "grep -q '^moved' '$T/usb1/creta-drive-logs/log1/FROM-SYSTEM.txt' 2>/dev/null" || true
mv "$T/usb1/creta-drive-logs" "$T/pulled"
check "pulled mid-move: nothing lost" 'sleep 1; no_loss'
check "pulled mid-move: some moved, the rest still on the system" '[ -f "$T/pulled/log1/logcat-001.txt" ] && [ -d "$T/data/pending/b0002" ]'
check "pulled mid-move: logging on the system, one logcat" 'wait_for 4 "[ \$(logcats) = 1 ]" && [ -n "$(ls "$T/data/pending" | grep -v "^b000[12]$")" ] && alive'
mv "$T/pulled" "$T/usb1/creta-drive-logs"
rm -rf "$T/pulled"
check "plugged again: the move carries on into the same folders" 'wait_for 10 "[ -z \"\$(ls $T/data/pending)\" ]" && no_loss && [ "$(grep -l "^id oldboot-b0001" "$T"/usb1/creta-drive-logs/log*/FROM-SYSTEM.txt | wc -l)" = 1 ]'
stop

# --- the system low on space ---
setup low
echo 250M > "$T/free_data"
run
sleep 1.5
check "system low, no drive: nothing written, said so once" '[ -z "$(ls "$T/data/pending" 2>/dev/null)" ] && [ ! -f "$T/logcat.args" ] && [ "$(grep -c "not logging" "$T/notes")" = 1 ] && alive'
echo 730.7M > "$T/free_data"
check "room again: logging on the system" 'wait_for 3 "[ -s \"$T/data/pending/b0001/logcat-001.txt\" ]"'
echo 290M > "$T/free_data"
check "low while logging: stops" 'wait_for 3 "[ \$(logcats) = 0 ]" && grep -q "logging stopped" "$T/notes" && alive'
mkdir "$T/usb1/creta-drive-logs"
check "low system, drive comes: logs on the drive, the system's log moved" 'wait_for 5 "[ -z \"\$(ls $T/data/pending)\" ]" && [ -s "$T/usb1/creta-drive-logs/log2/logcat-001.txt" ]'
stop

# --- 1.1.7: quiet in P, only when logging on the system ---
setup parkquiet
echo 1 > "$T/ign"
echo 1 > "$T/gear"
run GEAR_EVERY_S=1
check "1.1.7: no drive, READY, in P for QUIET_AFTER_S: no cluster tags" 'wait_for 8 "grep -q \"quiet: in P, logging on the system\" \"$T/notes\"" && wait_for 4 "tail -n 1 \"$T/logcat.args\" | grep -v -q MicomD"'
check "1.1.7: the reason in the system log's info.txt" 'grep -q "^quiet from file.*in P, logging on the system" "$T"/data/pending/b0001/info.txt'
echo 0 > "$T/gear"
check "1.1.7: out of P: everything again" 'wait_for 8 "tail -n 1 \"$T/logcat.args\" | grep -q MicomD:D"'
stop
setup parkdrive
mkdir "$T/usb1/creta-drive-logs"
echo 1 > "$T/ign"
echo 1 > "$T/gear"
run GEAR_EVERY_S=1
sleep 4
check "1.1.7: with a drive, READY and in P: everything logged" 'grep -q MicomD:D "$T/logcat.args" && ! grep -q "quiet:" "$T/notes" && tail -n 1 "$T/logcat.args" | grep -q MicomD:D'
stop

# --- quiet with the ignition off ---
setup quiet
mkdir "$T/usb1/creta-drive-logs"
echo 1 > "$T/ign"
run
check "ignition on: everything" 'wait_for 3 "[ -f \"$T/logcat.args\" ]" && grep -q MicomD:D "$T/logcat.args"'
echo 0 > "$T/ign"
check "ignition off for QUIET_AFTER_S: no cluster tags" 'wait_for 6 "grep -v MicomD \"$T/logcat.args\" | grep -q HMG-API:V" && [ "$(logcats)" = 1 ]'
last=$(tail -n 1 "$T/logcat.args")
check "quiet: no cluster tags, the others kept" '! echo "$last" | grep -q "MicomD\|ClusterService\|NavigationCluster\|NAVDUMP" && echo "$last" | grep -q "HMG-API:V.*DATCService:D.*CarPlayEV:V.*BTCMService:I.*ccncVol:V.*EQEngineApp:I.*EngineSound.audio:I.*AvmMode:D.*MicomAudioService:I \*:S"'
check "quiet noted in info.txt and the log" 'grep -q "^quiet from file" "$T/usb1/creta-drive-logs/log1/info.txt" && grep -q "quiet: the ignition is off" "$T/notes"'
check "1.1.5: the new mods' tags kept" 'echo "$last" | grep -q "RoadLearn:V.*BatteryWatchdog:V ButtonMapper:V"'
check "1.1.6: N ASS tags kept while quiet" 'echo "$last" | grep -q "EngineSound.veh:I ASD_CRETA:I ASD_RUNTIME:I ASD_WAKE:I ASD_PACK_VERIFY:I"'
echo 1 > "$T/ign"
check "ignition on again: everything" 'wait_for 6 "[ \$(grep -c MicomD \"$T/logcat.args\") -ge 2 ]"'
check "1.1.5: hv.ready asked, each value noted" 'wait_for 3 "grep -q \"hv.ready: 1\" \"$T/notes\"" && grep -q "hv.ready: 0" "$T/notes"'
echo hang > "$T/ign"
sleep 3
check "no answer from the reading: still logging everything, one logcat" '[ "$(logcats)" = 1 ] && alive && tail -n 1 "$T/logcat.args" | grep -q MicomD'
rm -f "$T/ign"
stop

# --- 1.1.4: the gear.park reading, noted at a log's start and when it changes ---
setup gear
mkdir "$T/usb1/creta-drive-logs"
echo 1 > "$T/ign"
gn() { grep -c "drive-log-creta\] gear.park$1\$" "$T/notes" 2>/dev/null || true; }
check "every reading the script asks hmgapid for is declared in mod.json" '(for r in $(grep -o "hmgapid vehicle [a-z0-9._]*" svc/drive-log.sh | while read -r a b c; do echo "$c"; done); do grep -q "\"$r\"" mod.json || { echo "      undeclared: $r"; exit 1; }; done)'
run GEAR_EVERY_S=1
check "gear: no vehicle service yet: noted as no reading" 'wait_for 4 "[ \$(gn \": no reading (the vehicle service is not running (yet))\") = 1 ]"'
echo 1 > "$T/gear"
check "gear: in P: noted once" 'wait_for 4 "[ \$(gn \" 1\") = 1 ]" && sleep 1.5 && [ "$(gn " 1")" = 1 ]'
echo 0 > "$T/gear"
check "gear: out of P: noted" 'wait_for 4 "[ \$(gn \" 0\") = 1 ]"'
echo - > "$T/gear"
check "gear: the car didn't answer: noted as -" 'wait_for 4 "[ \$(gn \" -\") = 1 ]"'
echo hang > "$T/gear"
check "gear: no answer from hmgapid: noted, ignition still read, one logcat, logging everything" 'wait_for 6 "[ \$(gn \": no answer\") = 1 ]" && [ "$(logcats)" = 1 ] && alive && tail -n 1 "$T/logcat.args" | grep -q MicomD'
echo 1 > "$T/gear"
check "gear: back in P after no answer: noted again" 'wait_for 4 "[ \$(gn \" 1\") = 2 ]"'
kill $(cat "$T/logcat.pids") 2>/dev/null || true
check "gear: a new log (logcat started again): the reading noted again" 'wait_for 6 "[ \$(gn \" 1\") = 3 ]"'
stop

# --- 1.1.3: the rear camera app's stacks after the camera goes off ---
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
    CAMPID=$!; echo $CAMPID > "$T/campid"
}
setup camera
mkdir "$T/usb1/creta-drive-logs"
echo "$OFF" > "$T/cam-old"
camapp
run
check "camera: the watch has its own logcat, the log still one" 'wait_for 3 "[ -s \"$T/cam.args\" ]" && grep -q -- "-s HMG-API:I DATCService:D" "$T/cam.args" && wait_for 3 "[ \"\$(logcats)\" = 1 ]"'
sleep 1.5
check "camera: a camera-off from before the watch started: nothing asked" '[ ! -f "$T/quits" ] && [ -z "$(ls "$T"/usb1/creta-drive-logs/log*/camera-stack-* 2>/dev/null)" ]'
pkill -f "$T/bin/logcat -v threadtime -s HMG-API" 2>/dev/null
check "camera: its logcat ended mid-log, started again, older lines replayed: nothing asked" 'wait_for 5 "[ \$(grep -c . \"$T/cam.args\") -ge 2 ]" && sleep 1.5 && [ ! -f "$T/quits" ]'
echo "$OFF" > "$T/cam-emit"
check "camera off: the app asked for its stacks once" 'wait_for 4 "[ -f \"$T/quits\" ]" && [ "$(grep -c q "$T/quits")" = 1 ]'
check "camera off: what it added copied to the log folder, the older dump not" 'wait_for 4 "grep -q Camera.release $T/usb1/creta-drive-logs/log1/camera-stack-01.txt" && grep -q "^rear camera off at 11-04 09:10:00.000" "$T/usb1/creta-drive-logs/log1/camera-stack-01.txt" && ! grep -q "earlier ANR" "$T/usb1/creta-drive-logs/log1/camera-stack-01.txt"'
check "camera off: noted in the log" 'grep -q "camera stack 01: .* bytes" "$T/notes"'
sleep 2.2
printf '%s\n%s\n' "$OFF" "$ON" > "$T/cam-emit"
sleep 2
check "camera on again within CAM_DELAY_S: not asked" '[ "$(grep -c q "$T/quits")" = 1 ] && grep -q "camera stack 02: the camera is on again, not asked" "$T/notes"'
sleep 2.2
printf '%s\n' "$OFF" > "$T/cam-emit"; sleep 0.3; printf '%s\n' "$OFF" > "$T/cam-emit"
sleep 3
check "two camera-offs within CAM_GAP_S: asked once" '[ "$(grep -c q "$T/quits")" = 2 ] && [ -f "$T/usb1/creta-drive-logs/log1/camera-stack-03.txt" ] && [ ! -f "$T/usb1/creta-drive-logs/log1/camera-stack-04.txt" ]'
check "camera app still running after its stacks" 'kill -0 $CAMPID'
stop; kill $CAMPID 2>/dev/null

setup camera-nodrive
camapp
run
check "camera, no drive: the watch runs" 'wait_for 3 "[ -s \"$T/cam.args\" ]" && wait_for 3 "[ -s \"$T/data/pending/b0001/logcat-001.txt\" ]"'
sleep 0.5
echo "$OFF" > "$T/cam-emit"
sleep 2
check "camera, logging on the system only: nothing asked" '[ ! -f "$T/quits" ]'
stop; kill $CAMPID 2>/dev/null

setup camera-max
mkdir "$T/usb1/creta-drive-logs"
camapp
run CAM_GAP_S=0 CAM_MAX=2
wait_for 3 "[ -s \"$T/cam.args\" ]"; sleep 0.5
for i in 1 2 3; do echo "$OFF" > "$T/cam-emit"; sleep 1.2; done
sleep 1.5
check "camera: at most CAM_MAX a start" '[ "$(grep -c q "$T/quits")" = 2 ]'
stop; kill $CAMPID 2>/dev/null

echo "$n checks"
[ $fail = 0 ]
