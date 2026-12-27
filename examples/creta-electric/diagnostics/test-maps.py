from maps import inspect
def focus(f):
    return f'12-26 19:30:00.000   3   3 I AAProjection: Wireless << setCurrentVideoFocusMode: {f}'
def action(i,a,x=700):
    return (f'12-26 19:30:{i//2:02}.{i%2}00   3   3 I AAProjection: InputSource : '
            f'sendTouchEvent timestamp = {i*100000000} action = {a} [X,Y] = {x},180')
series=[action(i,i%2) for i in range(8)]
for data in [series,[focus(2)]+series,[focus(1)]+series[:6]+[action(6,0),action(7,1,600)],
             [focus(1)]+series[:4]+[focus(2)]+series[4:],
             [focus(1)]+series[:6]+[action(6,0),action(7,5),action(8,6),action(9,1)]]:
    assert not inspect(data)['repeated_taps']
summary=inspect([focus(1)]+series+series)
assert summary['single_contact_pairs']==4 and summary['repeated_taps'][0]['count']==4
try: inspect([focus(1),action(4,0),action(3,1)]); raise AssertionError('non-monotonic events')
except ValueError: pass
print('PASS missing/changed focus, swipes, two fingers, overlapping chunks, clock regression')
