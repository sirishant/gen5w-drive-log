# Creta Electric flavour: what it logged and why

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
was waiting. So `flavour_start` runs `cam_watch`, a second `logcat` that follows only `HMG-API`
and `DATCService`. When `onRearViewStatusChanged : false` appears, it waits `CAM_DELAY_S`, checks
the camera is still off, and sends the camera app `SIGQUIT`. Dalvik answers that by appending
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
