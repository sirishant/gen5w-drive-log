# Drive Log 1.2.10 for Creta Electric India

This branch contains the shared engine and a Creta Electric example for SU2IEV India 260902. The example loaded on the car with HMG-API 2.0. The [flavour notes](examples/creta-electric/NOTES.md) describe the dashboard, manual export and USB idle checks. Physical eject reliability still needs vehicle validation.

The idle and eject tests use simulated device state. Run `sh drive-log/test.sh`, `sh examples/creta-electric/test.sh` and the scripts under `test/` named `dashboard.sh`, `manual.sh`, `usb-idle.sh`, `eject.sh` and `status.sh`.

For the dashboard build, set HMGAPI_SDK to the extracted 2.0 mod SDK and supply your own APP_KEYSTORE, APP_PASS_FILE, APP_KEY_ALIAS and MOD_KEY. Run `bash examples/creta-electric/build-export.sh`. Android and HMG-API check their respective signing identities for updates. Keep all credentials outside the repository.
