> Earlier integration notes. See [the current Creta snapshot](CRETA-260902.md) for the active version.

# Drive Log 1.2.17 for Creta Electric India

This branch contains the shared engine and a Creta Electric example for SU2IEV India 260902. Earlier builds ran with HMG-API 2.0. The 1.2.17 profile awaits vehicle testing. The [flavour notes](examples/creta-electric/NOTES.md) describe the dashboard, manual export and USB idle checks. Physical eject reliability still needs vehicle validation.

The idle and eject tests use simulated device state. Run `sh drive-log/test.sh`, `sh examples/creta-electric/test.sh` and the scripts under `test/` named `dashboard.sh`, `manual.sh`, `usb-idle.sh`, `eject.sh` and `status.sh`.

For the dashboard build, set HMGAPI_SDK to the extracted 2.0 mod SDK and supply your own APP_KEYSTORE, APP_PASS_FILE, APP_KEY_ALIAS and MOD_KEY. Run `bash examples/creta-electric/build-export.sh`. Android and HMG-API check their respective signing identities for updates. Keep all credentials outside the repository.

## Shared idle check

Drive Log 1.2.11 and standalone EV Routing 0.9.0-creta.6 can start in either order. After its first transfer pass each service records the measured idle session in its own private runtime directory. The other service checks the boot, writable mount, live process and start time, idle policy and pending I/O before joining. The drive stores no coordination files.

A manual export opens Drive Log only. EV may still show a pending copy. With no Drive backlog, a fresh EV idle wait on the same port permits an eject request. Both services still have to pause before the normal eject can proceed. Pending EV files stay on the head unit in the default logging mode.

Run the helper test and two-service replay from this repository. Pass the path to the companion scripts.

    mksh test/idle-peers.sh ../ev/hmgapi-mod/scripts/usb-idle.sh
    sh test/live-peers.sh ../ev/hmgapi-mod/scripts

## Daily profile and input diagnostics

The daily profile keeps high-volume cluster and audio tags at warning level. Existing transfer safeguards wait for Park or ignition off before copying a backlog. Live capture continues while the copy waits. Test the two startup orders with `sh test/live-peers.sh /absolute/path/to/ev/scripts` using the companion Creta EV offload scripts.

The [offline tools](examples/creta-electric/diagnostics/) accept locally held logs. Run `python3 maps.py --help` for receiver input timing and `python3 phone.py --help` for phone-side event counts. Neither can confirm the target of a touch or whether Maps handled it. Keep travel times, coordinates, phone reports and original logs private. `python3 test-maps.py` and `python3 test-phone.py` use synthetic examples.
