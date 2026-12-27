"""Spot repeated receiver tap pairs and navigation restarts within one Creta boot.

Use logcat files in capture order. This can identify times worth comparing to
phone logs. It cannot identify the target button or an application's response.
"""
import argparse
from datetime import datetime
import json
from pathlib import Path
import re
from statistics import median

TOUCH = re.compile(r'sendTouchEvent timestamp = (\d+) action = (\d+) \[X,Y\] = (-?\d+),(-?\d+)')
FOCUS = re.compile(r'setCurrentVideoFocusMode: (-?\d+)')
STATUS = re.compile(r'onNavigationStatus status = (\d+)')
MARKERS = {'MAP sent to Android Auto': 'MAP key', 'AA ping timed out': 'ping timeout',
           'onNavigationFocusRequest: NAVIGATION_FOCUS_STATE_NATIVE': 'native navigation focus',
           'onNavigationFocusRequest: NAVIGATION_FOCUS_STATE_PROJECTED': 'projected navigation focus'}
def clock(stamp):
    return stamp.strftime('%m-%d %H:%M:%S.%f')[:-3]

def inspect(lines):
    seen = set()
    last = down = focus = receiver = None
    runs, events, warnings, route, forecasts = [], [], [], [], []
    pairs = session = 0
    run = []
    for line in lines:
        if not any(k in line for k in ('AAProjection:', 'NAVDUMP : S ', 'GAL forecast stops=',
                    'MAP sent to Android Auto','GalReceiver:', 'InputDispatcher:', 'ANR in ')):
            continue
        if line in seen: continue
        seen.add(line)
        try:
            t = datetime.strptime('2000-'+line[:18], '%Y-%m-%d %H:%M:%S.%f')
        except ValueError:
            continue
        if 'NAVDUMP : S ' in line:
            route.append(t)
            continue
        if 'GAL forecast stops=' in line:
            forecasts.append(t)
            continue
        if re.search(r' [WEF] (AAProjection|GalReceiver|InputDispatcher):|ANR in ',line):
            warnings.append(t)
        for marker, label in MARKERS.items():
            if marker in line: events.append((t,label))
        if 'AAProjection:' not in line: continue
        pid=line.split()[2]
        if receiver!=pid:
            receiver,focus,down,last,run=pid,None,None,None,[]
            session+=1
        if m:=FOCUS.search(line):
            val=int(m[1])
            if val!=focus:
                focus,run=val,[]
                session+=1
                events.append((t,'video focus '+str(val)))
        if m:=STATUS.search(line):
            events.append((t,'navigation status '+m[1]))
            run=[]
        if not (m:=TOUCH.search(line)): continue
        tick,action,x,y=map(int,m.groups())
        if last is not None and tick<=last:
            raise ValueError('Non-increasing receiver time. Check file order and supply only one boot.')
        last=tick
        if action==0:
            down=(t,tick,x,y,session)
        elif action==1 and down:
            pairs+=1
            start,t0,x0,y0,session0=down
            down=None
            ms=round((tick-t0)/1e6)
            if (session0!=session or focus!=1 or not 0<ms<=500 or max(abs(x-x0),abs(y-y0))>32
                or not (0<=x0<1920 and 0<=x<1920 and 0<=y0<720 and 0<=y<720)):
                run=[]
                continue
            if (not run or (start-run[-1][0]).total_seconds()>6 or
                    max(abs(x0-run[0][1]),abs(y0-run[0][2]))>90):
                run=[]
                runs.append(run)
            run.append((start,x0,y0,ms))
        elif action!=2:  # exclude multicontact, cancelled or broken gestures
            down=None
            run=[]
    groups=[]
    for run in runs:
        if len(run)<4: continue
        a,b=run[0][0],run[-1][0]
        groups.append(dict(first=clock(a),last=clock(b),count=len(run),
            median_down_xy=[median(r[i] for r in run) for i in (1,2)],
            down_x=[min(r[1] for r in run),max(r[1] for r in run)],
            down_y=[min(r[2] for r in run),max(r[2] for r in run)],
            duration_ms=[min(r[3] for r in run),max(r[3] for r in run)]))
    return dict(single_contact_pairs=pairs, repeated_taps=groups,
                events=[(clock(t),label) for t,label in events],
                warnings=warnings, route=route, forecasts=forecasts)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('files',type=Path,nargs='+')
    parser.add_argument('--window',nargs=2,metavar=('START','END'),help='MM-DD HH:MM:SS.mmm, inclusive')
    args=parser.parse_args()
    def lines():
        for path in args.files:
            with path.open(errors='replace') as f:
                yield from f
    stats=inspect(lines())
    for k in ['route','forecasts','warnings']:
        points=stats.pop(k)
        if args.window:
            a,b=args.window
            window=stats.setdefault('window',dict(start=a,end=b))
            stamps=sorted(t for t in points if a<=clock(t)<=b)
            window[k]=len(stamps)
            if k=='route' and len(stamps)>1:
                window['max_route_gap_seconds']=max((q-p).total_seconds() for p,q in zip(stamps,stamps[1:]))
    print(json.dumps(stats,indent=2))

if __name__=='__main__': main()
