#!/bin/sh
# Off-car tests of the engine (svc/drive-log.sh) under mksh, run with the fixture flavour
# (test/flavour-fixture.sh), and checks of every flavour in the repository (this mod's and the
# examples'). Each case runs the service on its own; a must-fail control runs a broken copy (the
# system's file deleted before its copy is checked) and expects the no-loss check to catch it.
cd "$(dirname "$0")"
ROOT=$(cd .. && pwd)
ENGINE=$PWD/svc/drive-log.sh FLAV=$ROOT/test/flavour-fixture.sh MODJSON=$PWD/mod.json
. "$ROOT/test/lib.sh"

# --- the shell the unit has ---
check "manual export integration" 'sh "$ROOT/test/manual.sh"'
check "logger status integration" 'sh "$ROOT/test/status.sh"'
check "cooperative eject integration" 'sh "$ROOT/test/eject.sh"'
setup shell
MKSH=$(command -v mksh)
check "toolbox-only PATH: no printf, head, tail, sed, awk, wc, stat, md5sum, basename" \
    '! PATH=$T/bin "$MKSH" -c "command -v printf || command -v head || command -v tail || command -v sed || command -v awk || command -v wc || command -v stat || command -v md5sum || command -v basename" >/dev/null'
check "the engine calls no command the unit lacks" 'unit_commands_ok "$ENGINE"'

# Exercise the production search order, with both mount roots under the fixture.
setup aliases
sed "s@/storage/usb@$T/storage/usb@g;s@/mnt/media_rw/usb@$T/media_rw/usb@g" "$S" > "$S.new"
mv "$S.new" "$S"
mkdir -p "$T/storage/usb0/$F-idle" "$T/media_rw/usb0/$F-idle"
run DRIVES=
check "dual mounts prefer storage" 'wait_for 4 "test -s $T/storage/usb0/$F-idle/log1/logcat-001.txt"'
check "no duplicate writer on media_rw" '[ -z "$(ls "$T/media_rw/usb0/$F-idle")" ]'
stop
setup media
sed "s@/storage/usb@$T/storage/usb@g;s@/mnt/media_rw/usb@$T/media_rw/usb@g" "$S" > "$S.new"
mv "$S.new" "$S"
mkdir -p "$T/media_rw/usb1/$F-idle" "$T/p/self" "$T/sys/dev/block/8:1"
echo "12 1 8:1 / /mnt/media_rw/usb1 rw - vfat /dev/block/vold/8:1 rw" > "$T/p/self/mountinfo"
echo "10 0 10 0 1 0 20 0 0 0 0" > "$T/sys/dev/block/8:1/stat"
echo "0.0 0" > "$T/p/uptime"
run DRIVES= USB_PROC="$T/p" USB_SYS="$T/sys" USB_IDLE_S=180 SEG_BYTES=200000 DATA_SEG_BYTES=200000
check "raw mount: internal log begins" 'wait_for 4 "test -s $T/data/pending/b0001/logcat-001.txt"'
for now in 20 40 60 80 100 120 140 160 179; do
    echo "$now.0 0" > "$T/p/next"; mv "$T/p/next" "$T/p/uptime"; sleep 0.6
done
check "raw mount: no early USB writes" '[ -z "$(ls "$T/media_rw/usb1/$F-idle")" ]'
echo "180.0 0" > "$T/p/next"; mv "$T/p/next" "$T/p/uptime"
check "raw mount: idle then verified backfill" 'wait_for 5 "test -s $T/media_rw/usb1/$F-idle/log1/logcat-001.txt && test ! -e $T/data/pending/b0001/logcat-001.txt"'
check "raw mount: live log too" 'wait_for 3 "test -s $T/media_rw/usb1/$F-idle/log2/logcat-001.txt"'
stop

# --- a drive with the folder: as before ---
setup drive
run
sleep 0.6
check "no folder on any drive: nothing on the drives" '[ -z "$(ls "$T/usb0")" ] && [ -z "$(ls "$T/usb1")" ]'
check "no folder: logging on the system instead" 'wait_for 3 "[ -s \"$T/data/pending/b0001/logcat-001.txt\" ]"'
mkdir "$T/usb1/$F"
check "folder: a log on the drive" 'wait_for 3 "[ -s \"$T/usb1/$F/log2/logcat-001.txt\" ]"'
check "drive without the folder untouched" '[ -z "$(ls "$T/usb0")" ]'
check "logcat to its own numbered files, no logcat rotation" '! grep -q -- "-f\|-r \|-n " "$T/logcat.args" && grep -q "MicomD:D" "$T/logcat.args" && grep -q "\*:S" "$T/logcat.args"'
check "a new file every SEG_BYTES" 'wait_for 4 "[ -s \"$T/usb1/$F/log2/logcat-002.txt\" ]"'
check "one logcat running" '[ "$(logcats)" = 1 ]'
check "said so" 'grep -q "Drive log running" "$T/toasts"'
check "the flavour's tags, everything else silent" 'grep -q "^-v threadtime HMG-API:V MicomD:D Kept:I \*:S\$" "$T/logcat.args"'
rm -rf "$T/usb1/$F/log2"
check "log folder deleted: a new log" 'wait_for 4 "[ -s \"$T/usb1/$F/log2/logcat-001.txt\" ] || [ -s \"$T/usb1/$F/log3/logcat-001.txt\" ]"'
echo 50M > "$T/free_usb"
check "drive nearly full: the drive log stops and says so" 'wait_for 3 "grep -q \"nearly full, logging on the system\" \"$T/toasts\""'
nlogs=$(ls "$T/usb1/$F" | grep -c log)
check "drive nearly full: logging on the system" 'wait_for 3 "[ -d \"$T/data/pending/b0002\" ] || [ -d \"$T/data/pending/b0001\" ]" && wait_for 3 "[ \$(logcats) = 1 ]"'
sleep 1
check "drive nearly full: no new log on it" '[ "$(ls "$T/usb1/$F" | grep -c log)" = "$nlogs" ]'
check "files rolling over every few polls: no false 'came back'" '! grep -q "came back" "$T/notes"'
check "service still running" 'alive'
stop

# A mount can recover without ever disappearing between two polls.
setup retry
mkdir -p "$T/usb1/$F"
touch "$T/usb1/$F/log1"
run BACKOFF_S=3
check "write failure recorded on internal storage" 'wait_for 3 "grep -q \"write failed\" \"$T/data/pending/b0001/info.txt\" 2>/dev/null"'
check "never overwrite the obstruction" '[ -f "$T/usb1/$F/log1" ]'
rm -f "$T/usb1/$F/log1"
check "retry on same mount without a replug" 'wait_for 8 "grep -q \"accepts writes again\" \"$T/notes\" && test -s \"$T/data/log-folder\""'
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
mkdir "$T/usb1/$F"
check "plug: the system's logs moved (log1 earlier start, log2 this one), live log3" 'wait_for 5 "[ ! -d \"$T/data/pending/b0001\" ] && [ ! -d \"$T/data/pending/b0002\" ]" && [ -s "$T/usb1/$F/log3/logcat-001.txt" ]'
check "plug: the earlier start's files on the drive, the same bytes" 'no_loss'
check "plug: marked as from the system, each file checked by md5" 'grep -q "^Written on the head unit" "$T/usb1/$F/log1/FROM-SYSTEM.txt" && [ "$(grep -c "md5" "$T/usb1/$F/log1/FROM-SYSTEM.txt")" = 3 ] && grep -q "^complete" "$T/usb1/$F/log2/FROM-SYSTEM.txt"'
check "plug: info.txt says log N from the system" 'grep -q "^log 1 from the system" "$T/usb1/$F/log1/info.txt" && grep -q "^log 2 from the system" "$T/usb1/$F/log2/info.txt"'
V_ENGINE=$(sed -n 's/^ENGINE_VERSION=//p' "$ENGINE")
check "info.txt and FROM-SYSTEM.txt name the mod, the flavour's version and the engine's" 'grep -q "^$ID 0.0.0-test (drive-log engine $V_ENGINE)\$" "$T/usb1/$F/log3/info.txt" && grep -q "$ID 0.0.0-test" "$T/usb1/$F/log1/FROM-SYSTEM.txt"'
check "plug: the system is clean" '[ -z "$(ls "$T/data/pending")" ]'
check "plug: said so" 'grep -q "2 log(s) moved from the system" "$T/toasts"'
check "plug: one logcat, on the drive" '[ "$(logcats)" = 1 ]'
stop

# Internal flushes are not tied to every poll. Check actual copy order, not numbering.
setup latest
seed b0001
cat > "$T/bin/sync" <<EOF
#!/bin/sh
echo flush >> "$T/flushes"
EOF
mv "$T/bin/cp" "$T/bin/realcp"
cat > "$T/bin/cp" <<EOF
#!/bin/sh
echo "\$1" >> "$T/order"
exec "$T/bin/realcp" "\$@"
EOF
chmod +x "$T/bin/cp"
run
sleep 1.2
check "buffering: no global flush on each poll" 'alive && [ "$(wc -l < "$T/flushes")" = 1 ]'
mkdir "$T/usb1/$F"
check "most recent session first, earlier data preserved" 'wait_for 6 "[ ! -d $T/data/pending/b0001 ]" && head -1 "$T/order" | grep -q b0002/logcat-001.txt && no_loss'
stop

# --- the same without md5: byte compare ---
setup cmp
touch "$T/no_md5"
seed b0001
mkdir "$T/usb1/$F"
run
check "no md5: moved, checked byte for byte" 'wait_for 5 "[ ! -d \"$T/data/pending/b0001\" ]" && [ "$(grep -c "byte for byte" "$T/usb1/$F/log1/FROM-SYSTEM.txt")" = 3 ] && no_loss'
stop

# --- no md5 and no cmp: nothing can be checked, so nothing is deleted ---
setup nocheck
touch "$T/no_md5" "$T/no_cmp"
seed b0001
mkdir "$T/usb1/$F"
run
check "no way to check: the system keeps its files" 'wait_for 4 "[ \"\$(grep -c \"NOT moved\" \"$T/usb1/$F/log1/FROM-SYSTEM.txt\" 2>/dev/null)\" = 3 ]" && [ -f "$T/data/pending/b0001/logcat-001.txt" ] && no_loss && ! grep -q "moved from the system" "$T/toasts" 2>/dev/null'
stop

setup parking
mkdir "$T/usb0/$F-idle"
seed b0001
echo slow > "$T/cpmode"
run COPY_IN_PARK=1 DRIVE_STATUS=1 SEG_BYTES=1000000
check "missing gear holds backlog but keeps live capture" 'wait_for 5 "grep -q PARK_WAIT $T/svc.log" && [ -s "$T/data/log-folder" ] && no_loss'
echo 0 > "$T/gear"
sleep .6
check "out of Park leaves all three files internally" '[ "$(ls "$T"/data/pending/b0001/logcat-*.txt | wc -l)" = 3 ] && no_loss'
echo 1 > "$T/gear"
check "Park starts a transfer" 'wait_for 5 "grep -q resuming $T/notes"'
echo 0 > "$T/gear"
check "leaving Park completes one file then pauses" 'wait_for 5 "[ -f $T/data/copy-park ] && [ ! -f $T/data/pending/b0001/logcat-001.txt ]" && [ -f "$T/data/pending/b0001/logcat-002.txt" ] && no_loss'
echo 1 > "$T/gear"
check "return to Park drains the queue with measured sync" 'wait_for 5 "[ ! -d $T/data/pending/b0001 ]" && grep -q "sync backlog uptime" "$T/notes" && no_loss'
stop

# --- a bad copy: kept on the system; and the must-fail control ---
setup corrupt
echo corrupt > "$T/cpmode"
seed b0001
mkdir "$T/usb1/$F"
run COPY_RETRY_S=2 SEG_BYTES=200000
check "bad copy: the others moved, the bad one kept on the system" 'wait_for 5 "grep -q \"NOT moved logcat-002\" \"$T/usb1/$F/log1/FROM-SYSTEM.txt\" 2>/dev/null" && [ ! -f "$T/data/pending/b0001/logcat-001.txt" ] && [ -f "$T/data/pending/b0001/logcat-002.txt" ] && no_loss'
check "bad copy: no 'moved' toast" '! grep -q "moved from the system" "$T/toasts" 2>/dev/null'
check "failed copy schedules a retry, no premature removal" 'wait_for 4 "grep -q retrying.*2 $T/notes" && no_loss'
rm "$T/cpmode"
check "retry without unplugging, same receipt, all originals recovered" 'wait_for 6 "test ! -d $T/data/pending/b0001" && no_loss && [ "$(grep -c "^moved logcat-" "$T/usb1/$F/log1/FROM-SYSTEM.txt")" = 3 ]'
check "live logger uninterrupted, no duplicate log session" '[ "$(wc -l < "$T/logcat.pids")" = 1 ] && [ -s "$T/usb1/$F/log2/logcat-001.txt" ] && [ ! -d "$T/usb1/$F/log3" ]'
stop
setup retryreceipt
echo corrupt > "$T/cpmode"
seed b0001
mkdir "$T/usb1/$F"
run COPY_RETRY_S=2
check "retry queued before receipt replacement" 'wait_for 5 "grep -q retrying.*2 $T/notes 2>/dev/null"'
echo "id different" > "$T/usb1/$F/log1/FROM-SYSTEM.txt"
echo untouched > "$T/usb1/$F/log1/logcat-002.txt"
rm "$T/cpmode"
check "retry refuses replacement receipt" 'wait_for 5 "grep -q receipt.*changed $T/notes" && grep -qx untouched "$T/usb1/$F/log1/logcat-002.txt" && cmp "$T/orig/b0001/logcat-002.txt" "$T/data/pending/b0001/logcat-002.txt"'

stop
# A cached copy can compare equal even though the flush failed or a drive
# appeared at the same mount between the check and deletion.
setup flushfail
seed b0001
mkdir "$T/usb1/$F"
echo '#!/bin/sh
exit 1' > "$T/bin/sync"
run COPY_RETRY_S=1
check "sync failure: equal bytes do not authorize deleting internal logs" 'wait_for 5 "grep -q \"USB sync failed\" \"$T/notes\"" && [ -s "$T/data/pending/b0001/logcat-001.txt" ] && no_loss'
check "persistent sync failure: keep even equal log after second attempt" 'wait_for 5 "[ \$(grep -c \"USB sync failed\" $T/notes) -ge 2 ]" && [ -s "$T/data/pending/b0001/logcat-001.txt" ] && no_loss'
cp "$T/bin/sync.host" "$T/bin/sync"
check "sync recovered without unplugging: verify and finish" 'wait_for 5 "test ! -d $T/data/pending/b0001" && no_loss'

stop
setup switchreceipt
seed b0001
mkdir "$T/usb1/$F"
cat > "$T/bin/sync" <<EOF
#!/bin/sh
if [ -f "$T/usb1/$F/log1/logcat-001.txt" ]; then
    echo "id another-session" > "$T/usb1/$F/log1/FROM-SYSTEM.txt"
fi
EOF
run
check "receipt changed during copy: keep internal files and stop" 'wait_for 5 "grep -q \"USB changed during verification\" \"$T/notes\"" && [ -s "$T/data/pending/b0001/logcat-001.txt" ] && [ ! -f "$T/usb1/$F/log1/logcat-002.txt" ] && no_loss'
stop
setup control
echo corrupt > "$T/cpmode"
seed b0001
mkdir "$T/usb1/$F"
# the broken copy: the system's file deleted right after cp, before the check
grep -q '^                cp "$_mf" "$_mt" 2>/dev/null$' "$S" || { echo "FAIL  control: the cp line moved"; fail=1; }
while IFS= read -r l; do
    case "$l" in '                cp "$_mf" "$_mt" 2>/dev/null') printf '%s\n' "$l" '                rm "$_mf"' ;; *) printf '%s\n' "$l" ;; esac
done < "$S" > "$S.mut" && mv "$S.mut" "$S"
run
wait_for 5 "grep -q 'NOT moved logcat-002' '$T/usb1/$F/log1/FROM-SYSTEM.txt' 2>/dev/null" || true
check "must-fail control: deleting before the check loses a file, and the no-loss check sees it" '! no_loss >/dev/null'
stop

# --- the drive pulled mid-log, and mid-move ---
setup pull
mkdir "$T/usb1/$F"
run
check "drive log running" 'wait_for 3 "[ -s \"$T/usb1/$F/log1/logcat-001.txt\" ]"'
mv "$T/usb1/$F" "$T/pulled"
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
mkdir "$T/usb1/$F"
wait_for 4 "grep -q '^moved' '$T/usb1/$F/log1/FROM-SYSTEM.txt' 2>/dev/null" || true
mv "$T/usb1/$F" "$T/pulled"
check "pulled mid-move: nothing lost" 'sleep 1; no_loss'
check "pulled mid-move: some moved, the rest still on the system" '[ -f "$T/pulled/log1/logcat-001.txt" ] && [ -d "$T/data/pending/b0002" ]'
check "pulled mid-move: logging on the system, one logcat" 'wait_for 4 "[ \$(logcats) = 1 ]" && [ -n "$(ls "$T/data/pending" | grep -v "^b000[12]$")" ] && alive'
mv "$T/pulled" "$T/usb1/$F"
rm -rf "$T/pulled"
check "plugged again: the move carries on into the same folders" 'wait_for 10 "[ -z \"\$(ls $T/data/pending)\" ]" && no_loss && [ "$(grep -l "^id oldboot-b0001" "$T"/usb1/$F/log*/FROM-SYSTEM.txt | wc -l)" = 1 ]'
stop

# --- the drive pulled and back within a check (2.6 s on a Creta): its folder is there again, but
# logcat writes to the old mount. Here the file being written is swapped for a frozen copy (one
# rename, so the folder never goes): the log must end and a new one start ---
swap_case() {   # $1 the case, $2 "control": the engine without the check
    setup "$1"
    if [ "$2" = control ]; then
        sed 's/if stale "\$SEGF"; then WHY=swapped/if false; then WHY=swapped/' "$S" > "$S.c" && mv "$S.c" "$S"
        grep -q 'if false; then WHY=swapped' "$S" || { echo "FAIL  control: the check's line moved"; fail=1; }
    fi
    mkdir "$T/usb1/$F"
    run SEG_BYTES=10000000
    D=$T/usb1/$F
    wait_for 3 "[ -s \"$D/log1/logcat-001.txt\" ]"
    sleep 1.5
}
swap_file() { cp "$D/log1/logcat-001.txt" "$T/frozen" && mv "$T/frozen" "$D/log1/logcat-001.txt"; }
swap_case swap
check "drive check: logcat's position is read, and said so" 'grep -q "drive check: by logcat.s position in its file" "$T/notes"'
check "a drive that stays: no new log, no false alarm" '[ ! -d "$D/log2" ] && ! grep -q "came back" "$T/notes"'
swap_file
check "pulled and back within a check: a new log on it" 'wait_for 4 "[ -s \"$D/log2/logcat-001.txt\" ]"'
check "... the old log's info.txt says why it ends" 'grep -q "^ended .*went away and came back.*carries on in the next logN" "$D/log1/info.txt"'
check "... and the HMG-API log" 'grep -q "the drive went away and came back: a new log" "$T/notes"'
check "... one logcat, service running, nothing on the system" 'wait_for 3 "[ \$(logcats) = 1 ]" && alive && [ -z "$(ls "$T/data/pending")" ]'
stop
swap_case swapcontrol control
swap_file
check "must-fail control: without the check the swap goes unnoticed (no new log)" 'sleep 2; [ ! -d "$D/log2" ] && alive'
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
mkdir "$T/usb1/$F"
check "low system, drive comes: logs on the drive, the system's log moved" 'wait_for 5 "[ -z \"\$(ls $T/data/pending)\" ]" && [ -s "$T/usb1/$F/log2/logcat-001.txt" ]'
stop

# --- quiet in P, only when logging on the system ---
setup parkquiet
echo 1 > "$T/ign"
echo 1 > "$T/gear"
run GEAR_EVERY_S=1
check "no drive, READY, in P for QUIET_AFTER_S: without the QUIET_OFF tags" 'wait_for 8 "grep -q \"quiet: in P, logging on the system\" \"$T/notes\"" && wait_for 4 "tail -n 1 \"$T/logcat.args\" | grep -v -q MicomD"'
check "the reason in the system log's info.txt" 'grep -q "^quiet from file.*in P, logging on the system" "$T"/data/pending/b0001/info.txt'
echo 0 > "$T/gear"
check "out of P: everything again" 'wait_for 8 "tail -n 1 \"$T/logcat.args\" | grep -q MicomD:D"'
stop
setup parkdrive
mkdir "$T/usb1/$F"
echo 1 > "$T/ign"
echo 1 > "$T/gear"
run GEAR_EVERY_S=1
sleep 4
check "with a drive, READY and in P: everything logged" 'grep -q MicomD:D "$T/logcat.args" && ! grep -q "quiet:" "$T/notes" && tail -n 1 "$T/logcat.args" | grep -q MicomD:D'
stop

# --- quiet with the ignition off ---
setup quiet
mkdir "$T/usb1/$F"
echo 1 > "$T/ign"
run
check "ignition on: everything" 'wait_for 3 "[ -f \"$T/logcat.args\" ]" && grep -q MicomD:D "$T/logcat.args"'
echo 0 > "$T/ign"
check "ignition off for QUIET_AFTER_S: without the QUIET_OFF tags" 'wait_for 6 "grep -v MicomD \"$T/logcat.args\" | grep -q HMG-API:V" && [ "$(logcats)" = 1 ]'
last=$(tail -n 1 "$T/logcat.args")
check "quiet: the QUIET_OFF tags out, the others kept" '[ "$last" = "-v threadtime HMG-API:V Kept:I *:S" ]'
check "quiet noted in info.txt and the log" 'grep -q "^quiet from file" "$T/usb1/$F/log1/info.txt" && grep -q "quiet: the ignition is off" "$T/notes"'
echo 1 > "$T/ign"
check "ignition on again: everything" 'wait_for 6 "[ \$(grep -c MicomD \"$T/logcat.args\") -ge 2 ]"'
check "hv.ready asked, each value noted" 'wait_for 3 "grep -q \"hv.ready: 1\" \"$T/notes\"" && grep -q "hv.ready: 0" "$T/notes"'
echo hang > "$T/ign"
sleep 3
check "no answer from the reading: still logging everything, one logcat" '[ "$(logcats)" = 1 ] && alive && tail -n 1 "$T/logcat.args" | grep -q MicomD'
rm -f "$T/ign"
stop

# --- the gear.park reading, noted at a log's start and when it changes ---
setup gear
mkdir "$T/usb1/$F"
echo 1 > "$T/ign"
gn() { _g=$(grep -c "$ID\] gear.park$1\$" "$T/notes" 2>/dev/null) || true; echo "${_g:-0}"; }
check "every reading the engine asks hmgapid for is declared in mod.json" '(for r in $(grep -o "hmgapid vehicle [a-z0-9._]*" "$ENGINE" | while read -r a b c; do echo "$c"; done); do grep -q "\"$r\"" mod.json || { echo "      undeclared: $r"; exit 1; }; done)'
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

# --- the flavour's part: flavour_start, no quiet without QUIET_OFF, TAGS that must end with *:S ---
setup hook
run
check "flavour_start: ran once, in the background, the log going" 'wait_for 3 "[ -s \"$T/data/flavour-started\" ]" && wait_for 3 "[ \$(logcats) = 1 ]" && [ "$(grep -c . "$T/data/flavour-started")" = 1 ]'
sleep 0.6
check "flavour_start: no log-folder while logging on the system" '[ ! -s "$T/data/seen-folders" ]'
mkdir "$T/usb1/$F"
check "flavour_start: log-folder names the drive log being written" 'wait_for 4 "grep -q \"^$T/usb1/$F/log[0-9]*\$\" \"$T/data/seen-folders\" 2>/dev/null"'
stop
setup noquiet
cp "$FLAV" "$T/svc/flavour.sh"; echo 'QUIET_OFF=""' >> "$T/svc/flavour.sh"
echo 0 > "$T/ign"
run
sleep 3
check "QUIET_OFF empty: never quiet, every logcat with all the tags" '! grep -q "quiet:" "$T/notes" && grep -q "hv.ready: 0" "$T/notes" && ! grep -v -q "MicomD:D" "$T/logcat.args"'
stop
setup nostar
cp "$FLAV" "$T/svc/flavour.sh"; echo 'TAGS="HMG-API:V Kept:I"' >> "$T/svc/flavour.sh"
run
sleep 1
check "TAGS without a *:LEVEL default last: not logging, says why" '[ ! -f "$T/logcat.args" ] && grep -q "TAGS must end with a \*:LEVEL default" "$T/notes" && alive'
stop

# --- every flavour in the repository: each mod folder's (drive-log/ and any copy beside it) and the examples' ---
for fl in "$ROOT"/*/svc/flavour.sh "$ROOT"/examples/*/flavour.sh; do
    d=${fl%/*}; [ "${d##*/}" = svc ] && d=${d%/svc}
    name=${d#$ROOT/}
    mj=$d/mod.json
    check "$name: parses under mksh" '"$MKSH" -n "$fl"'
    check "$name: calls no command the unit lacks" 'unit_commands_ok "$fl"'
    eval "$("$MKSH" -c '. "$1" >/dev/null 2>&1; echo "fv=\"$VERSION\" ff=\"$FOLDER\" ft=\"$TAGS\" fq=\"$QUIET_OFF\""' sh "$fl")"
    check "$name: VERSION ($fv) is mod.json's" '[ -n "$fv" ] && grep -q "\"version\": \"$fv\"" "$mj"'
    check "$name: FOLDER is a plain name, and in mod.json's usb" 'case "$ff" in ""|*[!A-Za-z0-9._-]*) false ;; esac && grep -q "\"$ff\"" "$mj"'
    check "$name: TAGS are TAG:LEVEL, a *:LEVEL default last (*:S but for a short capture)" '_ok=1; for w in $ft; do case "$w" in *:[VDIWEFS]) ;; *) _ok=0 ;; esac; done; [ $_ok = 1 ] && case "$ft" in *" *:"?) true ;; *) false ;; esac'
    check "$name: every QUIET_OFF tag is in TAGS" '_ok=1; for w in $fq; do case " $ft " in *" $w "*) ;; *) _ok=0 ;; esac; done; [ $_ok = 1 ]'
done

finish
