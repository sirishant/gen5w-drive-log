"""Read selected input diagnostics offline. Never print log messages, activity names or serials."""
from collections import Counter
from datetime import datetime
from pathlib import Path
import argparse
import re
import zipfile

PACKAGES={'Auto':'com.google.android.projection.gearhead','Maps':'com.google.android.apps.maps'}
MATCHES={k:re.compile(r'(?<![\w.])'+re.escape(v)+r'(?![\w.])') for k,v in PACKAGES.items()}
TAGS=re.compile(r'\b(?:InputDispatcher|InputManager|ViewRootImpl|WindowManager|ActivityManager|ActivityTaskManager|AndroidRuntime|am_anr|am_crash)\s*:')
TIME=re.compile(r'^(?:\d{4}-)?(\d\d-\d\d \d\d:\d\d:\d\d)\.\d+')
CATEGORIES={
    'blocked': r'\b(?:occluded|untrusted|obscured|blocked|disallowed|not touchable)\b',
    'drop': r'\b(?:drop(?:ping|ped)?|discard(?:ed|ing)?|ignoring|ignored|reject(?:ing|ed)?)\b',
    'timeout': r'\b(?:ANR|am_anr|timed out|timeout|not responding)\b',
    'crash':r'\b(?:am_crash|FATAL EXCEPTION|crashed)\b',
    'touch': r'\b(?:touch|MotionEvent|ACTION_(?:DOWN|UP)|pointer)\b',
    'focus': r'\bfocus(?:ed|ing)?\b',
}

def summarize(lines,window):
    result=Counter()
    for raw in lines:
        line=raw.decode('utf-8','replace')
        m=TIME.match(line)
        if not m or not window[0]<=m[1]<=window[1] or not TAGS.search(line): continue
        apps='+'.join(k for k,v in MATCHES.items() if v.search(line))
        if not apps:continue
        for label,pattern in CATEGORIES.items():
            if re.search(pattern,line,re.I):
                result[m[1],apps,label]+=1
                break
    return result

def read(path,window):
    if not zipfile.is_zipfile(path):
        with path.open('rb') as stream:
            return summarize(stream,window)
    result=Counter()
    with zipfile.ZipFile(path) as archive:
        budget=512*1024*1024
        for member in archive.infolist():
            if not re.fullmatch(r'(?:bugreport|logcat)[^/]*\.(?:txt|log)',Path(member.filename).name,re.I):continue
            budget-=member.file_size
            if budget<0:raise ValueError('Selected logs exceed 512 MiB. Supply a smaller log.')
            with archive.open(member) as stream:
                result.update(summarize(stream,window))
    return result

def stamp(text):
    datetime.strptime('2000-'+text,'%Y-%m-%d %H:%M:%S')
    return text

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('report',type=Path)
    parser.add_argument('start',type=stamp,help='MM-DD HH:MM:SS in phone time')
    parser.add_argument('end',type=stamp)
    args=parser.parse_args()
    if args.start>args.end:parser.error('End precedes start')
    result=read(args.report,(args.start,args.end))
    print('Phone time,package mentioned,category,matching lines')
    for k,n in sorted(result.items()):print(*k,n,sep=',')
    if not result:print('No matching diagnostics. Delivery to Maps remains unknown.')
