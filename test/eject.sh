#!/bin/sh
# The sole volume command on PATH is a fixture. Never issue a real unmount.
cd "$(dirname "$0")"
ROOT=$(cd .. && pwd)
ENGINE=$ROOT/drive-log/svc/drive-log.sh FLAV=$ROOT/examples/creta-electric/flavour.sh MODJSON=$ROOT/examples/creta-electric/mod.json
. "$ROOT/test/lib.sh"
setup eject
mkdir -p "$T/run/eject-usb0" "$T/ev" "$T/proc/self" "$T/proc/sys/kernel/random" "$T/sys/dev/block/8:1" "$T/usb0/$F-idle"
ln -s "$T/data" "$T/run/drive-log"
cp "$ROOT/examples/creta-electric/eject.sh" "$T/svc/"
echo "EV_STATUS_FILE=$T/ev/ev-status" >> "$T/svc/flavour.sh"
cat /proc/sys/kernel/random/boot_id > "$T/proc/sys/kernel/random/boot_id"
echo '123.4 345' > "$T/proc/uptime"
echo '1 1 0:1 / / rw - rootfs rootfs rw' > "$T/root"
cp "$T/root" "$T/proc/self/mountinfo"
echo '11 1 8:1 / /mnt/media_rw/usb0 rw - vfat /dev/block/vold/8:1 rw' >> "$T/proc/self/mountinfo"
echo '1 0 10 0 2 0 20 0 0 0 0' > "$T/sys/dev/block/8:1/stat"
export USB_PROC="$T/proc" USB_SYS="$T/sys" T
cat > "$T/bin/vdc" <<'VDC'
#!/bin/sh
case "$*" in
  "volume list")
    state=4
    [ ! -f "$T/unmounted" ] || state=1
    echo "110 0 usb0 /storage/usb0 $state disk extra 0"
    echo "200 0 Volumes listed." ;;
  "volume unmount /storage/usb0")
    echo "$*" >> "$T/calls"
    [ ! -f "$T/data/log-folder" ] && cmp "$T/data/eject-hold" "$T/data/eject-paused" && cmp "$T/data/eject-hold" "$T/ev/eject-paused" || exit 1
    [ ! -f "$T/busy" ] || { echo "405 0 volume operation failed"; exit 1; }
    if [ ! -f "$T/false" ]; then
        cp "$T/root" "$T/proc/self/mountinfo"
        : > "$T/unmounted"
    fi
    echo "200 0 volume operation succeeded" ;;
  *) echo BAD >> "$T/calls"; exit 1 ;;
esac
VDC
chmod +x "$T/bin/vdc"
cat > "$T/bin/sleep" <<'SLEEP'
#!/bin/sh
case "$1" in 1|3) exec "$T/bin/sleep.host" .12 ;; *) exec "$T/bin/sleep.host" "$@" ;; esac
SLEEP
do_eject() {
    env HMGAPI_DATA="$T/run/eject-usb0" PATH="$T/bin" "$MKSH" "$T/svc/eject.sh" > "$T/result" 2>&1
    cat "$T/result"
}
echo 0 > "$T/gear"
run USB_IDLE_S=180 SEG_BYTES=9999999
wait_for 4 'grep -q " WAIT " "$T/svc.log"'
echo "usb0.11-8:1 140 $(cat /proc/sys/kernel/random/boot_id)" > "$T/data/manual-export"
wait_for 5 'test -s "$T/data/copy-park"'
do_eject
check "pending transfer cannot be ejected" 'grep -q " BUSY$" "$T/result" && [ ! -e "$T/calls" ]'
echo 1 > "$T/gear"
wait_for 5 'test -s "$T/data/usb-ready"'
echo 0 > "$T/gear"
do_eject
check "Park required" 'grep -q " PARK$" "$T/result" && [ ! -e "$T/calls" ]'
echo 1 > "$T/gear"
do_eject
check "missing EV acknowledgement" 'grep -q " TIMEOUT$" "$T/result" && [ ! -e "$T/calls" ]'
if [ -n "$EV_SCRIPT" ]; then
    cp "$EV_SCRIPT" "$T/svc/offload.sh"
    sed -i "s|^DRIVES=.*|DRIVES=$T/usb0|" "$T/svc/offload.sh"
    mkdir "$T/usb0/egmp-aa-ev-logs"
    env HMGAPI_DATA="$T/ev" USB_DRIVE_PEER="$T/data" PATH="$T/bin" EVLOG_POLL_S=.1 "$MKSH" "$T/svc/offload.sh" >"$T/ev.log" 2>&1 &
    evpid=$!
else
    (while :; do
        if [ -s "$T/data/eject-hold" ]; then cp "$T/data/eject-hold" "$T/ev/eject-paused"; fi
        sleep .1
    done) &
    evpid=$!
fi
for mode in busy false success; do
    wait_for 5 'test -s "$T/data/usb-ready"'
    sleep .3
    touch "$T/$mode"
    do_eject
    case $mode in
        busy) check "busy drive refused without force" 'grep -q " BUSY$" "$T/result"' ;;
        false) check "success text alone is insufficient" 'grep -q " UNCONFIRMED$" "$T/result"' ;;
        success) check "confirmed unmount after both writers release" 'grep -q " SAFE [0-9]" "$T/result" && [ ! -f "$T/data/eject-hold" ]' ;;
    esac
    rm "$T/$mode"
done
kill "$evpid" || :
check "only three non-forced requests" '[ "$(grep -cx "volume unmount /storage/usb0" "$T/calls")" = 3 ] && ! grep BAD "$T/calls"'
stop
finish
