# AGENTS.md: making a drive log flavour

You are an AI agent, and a user has asked you to log something on their car's head unit. This
repository is written for you. Its code and documents were made by AI agents and tested on one
car; the user is usually not a developer. Read this file, then `drive-log/svc/flavour.sh`, then
`examples/creta-electric/` for a full worked flavour.

## What this is

A mod for HMG-API, the mod manager for Hyundai, Kia and Genesis **Gen5W** head units (Android
4.4, Telechips; HMG-API: https://github.com/Open-HMG/HMG-API). It runs `logcat` all the time and
writes it to a USB drive that has a certain folder, or to the head unit's own storage (capped)
when no such drive is in, and moves those logs to a drive later, checking every file. It can go
quiet while the car is off.

**What** it logs is a *flavour*: one small file, `svc/flavour.sh`, with the logcat tags and the
drive folder. The rest, `svc/drive-log.sh` (the *engine*), is shared. There is no one right set
of tags: a useful log answers one question. So you make a flavour for the user's problem.

## Layout

| Path | What |
|---|---|
| `drive-log/` | the base mod (id `drive-log`): `mod.json`, `svc/drive-log.sh` (engine), `svc/flavour.sh` (the generic flavour), `test.sh` |
| `test/lib.sh` | the off-car test harness (mksh with the unit's toolbox only, stand-ins for the unit's commands) |
| `test/flavour-fixture.sh` | the flavour the engine's tests run with |
| `examples/creta-electric/` | the flavour the logger was built for: `flavour.sh`, `mod.json`, `NOTES.md` (every tag group, what it carries, why), `test.sh` |
| `examples/README.md` | the list of examples |

## Making a flavour

1. **Ask the user**, briefly and in plain words: which car (make, model, country) and head unit
   software (the head unit's software information screen, or HMG-API's Car Report); what goes wrong and
   when; which mods or apps are involved; whether HMG-API is installed (it's needed) and whether
   they have a spare USB stick (FAT32). Ask whether they can install a mod themselves.
2. **Pick tags.** A tag is the name an app logs under; a level filters how much
   (`V D I W E F`, then `S` for silent). Sources, best first:
   - `examples/creta-electric/NOTES.md`: tags seen on a Gen5W unit, what each carries, which are
     chatty.
   - The source code of the mod or app involved (`Log.d("TAG", ...)`, `TAG = "..."`).
   - A short capture: a flavour with `TAGS="HMG-API:V *:I"` (everything at info and up) for one
     short drive, then pick the tags from it. Far more lines than a normal flavour: say so, and
     switch to a narrow flavour after.
   Keep it narrow. `HMG-API:V AndroidRuntime:E DEBUG:I ActivityManager:I` (the base) is right
   for almost any problem; add only what answers the question. Put the chatty tags that are no
   use with the car off in `QUIET_OFF`.
3. **Copy** `drive-log/` to a folder named by your new id, beside it, e.g.
   `drive-log-wifi/`. The folder name must be the id.
4. **Edit the copy:**
   - `svc/flavour.sh`: `VERSION`, `FOLDER`, `TAGS` (ending with `*:S`), `QUIET_OFF`, a comment
     saying what it's for. Optionally `flavour_start` (below).
   - `mod.json`: `id` (the folder's name), `name`, `version` (= `VERSION`), `description`,
     `usb` (= `FOLDER`), `authors`, `repo`. Add `"system"` only to hold it to one car (see the
     example). Keep `services` and `vehicle` as they are.
   - Don't edit `svc/drive-log.sh` for a flavour (see Rules).
5. **Test** off-car: `sh drive-log/test.sh`. It runs the engine's tests and checks every flavour
   in the repository, yours included: it parses, uses no command the unit lacks, `VERSION`
   matches `mod.json`, `FOLDER` is in `usb`, `TAGS` are well formed, `QUIET_OFF` is in `TAGS`.
   With a `flavour_start`, write `<your folder>/test.sh` like `examples/creta-electric/test.sh`.
   Needs `mksh` and `python3` (Debian/Ubuntu: `apt install mksh`). It takes a few minutes.
6. **Build and sign** with the HMG-API mod SDK (`hmgapi-mod-sdk-<version>.zip` on each HMG-API
   release from 1.1.0; needs a JDK):
   ```
   java -cp $HMGAPI_SDK/lib/hmgapi-engine.jar hmgapi.engine.Signing keygen ~/keys/drive-log.key
   $HMGAPI_SDK/bin/check-scripts.sh drive-log-wifi
   $HMGAPI_SDK/bin/mkmodpkg.sh drive-log-wifi ~/keys/drive-log.key
   ```
   The package is `out/packages/<id>-<version>.zip`. The key is the user's: keep it out of the
   repository, and tell them to back it up. Only packages signed with the same key update an
   installed mod.
7. **Install** (tell the user): put the zip in `HMGAPI/updates/` on a USB stick, plug it in, open
   the HMG-API app > **Check USB updates**, tap the mod, then **Apply changes**. A key that isn't
   on HMG-API's trusted list gets a warning first; that's expected for a personal build. A mod
   with a `"system"` that doesn't match the car isn't installed unless they tap **Install
   anyway…**.
8. **Log:** make a folder named `FOLDER` at the top of a USB stick and plug it in. A toast says
   "Drive log running". Then drive, or do what shows the problem.
9. **Read the logs** (they copy the stick's folder to you): each start or plug-in gets
   `logN/` with `info.txt` (start time, the unit's build, mod and versions, quiet periods, cap
   deletions), `logcat-001.txt`, `-002`... (`logcat -v threadtime`: date, time, pid, tid, level,
   tag, message). Logs written on the unit while no drive was in have a `FROM-SYSTEM.txt` (when
   each file was moved and how it was checked). The logger's own notes are under `HMG-API` as
   `[<id>] ...` (hv.ready and gear.park values, quiet on and off, drive full, moves).

When the question is answered, tell the user to remove the mod or the folder (no folder, no drive
logging; it still keeps up to 40 MB on the unit while installed).

## flavour_start

Define `flavour_start()` in the flavour to run something once, in the background, when the
service starts: a watcher that acts on a log line and collects one more thing (see
`examples/creta-electric/`). It runs as root, in the engine's shell, with:

| Name | What |
|---|---|
| `$W` | the service's own folder (root only); keep your state files here |
| `$W/log-folder` | the drive log folder being written, one line; absent while logging on the system or between logs. Write extra files there, not elsewhere on the drive |
| `$ID` | the mod's id |
| `note "text"` | a line in the log (`HMG-API`, `[<id>] text`) and the service's own output |
| `toast "text"` | a pop-up on the head unit screen; sparingly |
| `size_of`, `sum_of`, `same` | file size (`ls -l`), md5, same bytes (size, md5 or `cmp`) |
| `BACKOFF_S` | the engine's back-off, for retry loops |

Bound everything it does: how often, how many times a start, how many bytes. If it runs its own
`logcat`, use `-s` with only the tags it needs, and log a marker first so it can skip the lines
buffered from before it started (the example does).

## Rules

- **Keep the user's data safe.** The engine never deletes a log on the system before its copy on
  the drive is checked, never writes to a drive without the folder, never overwrites a log, and
  keeps the system's copy under `DATA_CAP` with free space left for the car. Don't change that.
  If the engine itself must change, change `drive-log/svc/drive-log.sh` with tests in
  `drive-log/test.sh`, keep the must-fail control passing, and bump `ENGINE_VERSION`.
- **The unit's shell is mksh with a KitKat toolbox:** no `printf`, `head`, `tail`, `sed`, `awk`,
  `wc`, `stat`, `md5sum`, `basename`, `expr`, `tr`, `cut`, `find`, `xargs`, `mv -f`. Use shell
  loops, `read`, `case`, parameter expansion. `test/lib.sh`'s `unit_commands_ok` checks a file.
  Numbers with leading zeros are octal to some shells (the engine's `num` strips them).
- **Read, don't change the car.** A flavour logs and reads. No commands to the car (no CAN, no
  vehicle commands), no settings, no writes outside `$W` and the drive log folder. The
  example's `SIGQUIT` is the limit: Android does the same for every ANR, and the app carries on.
- **Privacy.** Logs can hold Bluetooth addresses and phone names, Wi-Fi names, contacts or
  numbers from the phone link, and places and routes from navigation. Don't log more than the
  question needs, and tell the user to look before sharing a log publicly. Never collect
  per-car secrets (VIN, serials, IMEI or SIM numbers, account tokens, keys or certificates).
- **Volume.** On the unit the log keeps only the newest 40 MB; on a drive it writes 20 MB files
  and stops below 100 MB free. A chatty tag at `D` or `V` can be tens of thousands of lines an
  hour: prefer `I`, and put such tags in `QUIET_OFF`.
- **Versions.** Bump `VERSION` and `mod.json` together on every change you give the user: HMG-API
  installs a higher version over the old one.
- **Say what you didn't test.** Off-car tests show the shell logic works, not that a tag exists
  on the user's car. Tell the user which parts are guesses until their first log shows them.

## What the engine does (reference)

`drive-log/svc/drive-log.sh` has the details in its header. In short: every `POLL_S` (5 s) it
checks for a drive with the folder; logs to the drive (new `logN`, a new file every 20 MB) or to
`$W/pending/bNNNN` on the unit (4 MB files, oldest deleted past 40 MB, only with 300 MB free);
moves pending logs to a drive when one comes, each file checked by size and md5 (or `cmp`)
before the system's copy goes; reads HMG-API's `hv.ready` every 30 s and `gear.park` every 5 s
(`hmgapid vehicle ...`, declared in `mod.json`), and leaves out `QUIET_OFF` after 2 minutes not
READY, or, on the unit's storage only, 2 minutes in P. No answer from a reading counts as on.
A drive pulled and plugged back within one check still has its folder, but logcat writes to the old
mount: when logcat's position in its file (`/proc/<pid>/fdinfo/1`) is past the file's size on the
drive twice in a row, that log ends and a new `logN` starts.
`TAGS` must end with a `*:LEVEL` default (normally `*:S`) or it doesn't log.
