package dev.sirishant.drivelog;

/** A missing folder, an initial unmounted broadcast and an empty queue never establish eject. */
final class EjectState {
    String slot="";
    private long expires, changed=-1;
    boolean fresh(long sampleSeconds) { return sampleSeconds>changed; }
    private boolean unmounted;
    void reset() { slot=""; expires=0; unmounted=false; }
    boolean pending(long now) { return !slot.isEmpty() && now<expires; }
    boolean confirmed(long now) { return unmounted && pending(now); }
    void observe(String port, boolean eject, boolean off, Snapshot s, long now) {
        if (eject && (port.equals(s.slot) || port.equals(s.evSlot))) {
            changed=now/1000; slot=port; expires=now+30000; unmounted=false;
        } else if (port.equals(slot)) {
            changed=now/1000;
            if (off && pending(now)) {
                if (unmounted) return;
                unmounted=true; expires=now+15000;
            } else reset();
        }
    }
}
