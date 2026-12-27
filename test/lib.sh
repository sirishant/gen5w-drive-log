#!/bin/sh
# Off-car test harness for the drive log, sourced by drive-log/test.sh and examples/*/test.sh.
# Runs the engine (drive-log.sh) with a flavour under mksh, with a toolbox-only PATH (no printf, head,
# tail, sed, awk, wc, stat, md5sum, basename: the head unit's mksh + KitKat toolbox), stand-ins for
# logcat, df, md5, am, log, ps, getprop and hmgapid, and folders as the drives and the system's storage.
#
# Before sourcing, set:
#   ENGINE   the engine (.../svc/drive-log.sh)
#   FLAV     the flavour file to run it with
#   MODJSON  the mod.json that goes with the flavour (its id is HMGAPI_MOD, as on the unit)
# Then: F is the flavour's FOLDER, ID the mod's id. setup <case> makes a fresh $T, run starts the
# service ($P), stop ends it. check <what> <shell condition> counts and prints ok/FAIL; finish exits.
set -e
command -v mksh >/dev/null || { echo "FAIL  needs mksh"; exit 1; }
MKSH=$(command -v mksh)
F=$("$MKSH" -c '. "$1" >/dev/null 2>&1; echo "$FOLDER"' sh "$FLAV")
[ -n "$F" ] || F=drive-logs
ID=$(sed -n 's/.*"id": "\(.*\)".*/\1/p' "$MODJSON" | head -n 1)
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
finish() { echo "$n checks"; exit $fail; }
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
    # logcat: the main log (args to $T/logcat.args, pids to $T/logcat.pids) writes lines forever.
    # A flavour's own logcat (-s ...: a watcher) gets its args in $T/side.args, replays $T/side-old
    # (lines from before it started), then the newest note with "watch" in it (a watcher's marker,
    # as the log stand-in recorded it), then whatever a test puts in $T/side-emit.
    cat > "$T/bin/logcat" <<STUB
#!/bin/sh
$H
case "\$*" in
*" -s "*)
    echo "\$@" >> $T/side.args
    [ -f $T/side-old ] && cat $T/side-old
    m=\$(grep " watch " $T/notes | tail -n 1 | sed 's/^-t HMG-API //')
    echo "11-04 09:00:00.000 1 1 I HMG-API : \$m"
    while :; do
        if [ -f $T/side-emit ]; then cat $T/side-emit; rm -f $T/side-emit; fi
        sleep 0.05
    done ;;
esac
echo "\$@" >> $T/logcat.args
echo \$\$ >> $T/logcat.pids
while :; do echo "11-04 09:00:00.000 1 1 I HMG-API : a line of the log"; echo "11-04 09:00:00.000 1 1 D MicomD  : another line of the log"; sleep 0.02; done
STUB
    # ps: init, plus the lines in $T/ps-extra; dd: the host's
    printf '#!/bin/sh\necho "USER PID PPID VSIZE RSS WCHAN PC NAME"\necho "root 1 0 100 10 ffffffff 00000000 S /init"\n[ -s %s/ps-extra ] && cat %s/ps-extra\nexit 0\n' "$T" "$T" > "$T/bin/ps"
    printf '#!/bin/sh\nexec %s "$@"\n' "$(PATH=/usr/bin:/bin command -v dd)" > "$T/bin/dd"
    printf '#!/bin/sh\necho "$*" >> %s/toasts\n' "$T" > "$T/bin/am"
    printf '#!/bin/sh\necho "$*" >> %s/notes\n' "$T" > "$T/bin/log"
    printf '#!/bin/sh\necho test\n' > "$T/bin/getprop"
    # hmgapid vehicle hv.ready: $T/ign, vehicle gear.park: $T/gear ("0", "1", "hang" or missing: no vehicle service)
    printf '#!/bin/sh\n%s\nf=ign; [ "$2" = gear.park ] && f=gear; [ "$2" = ignition ] && f=bcm\ni=$(cat %s/$f 2>/dev/null)\n[ "$i" = hang ] && exec %s/bin/sleep 100\n[ -n "$i" ] || { echo "the vehicle service is not running (yet)"; exit 69; }\necho "$2 $i"\n' "$H" "$T" "$T" > "$T/bin/hmgapid"
    chmod +x "$T/bin/"*
    S=$T/svc/drive-log.sh
    mkdir -p "$T/svc"
    while IFS= read -r l; do
        case "$l" in export\ PATH=*) echo "export PATH=$T/bin" ;; *) printf '%s\n' "$l" ;; esac
    done < "$ENGINE" > "$S"
    cp "${ENGINE%/*}/usb-idle.sh" "$T/svc/"
    cp "$FLAV" "$T/svc/flavour.sh"
}

# start the service ($S) with test timings; extra VAR=value arguments go first
run() {
    env USB_IDLE_S=0 HMGAPI_MOD="$ID" HMGAPI_DATA="$T/data" DRIVES="$T/usb0 $T/usb1" POLL_S=0.2 SEG_BYTES=2000 DATA_SEG_BYTES=3000 DATA_CAP=100000 \
        IGN_EVERY_S=1 QUIET_AFTER_S=1 BACKOFF_S=1 "$@" mksh "$S" > "$T/svc.log" 2>&1 &
    P=$!
}
stop() { kill $P 2>/dev/null; pkill -f "$T/" 2>/dev/null || true; wait $P 2>/dev/null || true; pkill -f "$T/" 2>/dev/null || true; P=; }
alive() { kill -0 $P 2>/dev/null; }
logcats() { _c=0; for p in $(cat "$T/logcat.pids" 2>/dev/null); do kill -0 "$p" 2>/dev/null && _c=$((_c + 1)); done; echo $_c; }
lastargs() { tail -n 1 "$T/logcat.args"; }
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
        for d in "$T"/usb0/$F-idle/log* "$T"/usb1/$F/log* "$T"/pulled/log*; do
            [ -f "$d/$f" ] && grep -q "^id oldboot-$k\$" "$d/FROM-SYSTEM.txt" 2>/dev/null && cmp -s "$o" "$d/$f" && found=1
        done
        [ -n "$found" ] || { echo "      lost: $b"; return 1; }
    done
}
# the unit has none of these (toolbox mksh, KitKat): a script that calls one fails there
unit_commands_ok() {
    ! grep -n -E "(^|[|;&({]|\\\$\\()[[:space:]]*(printf|head|tail|sed|awk|wc|stat|md5sum|basename|expr|tr|cut|find|xargs)([[:space:]]|$)|mv -f" "$1"
}
