#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
src=examples/creta-electric/app/java/dev/sirishant/drivelog
javac --release 8 -Xlint:-options -d "$t" "$src/Snapshot.java" "$src/EjectState.java" test/DashboardTest.java
java -ea -cp "$t" dev.sirishant.drivelog.DashboardTest
