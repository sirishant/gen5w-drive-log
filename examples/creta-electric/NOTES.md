# Creta Electric flavour: what it logged and why

**Private daily build 1.2.20** keeps warnings and errors for MicomD, MicomAudioService,
ClusterService and SplitScreen while the corresponding tags are active. The historical
diagnostic levels below describe the detailed profile. Android Auto touch and navigation
events, camera diagnostics, the ignition quiet period and verified log transfers are retained.
Use the earlier source for detailed cluster or audio investigations. Use a new version for
any subsequent release once installation is confirmed.

The flavour in `flavour.sh` is the one this logger was built for, over October to December 2026,
on a Hyundai Creta Electric (India, `SU2IEV`) running head unit software 260430 and then 260902,
with HMG-API and a set of projection, cluster, climate, EV and sound mods. Each group of tags
below was added to answer a question about one of them. Most of these tags exist on other Gen5W
units too: the head unit software is shared across Hyundai and Kia models, but the apps, their
log volume and what they print differ by car and build, so check before relying on one.

Levels are logcat's: `V`erbose, `D`ebug, `I`nfo, `W`arn, `E`rror, `F`atal, `S`ilent. A tag at
`D` also logs `I`, `W`, `E` and `F`.

## Tag groups

| Tags | What they carry | Why they were added |
|---|---|---|
| `HMG-API:V` | HMG-API itself, and every mod that logs under its tag (upstream Wireless, this logger's own notes) | always: mod loading, hook points, readings, errors |
| `DiPO:D` `iAP2:D` `Iap2:D` `IAP2:D` | CarPlay: the DiPO projection service and the iAP2 accessory link (spelling varies by component) | wireless CarPlay and the CarPlay Bluetooth bridge |
| `GalReceiver:V` `AAProjection:D` | Android Auto: the receiver and projection | wireless Android Auto drops, ping timeouts |
| `CarPlay_:D` `DipoServiceHandler:D` | CarPlay session handling | CarPlay start and end |
| `hostapd:I` `dnsmasq:I` `SoftapController:V` `Tethering:D` `WifiStateMachine:D` `wpa_supplicant:I` | the head unit's Wi-Fi hotspot: access point, DHCP, tethering | phones joining the hotspot for wireless projection |
| `MicomD:D` `NAVDUMP:D` `ClusterService:D` `NavigationCluster:V` | the MICOM link and the cluster's navigation frames (turn-by-turn, distances, lanes) | cluster turn-by-turn from Android Auto and CarPlay. **By far the most lines**: these are `QUIET_OFF` |
| `BTCMManager:D` `BluetoothHfDevice:D` `BTCMService:I` | the car's Bluetooth connection manager and hands-free | Bluetooth reconnects; `BTCMService` showed the car paging absent phones for a long time, which held up Android Auto's pairing answer. `BTCMService` at `D` is very chatty: `I` is enough |
| `MobisExternalCommunicator:I` | messages between the head unit's apps and the car | context for the above |
| `DATCService:D` | the climate service (DATC); also the rear view state (`onRearViewStatusChanged`) | the climate mod; the rear camera watcher reads this |
| `SystemService:D` | the car's system service (vehicle settings, states) | the climate mod and car readings |
| `ModeKeyDispatcher:V` | hardware and steering wheel key presses as the head unit sees them | key handling in projection mods |
| `AndroidRuntime:E` | Java crashes (FATAL EXCEPTION with the stack) | always |
| `ActivityManager:I` | process starts and deaths, ANRs | always; `W` misses process deaths |
| `EvCar:V` `EvModelSender:V` `EvLiveData:V` `EvDriveLog:V` `ChargeLearn:V` `RoadLearn:V` `EvLogUsb:I` `EvPrecond:V` `CarPlayEV:V` | EV routing mods for Google Maps and CarPlay (energy model, live data, learning, preconditioning) | the EV routing port |
| `BatteryWatchdog:V` `ButtonMapper:V` | two community mods | tried on this car (Battery Watchdog 0.8.0 found no 12 V reading on it: the telematics service's `getBatSoc` reads 0) |
| `BCMService:D` | the body control service: its 12 V levels (`BCM mBcmStatusCache.mSocStatus N` when the body network's `RES_Batt_SoC` changes; `ign on batSoc = N` each time something calls `getBatSoc_M`), seat heaters, listener registrations. About 6 lines a minute | the 12 V level. In earlier full captures `getBatSoc_M` was 255 (no value) every time and `mSocStatus` 84-88 while the HV battery stayed at 79.5 %, so `mSocStatus` (`getSocStatus`) is probably the 12 V battery's charge (a guess until it is seen to move with charging). Kept while the car is off |
| `dalvikvm:D` | GC pauses and Dalvik messages | stalls in projection |
| `Choreographer:I` | skipped frames | UI stalls |
| `USMService:V` | the sound settings service (`[SND]` lines) | volume and sound mods |
| `ccnc*:V` `ccNCHome:V` `ccncDev:I` `ccncCarMedia:I` | ccNC, a community home and climate mod | while it was installed |
| `ConsentScreen:V` | the start-up consent screen | whether a mod's start waited on it |
| `EQEngineApp:I` `EQEngine:I` `EQECPW:I` `EQEDrv:I` | EQ Engine, a sound mod | whether EQ on CarPlay was active |
| `EngineSound.audio:I` `EngineSound.veh:I` `ASD_CRETA:I` `ASD_RUNTIME:I` `ASD_WAKE:I` `ASD_PACK_VERIFY:I` | Engine Sound and N ASS (active sound mods): audio underruns, the car readings they use, the modelled engine once a second | sound lag and dropouts. `ASD_CRETA` is `QUIET_OFF`: once a second all night while the car is off |
| `AvmMode:D` `RearCamera-JNI:D` `TCC_RearCamera_HAL:D` `TCC_OMX_DEC:D` | the rear camera app, its JNI and HAL, the video decoder (`CameraClosing Time`, `load releaseDisplay in N ms`) | the camera app stalling after reverse with Android Auto on screen. `AvmMode` is `QUIET_OFF`: with the screen off it repeats the surround-view button status, about 70 lines a minute |
| `SplitScreen:I` `ModeManagerService:I` | split screen and the mode manager | same; at `D` they are about 55,000 lines an hour, so `I` |
| `MicomAudioService:I` | MICOM audio routing | same |

Dropped after their question was answered: `MicomAudioService:D`, `EngineSound` and
`EngineSound.service` at debug.

## flavour_start: the rear camera's thread stacks

After the rear camera went off with Android Auto on screen, the camera app's main thread stalled
for 1 to 11 s and its window stayed on top. The log showed the stall but not where the thread
was waiting. So `flavour_start` runs `cam_watch`, a second `logcat` that observes camera, climate and button events. When `onRearViewStatusChanged : false` appears, it waits `CAM_DELAY_S`, checks
the camera is still off, and skips the request if the main thread has already reported release. For a pending close it asks the camera app for stacks using `SIGQUIT`. Dalvik answers that by appending
every thread's stack to `/data/anr/traces.txt` and carrying on, which is what Android itself does
for an ANR. The new part of that file is copied into the drive log folder as
`camera-stack-NN.txt`. It runs only while logging to a drive, at most `CAM_MAX` times a start and
`CAM_GAP_S` apart, and skips lines from before it started (it logs a marker and acts only on
lines after it).

It shows the pattern for anything a log alone can't answer: watch for a line, then collect one
more thing, bounded in count and size, into `$W/log-folder`'s folder.

## Lessons from the car

- `hv.ready` read `1` while driving and `0` about a minute after parking and switching off
  (260902). The car's own ignition state isn't an HMG-API reading.
- `gear.park` read `0` until the car was READY.
- Without quiet, an overnight charge with the head unit on logged 179 MB, 93% of it cluster
  frames. Before quiet-in-P, a 4-hour charge with no drive in filled the 40 MB cap and deleted
  about 5 hours of earlier logs.
- With quiet, an 8-hour overnight AC charge with no drive in (11 Dec, 1.2.1) still logged 27.6 MB:
  72% the rear camera app's button status (`AvmMode`), 13% N ASS's modelled engine (`ASD_CRETA`).
  Both are `QUIET_OFF` from 1.2.2, so the system's 40 MB lasts about 6 times as long.
- A FAT stick was pulled and back within 2.6 s, inside one 5 s check: its folder was there again,
  but logcat still wrote to the old mount and the rest of that log never reached the stick (the
  next log's buffer replay covered the gap that time). Engine 2.1.0 notices this by logcat's
  position in its file.
- One FAT stick got corrupted during the testing (cause not found). The move from the system to a
  drive checks every file before deleting the system's copy, so a bad copy loses nothing.
- The main log buffer holds only seconds on these units (about 10 s on a US EV6): logcat has to
  run all the time; a `logcat -d` afterwards misses almost everything.

## Manual export (1.2.9, HMG-API 2.0)

Build with bash examples/creta-electric/build-export.sh. In P, open Drive Log from
the app menu after package updates finish and tap Export now. The manual service
signals the running logger through its private data directory. The request is valid
for 20 seconds on the same boot and writable mount, with no active I/O at handoff.
The logger keeps its normal free space, receipt, verification and retry rules.
The UI checks the service log. Completion covers buffered Drive Log segments only.
Live logging continues, so eject the USB before removing it. This does not start a
separate EV export or affect Battery Watchdog. Closing the UI does not cancel copying.

## Drive Log 1.2.10 and Creta EV Routing standalone 0.9.0-creta.5

The two cards show the service samples. The idle bar follows measured activity on the USB partition.
The last verified time is the last saved file copied to any USB, in head-unit time. It excludes
direct live writes and checks that found existing files unchanged. Buffered files include the open
internal segment. A missing or stale EV heartbeat disables eject. Neither APK nor UI needs USB access.

In Park, finish media playback and updates before using Export Drive Log. This opens the existing
gate for this mount. The EV copier checks independently and can follow Drive Log's ready marker.
Wait for live logging with no backlog and an idle EV copier on the same port. Eject USB requires
a second tap to confirm. Both writers must acknowledge a pause on the same boot and mount. Drive
Log buffers internally during the pause. Active EV USB-only streaming does not enable the button.
The request expires if either writer is unresponsive. Normal EV logging keeps the capped CSV backup.

The manual service checks Park again after syncing and waiting for quiet. It sends only a normal
volume unmount to stock vold for the selected usb0, usb1 or usb2. It does not retry with force.
Safe to remove requires command success, vold state 1 and both mount paths absent. Unknown responses
leave removal unconfirmed. Do not unplug on timeout or busy. Logs resume when the hold is released
or expires if the volume remains mounted. A successful eject needs unplug and reinsert to resume USB.

Off-car checks include sh test/dashboard.sh and sh test/eject.sh. Set EV_SCRIPT to the companion
offload.sh path for the two-writer test. The volume controller is simulated. Confirm the actual
vold response format, rendering and media events on a parked unit before relying on this feature.

### 1.2.12 camera hold diagnostics

With an active USB log, watch up to 48 stock HAL disableMsgType 4112 transitions per watcher session. A JNI release, new stop or camera re-entry cancels outstanding sampling. During a hold, camera-hold-N.txt records the caller and up to 127 peers from the service PID's task directory after one second, and again one second after the first collection. Compare wait channels with the stop and release in logcat. Missing or zero wait channels are inconclusive. The first sample includes up to 32 recent direct_display_if_start/stop markers, if readable, with kernel time and sample uptime for alignment. No clearing of the kernel log and no signals to the service. The independent camera app stack collector keeps its existing limits, verifies the target PID, package and end marker, and logs a warning for missing or truncated stacks. InputDispatcher, WindowManager and AudioService help link input timeouts and media changes.

The launcher APK stays at 1.2.11. The mod version in HMG-API and info.txt is 1.2.12. Validate the additional tags, marker visibility, thread names and wait channels on the vehicle. Inspect logs for private information before sharing.

### 1.2.12 pending build with button diagnostics

The service startup marker is `capture: buttons-v2 and camera waits enabled`. Voice key routing, InputReader warnings and existing MICOM, ModeKeyDispatcher, HMG-API, AAProjection, CarPlay, source and camera tags are in the main stream. A side reader records at most 512 button-context labels per watcher session, including any available focus request, abandon, media dispatch and selected voice lifecycle events. Each carries the original log time. The component label indicates a matching name in the event, not necessarily the owner of focus. The side reader skips unrecognized messages, transcripts and metadata. Availability depends on the firmware's log levels. Check private information before sharing any raw log.

During the second sample of a slow USB camera close the worker reads dumpsys input. It keeps up to 12 focus, pending-event type and queue summaries. No raw titles, input text or coordinates are copied. An unavailable snapshot is inconclusive. During the initial USB idle wait the normal logcat stream is buffered internally, but extra camera files require active USB capture. Camera state transitions alone do not identify a physical button press.

Run `python3 button_timeline.py /path/to/log27 > timeline.csv` on the computer for each trip. Use the file and line references for context. A short Mute interval is flagged for review only when there is no intervening logged MICOM down. Check for a pause, repeated playing reports, an automatic unmute and a subsequent play. For Tune compare device 3 TUNE_ENTER down/up, the projection request, then the playback report. For Voice compare the PTT binding, AV and focus changes, and MediaGate. For camera compare gear, HAL stop, camera-hold and stack files, JNI release, UI latency, cancelled releases and AA restart. Time proximity alone does not establish a cause.

### 1.2.13 fullscreen dashboard

Hide the system status bar while Drive Log is open. The dashboard retains Back,
Export Drive Log and Eject USB. When saving internally, offer USB setup.
On a parked unit check that Back returns to the launcher with the normal status bar,
and that reopening the dashboard after a screen change still hides it.

With the car in P, connect one writable FAT32 drive and tap **Set up USB**.
Verify the port, then tap **Create folders** within 25 seconds. The preview
does not write to USB. The confirmation checks Park, boot and mount identity
again before each creation. It creates only missing `creta-drive-logs-idle` and
`egmp-aa-ev-logs-idle` directories. A failure after the first creation can
leave that directory in place. Retry after correcting the error. Existing
non-idle logging folders or conflicting files block setup. No format, repair
or forced copy is performed. Allow both loggers time to detect the folders
and complete their idle checks. Wait for eject confirmation before removal.

Run `sh test/setup.sh` for mount and folder fixtures. On the car, verify that
Cancel leaves a blank USB unchanged, then confirm setup, check both idle
states and verify both copies before ejecting.

### 1.2.14 buffered transfers

On 22 December 2026 two slow camera stops sampled sync_inodes_sb while the
logger was clearing 22 buffered files out of Park. The idle timer measures
USB activity, not vehicle state. Before each saved file, the transfer worker requires gear.park 1 or ignition 0.
Accessory mode counts as ignition off. Missing signals alone cannot start a transfer. The worker finishes a
file already in progress, including its sync and verification. The dashboard
shows Waiting for P or ignition off while live logging continues. A separate EV
copier has its own transfer rules. Allow the backlog to finish before
ejecting. Look for sync backlog and sync live timestamps in the HMG-API tag
and compare them with camera-hold samples in kernel uptime seconds.

1.2.15 uses normal kernel writeback during live recording. It removes the five-second
USB sync and 15-second internal sync. Files are still flushed before verifying
backlog transfers, closing the session and ejecting. Use Eject USB. Abrupt power
loss or unplugging can lose recent data. Camera release can still wait on writeback
from the kernel, the camera or other processes.


## Background camera diagnostics

From 1.2.18, a main-thread JNI release cancels the pending stack request. During a longer close, the service wait samples may finish before the app stack collector frees the eject interlock. Only the background worker waits, for up to twelve one-second sleeps. It rechecks the active log folder under the interlock and never overwrites a previous sample. If the writer stays busy, a note records the skip.

In 1.2.19, the same watcher records up to 64 numeric SVM configuration messages per listener session. Search the main log for `camera-spec`. Each entry carries the original date and time, a source (`frame`, `event`, or `query`) and a decimal value. Startup messages that precede the watcher marker are eligible only for this observation. Ignore duplicate timestamps with the same source and value if the watcher restarts. Missing records are inconclusive. The camera app may retain the first positive reading. The watcher does not configure the vehicle or change camera controls.


## CarPlay navigation audio

The 1.2.20 watcher observes the first 32 DiPO navigation starts per listener session after the marker. Search for `cp-prompt`. The ordinary drive log keeps its daily filters. The side reader accepts CarPlay and MicomAudioService at info level, which adds some unmeasured processing load.

For each start it reports the last volume read and readings 2, 6 and 16 during the prompt, if seen. These are existing service reads with no stream identifier. They need correlation with `ccncVol`, a physical volume step and stream 13. A value of -1 is unknown. The last value may be stale. A new prompt replaces a missing stop. A failed start cancels the status sample.

Two seconds after a matching Alt stop a background reader checks the installed EQ port's existing status for the same process. It retains up to six strictly formatted numeric records including EQ buffers and recent output entries. A stream with idle_s=-1 has no recorded writes. Match the stream number across samples, the device, open/closed state and time before attributing any output to a particular prompt. Adjacent prompts can overlap the sampling window, and the EQ engine reports a completed window only when available. Music may continue throughout. The reader skips microphone entries, audio content, control files and names. No status file, no usable record or an inaccessible file gives output=unavailable. This is never a report of silent output.

No new audio calls or vehicle writes. A nonzero peak and successful writes would show signal at the software output before amplification. Neither establishes audible speech in the vehicle.
