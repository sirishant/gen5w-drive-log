"""Host only. Write a redacted CSV from one logN folder, across overlapping segments."""
import argparse
import csv
from datetime import datetime
from pathlib import Path
import re
import sys

LABELS = {
    'onMute() Mute ON': 'mute on',
    'onMute() Mute OFF': 'mute off',
    'UN_MUTE wait': 'playing while muted',
    'UN_MUTE immediately': 'automatic unmute requested',
    'MUTE Maintenance': 'automatic unmute cancelled',
    'input: ptt hold': 'voice hold',
    'input: ptt short': 'voice tap',
    'AV Disabled Status': 'AV off',
    'mode is not available go to mediagate': 'media fallback',
    'MEDIA key (source list)': 'media broadcast',
    'ANR in com.google.android.projection.sink': 'AA unresponsive',
    'Start proc com.google.android.projection.sink for restart': 'AA restart',
    'restorePreviousMode:': 'source restore',
    'prevMode(GPM), mode(FM1)': 'AA to FM1',
    'prevMode(FM1), mode(GPM)': 'FM1 to AA',
    'TUNE tap: Android Auto play/pause requested': 'Tune request AA',
    'TUNE tap: CarPlay play/pause requested': 'Tune request CarPlay',
    'TUNE playback unavailable': 'Tune unavailable',
    'onRearViewStatusChanged : true': 'camera on',
    'onRearViewStatusChanged : false': 'camera off',
    'disableMsgType = 4112': 'camera stop',
    'RearCamera-JNI:  release camera': 'camera release',
    'capture: buttons-v2': 'logger buttons-v2',
}
KEY = re.compile(r'(from Android|to View|to Service) - KeyEvent .*?action=ACTION_(DOWN|UP), keyCode=KEYCODE_([A-Z_0-9]+),.*?flags=(0x[\da-fA-F]+), repeatCount=(\d+).*?deviceId=(\d+)')
CONTEXT = re.compile(r'button-context (\d\d-\d\d [\d:.]+) ([a-z_]+) ([a-z]+)$')


def event(line):
    if 'MicomD ' in line:
        if 'EV_KEY:' in line:
            m = re.search(r'keycode: (0x[0-9a-fA-F]+) press: ([012]),', line)
            if m:
                return 'hardware', m[1] + ' ' + ('up', 'down', 'repeat')[int(m[2])]
        return
    if 'ModeKeyDispatcher:' in line:
        m = KEY.search(line)
        if m:
            path, edge, name, flags, repeat, device = m.groups()
            return path, f'{name} {edge} device={device} flags={flags} repeat={repeat}'
        return
    if 'onMediaStatus:' in line:
        m = re.search(r', state = (\d+),', line)
        if m:
            return 'AA playback', {'2': 'playing', '3': 'paused'}.get(m[1], 'state '+m[1])
    if 'InputSource : sendKeyEvent' in line:
        m = re.search(r'keyCode = (85|126|127), action = 0', line)
        if m:
            return 'AA command', {'85': 'toggle', '126': 'play', '127': 'pause'}[m[1]]
    if 'CameraClosing Time' in line:
        m = re.search(r'CameraClosing Time : (\d+)', line)
        if m:
            return 'slow close' if int(m[1]) >= 500 else 'close', m[1] + ' ms'
    if 'button-context ' in line:
        m = CONTEXT.search(line)
        if m:
            return 'context', ' '.join(m.groups())
    if 'InputDispatcher:' in line and 'timed out' in line.lower():
        return 'input timeout', ''
    for token, label in LABELS.items():
        if token in line:
            return label, ''


def timeline(folder):
    seen = set()
    rows = []
    for path in sorted(folder.glob('logcat*.txt')):
        with path.open(errors='replace') as f:
            for i, line in enumerate(f, 1):
                if not line[:2].isdigit():
                    continue
                item = event(line)
                if not item or line in seen:
                    continue
                seen.add(line)
                try:
                    stamp = datetime.strptime('2000-' + line[:18], '%Y-%m-%d %H:%M:%S.%f')
                except ValueError:
                    continue
                rows.append((stamp, *item, path.name, i))
    # Do not combine separate drives. Preserve order for ties within a segment.
    muted = None
    for stamp, label, detail, file, i in rows:
        if label == 'hardware' and detail.endswith(' down'):
            muted = None
        if label == 'mute on':
            muted = stamp
        elif label == 'mute off' and muted is not None:
            ms = round((stamp - muted).total_seconds() * 1000)
            if 0 <= ms < 2000:
                detail = f'review {ms} ms, no intervening hardware down logged'
            muted = None
        yield (stamp.strftime('%m-%d %H:%M:%S.%f')[:-3], label, detail, file, i)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path)
    folder = parser.parse_args().folder
    if not any(folder.glob('logcat*.txt')):
        parser.error('expected one logN folder containing logcat files')
    out = csv.writer(sys.stdout)
    out.writerow(('time', 'event', 'detail', 'file', 'line'))
    out.writerows(timeline(folder))
