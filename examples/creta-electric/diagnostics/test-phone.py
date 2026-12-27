from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
from phone import read

data=b"""12-26 19:44:00.107 3 4 E InputDispatcher: ANR in com.google.android.apps.maps
12-26 19:44:21.100 3 4 E InputDispatcher: dropping touch to com.google.android.apps.maps custom-secret
12-26 19:44:22.100 3 4 I WindowManager: Focused com.google.android.projection.gearhead/.X sensitive
12-26 19:44:22.200 3 4 I WindowManager: Focused com.google.android.projection.gearhead.excluded
12-26 19:44:23.340 3 4 D other: ignored com.google.android.apps.maps
12-26 19:45:01.400 3 4 E InputDispatcher: blocked com.google.android.apps.maps"""
window=('12-26 19:44:20','12-26 19:45:00')
with TemporaryDirectory() as tmp:
    a=Path(tmp)/'plain.txt'; z=Path(tmp)/'capture.zip'
    a.write_bytes(data)
    with ZipFile(z,'w') as archive:
        archive.writestr('bugreport-mock.txt',data)
        archive.writestr('unrelated.txt',data)
    expected={('12-26 19:44:21','Maps','drop'):1,('12-26 19:44:22','Auto','focus'):1}
    assert read(a,window)==read(z,window)==expected
print("PASS synthetic phone ZIP and text, time filter, tag/package boundaries, no message bodies")
