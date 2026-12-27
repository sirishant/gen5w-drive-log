package dev.sirishant.drivelog;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/** Numeric service snapshots only. No raw log content is displayed or retained. */
final class Snapshot {
    String drive = "UNKNOWN", ev = "UNKNOWN", slot = "-", evSlot = "-";
    int age, elapsed, required, pending, retry, evAge;
    long copied, evCopied, sampled, evSampled;
    boolean mountedSince(String port,long time) {
        return (sampled>=time && port.equals(slot) && !"PAUSED".equals(drive)) ||
               (evSampled>=time && port.equals(evSlot) && !"PAUSED".equals(ev));
    }
    boolean armed() { return oneOf(drive, "LIVE COPYING PARK_WAIT RETRY LIVE_BLOCKED"); }
    boolean canEject() {
        return "LIVE".equals(drive) && pending==0 && !"-".equals(slot) &&
                ("INTERNAL".equals(ev) || (("CURRENT".equals(ev) || "WAIT".equals(ev)) && slot.equals(evSlot)));
    }
    boolean canExport() { return "WAIT".equals(drive); }
    private static boolean oneOf(String s, String states) {
        return !s.isEmpty() && (" "+states+" ").contains(" "+s+" ");
    }
    static String lastLine(String log, String prefix) {
        int pos = log.lastIndexOf("\n" + prefix);
        if (pos < 0 && !log.startsWith(prefix)) return "";
        int end = log.indexOf('\n', pos + 1);
        return log.substring(pos + 1, end < 0 ? log.length() : end).trim();
    }
    private static long number(String raw) {
        if (raw.isEmpty() || raw.length()>11) throw new IllegalArgumentException();
        for(int i=0;i<raw.length();i++) if(raw.charAt(i)<'0'||raw.charAt(i)>'9') throw new IllegalArgumentException();
        return Long.parseLong(raw);
    }
    private static int count(String raw) {
        long n=number(raw);
        if (n>1000000) throw new IllegalArgumentException();
        return (int)n;
    }
    // Some Android builds restrict boot_id to system services. In that case wait
    // for two different, advancing heartbeats from the same boot before trusting one.
    static final class Session {
        private String candidate="", confirmed;
        private long previous;
        Snapshot read(String line, String boot, long now) {
            if (boot!=null) return parse(line,boot,now);
            String[] f=line.split(" ");
            if (f.length!=14) return new Snapshot();
            Snapshot s=parse(line,f[9],now);
            if ("UNKNOWN".equals(s.drive)) return s;
            long t=now-s.age;
            if (!candidate.equals(f[9]) || t<previous) {
                candidate=f[9]; confirmed=null;
            } else if (t>previous) confirmed=candidate;
            previous=t;
            return candidate.equals(confirmed)?s:new Snapshot();
        }
    }
    static Snapshot parse(String line, String boot, long now) {
        Snapshot s = new Snapshot();
        String[] f = line.split(" ");
        if (f.length != 14 || !"DL1".equals(f[0]) || !f[9].equals(boot) || "-".equals(boot)) return s;
        try {
            long age = now - number(f[1]);
            if (age < 0 || age > 20 || !oneOf(f[2],"INTERNAL WAIT BLOCKED FULL COPYING PARK_WAIT RETRY LIVE LIVE_BLOCKED PAUSED STOPPED")
                    || !oneOf(f[3],"- usb0 usb1 usb2")) return s;
            s.age = (int)age; s.sampled=now-age;
            s.elapsed=count(f[4]); s.required=count(f[5]); s.pending=count(f[6]);
            s.copied=number(f[7]); s.retry=count(f[8]);
            if ("WAIT".equals(f[2]) && (s.required==0 || s.elapsed>s.required)) return new Snapshot();
            s.drive=f[2]; s.slot=f[3];
        } catch (IllegalArgumentException bad) { return new Snapshot(); }
        try {
            long age = now - number(f[10]);
            if (age >= 0 && age <= 65 && oneOf(f[11],"INTERNAL WAIT COPYING CURRENT ERROR STREAM PAUSED")
                    && oneOf(f[12],"- usb0 usb1 usb2")) {
                s.evCopied=number(f[13]); s.evAge=(int)age; s.evSampled=now-age; s.ev=f[11]; s.evSlot=f[12];
            }
        } catch (IllegalArgumentException bad) { /* independent EV reading unavailable */ }
        return s;
    }
    static String time(long epoch) {
        if (epoch==0) return "None recorded";
        return new SimpleDateFormat("dd MMM yyyy  HH:mm:ss",Locale.ENGLISH).format(new Date(epoch*1000L));
    }
    static String duration(int sec) { return String.format(Locale.US,"%d:%02d",sec/60,sec%60); }
    String driveTitle() {
        switch (drive) {
            case "INTERNAL": return "Saving internally";
            case "WAIT": return "Waiting for USB idle";
            case "LIVE": return "Writing to USB";
            case "LIVE_BLOCKED": return "Saved files blocked";
            case "PARK_WAIT": return "Waiting for P or ignition off";
            case "COPYING": return "Copying saved files";
            case "RETRY": return "Retry in "+duration(retry);
            case "FULL": return "Low USB space";
            case "BLOCKED": return "Transfer blocked";
            case "STOPPED": return "Logging stopped";
            case "PAUSED": return "USB logging paused";
            default: return "Status unavailable";
        }
    }
    String driveDetail() {
        switch (drive) {
            case "INTERNAL": return "Tap Set up USB to enable logging";
            case "PARK_WAIT":
            case "LIVE_BLOCKED": return "Live USB logging continues";
            case "WAIT": return "Auto-start in "+duration(required-elapsed)+" if idle";
            case "FULL": return "Free at least 300 MB on USB";
            case "BLOCKED": return "Check USB access and the service log";
            case "STOPPED": return "Check head unit storage";
            case "PAUSED": return "Saving new logs internally";
            case "UNKNOWN": return "Check Drive Log in HMG-API";
            default: return "Armed  /  Live USB logging";
        }
    }
    String evTitle() {
        switch (ev) {
            case "INTERNAL": return "No EV folder detected";
            case "WAIT": return "Waiting for USB idle";
            case "CURRENT": return "No copies pending";
            case "COPYING": return "Copying EV files";
            case "ERROR": return "EV copy failed";
            case "PAUSED": return "EV copies paused";
            case "STREAM": return "Writing USB only";
            default: return "Status unavailable";
        }
    }
    String evDetail() {
        switch (ev) {
            case "INTERNAL": return "Tap Set up USB to enable EV copies";
            case "WAIT": return "Automatic copy pending";
            case "CURRENT": return "Checks for changes every 20 s";
            case "COPYING": return "Checking copied CSV files";
            case "ERROR": return "Check USB space and connection";
            case "PAUSED": return "Waiting for eject";
            case "STREAM": return "No internal backup for new rows";
            default: return "Waiting for the EV copier";
        }
    }
    String removal() {
        if (armed() || oneOf(ev,"COPYING STREAM")) return "Keep USB connected";
        if ("WAIT".equals(drive) || "WAIT".equals(ev)) return "USB copy pending";
        if ("INTERNAL".equals(drive) && "INTERNAL".equals(ev)) return "No log USB detected";
        return "Removal not confirmed";
    }
}
