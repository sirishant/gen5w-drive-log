# The flavour the engine's tests run with: a chatty tag to leave out while quiet (MicomD), another
# kept, and a flavour_start that records it ran and which drive log folders it was told about.
VERSION=0.0.0-test
FOLDER=test-drive-logs
TAGS="HMG-API:V MicomD:D Kept:I *:S"
QUIET_OFF="MicomD:D"
flavour_start() {
    echo started >> "$W/flavour-started"
    while :; do
        [ -s "$W/log-folder" ] && cat "$W/log-folder" >> "$W/seen-folders"
        sleep 0.2
    done
}
