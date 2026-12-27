#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
src=examples/creta-electric/app/java/dev/sirishant/drivelog
javac --release 8 -Xlint:-options -d "$t" "$src/Snapshot.java" "$src/EjectState.java" test/DashboardTest.java
java -ea -cp "$t" dev.sirishant.drivelog.DashboardTest
python3 - <<'PY'
from xml.etree import ElementTree as ET
from pathlib import Path
import json
root=Path('examples/creta-electric')
manifest=ET.parse(root/'app/AndroidManifest.xml').getroot()
android='{http://schemas.android.com/apk/res/android}'
assert manifest.find('application').get(android+'theme')=='@android:style/Theme.Holo.NoActionBar.Fullscreen'
assert manifest.get(android+'versionName') == json.loads((root/'mod.json').read_text())['version']
assert manifest.find('uses-permission').get(android+'name')=='android.permission.GET_TASKS'
ui=(root/'app/java/dev/sirishant/drivelog/ExportActivity.java').read_text()
assert 'FLAG_FULLSCREEN' in ui and 'back.setOnClickListener(v->finish())' in ui
print('ok    fullscreen theme and window, Back and Activity.finish permission')
PY
