# The flavour: what this drive log records. drive-log.sh (the engine) reads this file at start and
# does everything else. To log for another problem, copy the mod folder under a new id and change
# this file and mod.json (AGENTS.md at the repository root). Runs under the unit's mksh with its
# toolbox (no printf, head, tail, sed, awk ...): keep to plain shell.
#
# This one is the generic base: what helps with almost any problem, and little else. HMG-API and
# the mods that log under its tag (upstream Wireless does), crashes (Java and native) and the
# activity manager's process starts, deaths and ANRs. A few hundred lines an hour on a quiet unit.

# The same as mod.json's "version" (test.sh checks).
VERSION=2.0.0
# The folder on a USB drive that turns logging on (also in mod.json's "usb").
FOLDER=drive-logs
# logcat's TAG:LEVEL filters (V D I W E F), ending with *:S so that nothing else is logged.
TAGS="HMG-API:V AndroidRuntime:E DEBUG:I ActivityManager:I *:S"
# Tags left out while the car is off (and, with no drive, in P): the chatty ones. Empty: no quiet.
QUIET_OFF=""

# A flavour may also define flavour_start(): it runs once, in the background, when the service
# starts. See examples/creta-electric/flavour.sh (a watcher that saves an app's thread stacks).
