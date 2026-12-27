package dev.sirishant.drivelog;

import android.app.Activity;
import android.content.res.ColorStateList;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.os.*;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.*;
import hmgapi.client.HmgApi;
import java.io.BufferedReader;
import java.io.FileReader;
import java.util.Locale;

/** Gen5W landscape. Only the foreground activity polls, never on the UI thread. */
public final class ExportActivity extends Activity {
    private static final int BG=0xff0b111a, PANEL=0xff162231, WHITE=0xfff4f8ff, SUB=0xffb5c5d7,
            AQUA=0xff61e0ca, BLUE=0xff90caff, AMBER=0xffffcc79, LINE=0xff324559;
    private float scale;
    private TextView heading, hint, result, age;
    private Button export, remove, setup;
    private volatile String setupService;
    private android.app.AlertDialog setupDialog;
    private volatile boolean ejecting;
    private volatile String target;
    private String safePort;
    private long safeUntil, safeStamp;
    private volatile boolean invalidated;
    private Card drive, ev;
    private final HandlerThread thread=new HandlerThread("LogDashboard");
    private Handler worker;
    private volatile boolean visible, busy;
    private String boot;
    private boolean triedBoot;
    private final Snapshot.Session session=new Snapshot.Session();
    private String feedback="";
    private long until;
    private final EjectState eject=new EjectState();
    private final BroadcastReceiver media=new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent i) {
            if (i.getData()==null || snapshot==null || isInitialStickyBroadcast()) return;
            String path=i.getData().getPath();
            if (path==null || !path.matches("/(storage|mnt/media_rw)/usb[012]")) return;
            if (setupService!=null) {
                invalidated=true;
                if (setupDialog!=null) setupDialog.cancel();
            }
            String slot=path.substring(path.lastIndexOf('/')+1);
            if (slot.equals(target) && !Intent.ACTION_MEDIA_EJECT.equals(i.getAction()) &&
                    !Intent.ACTION_MEDIA_UNMOUNTED.equals(i.getAction())) {
                safeUntil=0; invalidated=true;
            }
            eject.observe(slot,Intent.ACTION_MEDIA_EJECT.equals(i.getAction()),
                    Intent.ACTION_MEDIA_UNMOUNTED.equals(i.getAction()),snapshot,SystemClock.elapsedRealtime());
            render(snapshot);
        }
    };
    private Snapshot snapshot;
    private int px(int units) { return Math.round(scale*units); }
    private GradientDrawable surface(int color, int radius) {
        GradientDrawable d=new GradientDrawable();
        d.setColor(color); d.setCornerRadius(px(radius)); return d;
    }
    private LinearLayout box(boolean vertical) {
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(vertical?LinearLayout.VERTICAL:LinearLayout.HORIZONTAL);
        l.setGravity(Gravity.CENTER_VERTICAL);
        return l;
    }
    private LinearLayout.LayoutParams flex() { return new LinearLayout.LayoutParams(0,-2,1); }
    private TextView label(String s, int size, int color, boolean bold) {
        TextView t=new TextView(this);
        t.setTextSize(TypedValue.COMPLEX_UNIT_PX,px(size));
        t.setTextColor(color); t.setText(s); t.setIncludeFontPadding(false);
        if (bold) t.setTypeface(Typeface.DEFAULT_BOLD);
        return t;
    }
    private Button action(String s, boolean primary) {
        Button b=new Button(this);
        StateListDrawable states=new StateListDrawable();
        states.addState(new int[]{android.R.attr.state_pressed},surface(BLUE,12));
        states.addState(new int[]{-android.R.attr.state_enabled},surface(LINE,12));
        states.addState(new int[]{},surface(primary?AQUA:PANEL,12));
        b.setBackground(states);
        b.setTextColor(new ColorStateList(new int[][]{{-android.R.attr.state_enabled},{android.R.attr.state_pressed},{}},
                new int[]{SUB,BG,primary?BG:WHITE}));
        b.setTextSize(TypedValue.COMPLEX_UNIT_PX,px(23)); b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setTransformationMethod(null); b.setPadding(0,0,0,0); b.setText(s);
        return b;
    }
    private final class Card {
        final LinearLayout root=box(true);
        final TextView source=label("",19,SUB,false), title=label("",30,WHITE,true),
            detail=label("",22,SUB,false), meta=label("",20,SUB,false), last=label("",22,WHITE,false);
        final View progress=new View(ExportActivity.this);
        Card(String name, int color) {
            root.setBackground(surface(PANEL,18)); root.setPadding(px(24),px(18),px(24),px(18));
            LinearLayout top=box(false);
            top.addView(label(name,20,color,true),flex()); top.addView(source);
            root.addView(top);
            title.setPadding(0,px(10),0,px(4)); root.addView(title);
            root.addView(detail);
            FrameLayout rail=new FrameLayout(ExportActivity.this);
            rail.setBackgroundColor(LINE); progress.setBackgroundColor(color);
            progress.setPivotX(0); progress.setScaleX(0); rail.addView(progress);
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,px(5));
            lp.setMargins(0,px(15),0,px(13)); root.addView(rail,lp);
            root.addView(meta);
            LinearLayout row=box(false);
            row.setPadding(0,px(9),0,0);
            row.addView(label("Last verified copy",20,SUB,false),flex()); row.addView(last);
            root.addView(row);
        }
        void set(String slot, String name, String sub, String note, long copied, boolean unknown, float fraction) {
            source.setText("-".equals(slot)?"":slot.toUpperCase(Locale.US));
            title.setText(name); detail.setText(sub); meta.setText(note);
            last.setText(unknown?"—":Snapshot.time(copied));
            progress.setScaleX(fraction);
        }
    }
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_FULLSCREEN);
        android.util.DisplayMetrics dm=getResources().getDisplayMetrics();
        scale=Math.min(dm.widthPixels/1200f,dm.heightPixels/480f);
        ScrollView scroll=new ScrollView(this);
        scroll.setFillViewport(true); scroll.setBackgroundColor(BG);
        LinearLayout page=box(true); page.setPadding(px(28),px(12),px(28),px(12));
        LinearLayout top=box(false);
        top.addView(label("Drive Log",34,WHITE,true),flex());
        age=label("Checking services…",20,SUB,false); age.setPadding(0,0,px(24),0); top.addView(age);
        setup=action("Set up USB",false);
        setup.setOnClickListener(v->beginSetup(null));
        LinearLayout.LayoutParams setupParams=new LinearLayout.LayoutParams(px(190),px(58));
        setupParams.rightMargin=px(12);
        top.addView(setup,setupParams);
        Button back=action("Back",false); back.setOnClickListener(v->finish());
        top.addView(back,px(144),px(58)); page.addView(top);
        LinearLayout cards=box(false); cards.setPadding(0,px(14),0,px(16));
        drive=new Card("DRIVE LOG",AQUA); ev=new Card("EV LOGS",BLUE);
        LinearLayout.LayoutParams lp=flex(); lp.rightMargin=px(18);
        cards.addView(drive.root,lp); cards.addView(ev.root,flex()); page.addView(cards);
        LinearLayout bottom=box(false), text=box(true);
        heading=label("Checking USB…",25,AMBER,true); hint=label("",20,SUB,false);
        hint.setPadding(0,px(4),px(12),0); text.addView(heading); text.addView(hint);
        bottom.addView(text,flex());
        export=action("Export Drive Log",true); export.setEnabled(false);
        export.setOnClickListener(v->startExport()); bottom.addView(export,px(239),px(72));
        remove=action("Eject USB",true);
        remove.setOnClickListener(v->confirmEject());
        LinearLayout.LayoutParams ejectParams=new LinearLayout.LayoutParams(px(185),px(72));
        ejectParams.leftMargin=px(12);
        bottom.addView(remove,ejectParams); page.addView(bottom);
        result=label("",20,BLUE,false); result.setPadding(0,px(8),0,0); page.addView(result);
        scroll.addView(page); setContentView(scroll);
        thread.start(); worker=new Handler(thread.getLooper());
    }
    @Override protected void onResume() {
        super.onResume(); visible=true;
        eject.reset();
        IntentFilter f=new IntentFilter();
        for(String action:new String[]{Intent.ACTION_MEDIA_EJECT,Intent.ACTION_MEDIA_UNMOUNTED,
                Intent.ACTION_MEDIA_MOUNTED,Intent.ACTION_MEDIA_CHECKING,Intent.ACTION_MEDIA_REMOVED,
                Intent.ACTION_MEDIA_BAD_REMOVAL,Intent.ACTION_MEDIA_SHARED}) f.addAction(action);
        f.addDataScheme("file");
        registerReceiver(media,f);
        render(new Snapshot());
        worker.post(poll);
    }
    @Override protected void onPause() {
        if (setupDialog!=null) setupDialog.cancel();
        visible=false; safeUntil=0; invalidated=true; unregisterReceiver(media); worker.removeCallbacks(poll); super.onPause();
    }
    @Override protected void onDestroy() { thread.quit(); super.onDestroy(); }
    private void render(Snapshot s) {
        snapshot=s;
        boolean missing="UNKNOWN".equals(s.drive), noEv="UNKNOWN".equals(s.ev);
        age.setText(missing?"Waiting for status":"Updated "+s.age+" s ago");
        String files=s.pending+" buffered file"+(s.pending==1?"":"s");
        drive.set(s.slot,s.driveTitle(),s.driveDetail(),missing?"Waiting for logger":files+
                (s.canExport()?"   /   Idle "+Snapshot.duration(s.elapsed)+" of "+Snapshot.duration(s.required):""),
                s.copied,missing,s.canExport()?(float)s.elapsed/s.required:s.armed()?1:0);
        ev.set(s.evSlot,s.evTitle(),s.evDetail(),noEv?"No recent EV reading":"Last check "+s.evAge+" s ago",
                s.evCopied,noEv,"CURRENT".equals(s.ev)?1:0);
        long now=SystemClock.elapsedRealtime();
        boolean unmounted=eject.confirmed(now);
        if (safeUntil>0 && s.mountedSince(safePort,safeStamp)) {
            invalidated=true; safeUntil=0;
        }
        boolean safe=now<safeUntil && !invalidated;
        heading.setTextColor(safe?AQUA:AMBER);
        heading.setText(safe?"Safe to remove "+safePort.toUpperCase(Locale.US):
                busy?"Keep USB connected":unmounted?eject.slot.toUpperCase(Locale.US)+" unmounted by system":
                s.removal());
        hint.setText(safe?"Both loggers released the drive. The system confirms eject.":
                busy && ejecting?"Closing files and checking the USB mount…":unmounted?"Check the head unit’s eject confirmation before unplugging.":
                "Wait for confirmed eject before unplugging.");
        if (!busy) result.setText(safe?"Drive Log is saving new files internally.":now<until?feedback:s.canExport()?
                "Park and finish any updates before exporting. USB activity resets the idle timer.":
                s.armed() && noEv?"Eject needs an EV copier status. Check EV Routing in HMG-API.":
                "Last verified copy covers saved files on any USB. Live writes are separate.");
        boolean allow=!busy && !safe && !eject.pending(now) && eject.fresh(s.sampled) && now/1000-s.sampled<=20;
        setup.setEnabled(!busy && !safe && !eject.pending(now));
        export.setEnabled(allow && s.canExport());
        remove.setEnabled(allow && s.canEject());
    }
    private final Runnable poll=new Runnable() {
        @Override public void run() {
            if (!visible) return;
            try {
                if (!triedBoot) {
                    triedBoot=true;
                    try (BufferedReader r=new BufferedReader(new FileReader("/proc/sys/kernel/random/boot_id"))) {
                        boot=r.readLine();
                    } catch(java.io.IOException | SecurityException denied) { boot=null; }
                }
                HmgApi api=HmgApi.connect().timeout(3000);
                String line=Snapshot.lastLine(api.serviceLog("drive-log"),"DL1 ");
                Snapshot current=session.read(line,boot,SystemClock.elapsedRealtime()/1000);
                if (busy && deadline!=0) {
                    if (setupService!=null) pollSetup(api);
                    else if (ejecting) pollEject(api); else pollExport(api);
                }
                show(current);
            } catch(Exception e) {
                if (busy && deadline!=0) finishExport("Request unconfirmed. Keep USB connected and check HMG-API.");
                show(new Snapshot());
            } finally {
                worker.removeCallbacks(this);
                if (visible) worker.postDelayed(this,busy?1200:4000);
            }
        }
    };
    private void show(Snapshot s) {
        runOnUiThread(()->{ if (visible) render(s); });
    }
    private String previous;
    private volatile long deadline;
    private String setupLine(HmgApi api,String service) throws Exception {
        return Snapshot.lastLine(api.call("service-log",service).text,"SETUP ");
    }
    private void beginSetup(String preview) {
        if (preview==null) {
            if (!visible || busy || !setup.isEnabled()) return;
            invalidated=false; ejecting=false; target=null;
        }
        deadline=0; busy=true;
        setupService=preview==null?"check-usb":"setup-usb";
        render(snapshot);
        result.setText(preview==null?"Checking Park and USB…":"Preparing log folders…");
        worker.post(()->{
            try {
                HmgApi api=HmgApi.connect().timeout(4000);
                previous=setupLine(api,setupService);
                if ((preview!=null && !preview.equals(setupLine(api,"check-usb"))) || invalidated || !visible) {
                    finishExport("USB setup expired. Check the drive and try again."); return;
                }
                api.startService(setupService);
                deadline=SystemClock.elapsedRealtime()+20000;
            } catch(Exception e) { finishExport("Setup unconfirmed. Check HMG-API."); }
            worker.removeCallbacks(poll);
            if (visible) worker.postDelayed(poll,500);
        });
    }
    private void pollSetup(HmgApi api) throws Exception {
        if (SystemClock.elapsedRealtime()>deadline) {
            finishExport("Setup timed out. Keep USB connected and check the folders."); return;
        }
        String line=setupLine(api,setupService);
        if (line.isEmpty() || line.equals(previous)) return;
        String[] fields=line.split(" ");
        if (fields.length!=4) return;
        deadline=0;
        if (invalidated) { finishExport("Setup interrupted. Recheck the drive."); return; }
        switch(fields[3]) {
            case "READY":
                if (!"check-usb".equals(setupService) || !fields[2].matches("usb[012]")) break;
                runOnUiThread(()->{
                    if (!visible || invalidated) { finishExport("Setup cancelled."); return; }
                    setupDialog=new android.app.AlertDialog.Builder(this)
                            .setTitle("Set up "+fields[2].toUpperCase(Locale.US)+" for logging?")
                            .setMessage("Create missing Drive Log and EV folders? Both loggers can copy automatically after USB idle. Existing files are kept.")
                            .setNegativeButton("Cancel",(dialog,which)->finishExport("Setup cancelled."))
                            .setOnCancelListener(dialog->finishExport("Setup cancelled."))
                            .setPositiveButton("Create folders",(dialog,which)->beginSetup(line)).show();
                    setupDialog.setOnDismissListener(dialog->setupDialog=null);
                    android.app.AlertDialog shown=setupDialog;
                    setup.postDelayed(()->{ if (setupDialog==shown) shown.cancel(); },25000);
                });
                return;
            case "DONE": finishExport("Log folders ready. Wait for both loggers to detect the USB."); return;
            case "EXISTS": finishExport("Both idle logging folders already exist."); return;
            case "PARK": finishExport("Setup needs Park. Check P and try again."); return;
            case "BUSY": finishExport("Finish updates or eject before setting up a USB."); return;
            case "MULTIPLE": finishExport("Connect only the drive you want to set up."); return;
            case "CONFLICT": finishExport("Check for conflicting files or non-idle log folders."); return;
            case "MOUNT": finishExport("Connect one writable FAT32 USB and try again."); return;
            case "CHANGED": finishExport("USB changed or confirmation expired. Retry in 30 seconds."); return;
        }
        finishExport("Setup incomplete. Check USB space and the log folders.");
    }
    private void startExport() {
        if (busy || !snapshot.canExport() || !visible) return;
        begin(false);
    }
    private void confirmEject() {
        if (busy || !snapshot.canEject()) return;
        final String port=snapshot.slot;
        new android.app.AlertDialog.Builder(this)
                .setTitle("Eject "+port.toUpperCase(Locale.US)+"?")
                .setMessage("Park and finish updates or media playback first. Both loggers will pause USB writes. Wait for Safe to remove.")
                .setNegativeButton("Cancel",null)
                .setPositiveButton("Eject",(dialog,which)->{
                    if (visible && !busy && remove.isEnabled() && port.equals(snapshot.slot)) begin(true);
                }).show();
    }
    private void begin(boolean ejectRequest) {
        target=snapshot.slot; invalidated=false; ejecting=ejectRequest;
        deadline=0; busy=true; render(snapshot); result.setText("Checking Park and USB…");
        worker.post(()->{
            try {
                HmgApi api=HmgApi.connect().timeout(4000);
                String service=ejectRequest?"eject-"+target:"export";
                previous=Snapshot.lastLine(api.call("service-log",service).text,ejectRequest?"EJECT ":"EXPORT ");
                api.startService(service);
                deadline=SystemClock.elapsedRealtime()+100000;
            } catch(Exception e) { finishExport("Request unconfirmed. Keep USB connected and check HMG-API."); }
            worker.removeCallbacks(poll);
            if (visible) worker.postDelayed(poll,1000);
        });
    }
    private void finishExport(String text) {
        setupService=null;
        busy=false;
        runOnUiThread(()->{ if (!isDestroyed()) {
            feedback=text; until=SystemClock.elapsedRealtime()+15000;
            result.setText(text);
        } });
    }
    private void pollEject(HmgApi api) throws Exception {
        long now=SystemClock.elapsedRealtime();
        if (now>deadline) { finishExport("Eject timed out. Keep USB connected."); return; }
        String line=Snapshot.lastLine(api.call("service-log","eject-"+target).text,"EJECT ");
        if (line.isEmpty() || line.equals(previous)) return;
        previous=line;
        String[] f=line.split(" ");
        if (f.length<4) return;
        switch (f[3]) {
            case "CHECKING": break;
            case "PAUSING": runOnUiThread(()->result.setText("Waiting for both loggers to pause…")); break;
            case "FLUSHING": runOnUiThread(()->result.setText("Finishing writes and checking for other USB activity…")); break;
            case "EJECTING": runOnUiThread(()->result.setText("Waiting for the system to confirm eject…")); break;
            case "SAFE":
                final String port=target;
                final long time=f.length==5?Long.parseLong(f[4]):-1;
                runOnUiThread(()->{
                    busy=false;
                    long ms=SystemClock.elapsedRealtime();
                    if (visible && !invalidated && port.equals(f[2]) && time<=ms/1000 && time>=ms/1000-6) {
                        safePort=port; safeStamp=time; safeUntil=ms+15000; until=0;
                        heading.postDelayed(()->{
                            if (visible && SystemClock.elapsedRealtime()>=safeUntil) render(snapshot);
                        },15000);
                    } else {
                        feedback="Eject status expired. Check the drive."; until=ms+15000;
                    }
                    if (visible) render(snapshot);
                });
                break;
            case "PARK": finishExport("Eject stopped. Check that the car is in P."); break;
            case "TIMEOUT": finishExport("A logger did not pause. Keep the drive connected."); break;
            case "UNSUPPORTED": finishExport("System eject unavailable. Keep the drive connected."); break;
            case "BUSY": finishExport("USB busy. Finish updates or playback, then retry."); break;
            default: finishExport("Eject not confirmed. Check the USB connection.");
        }
    }
    private void pollExport(HmgApi api) throws Exception {
        if (deadline==0) return;
        if (SystemClock.elapsedRealtime()>deadline) { finishExport("Export unconfirmed. Check the buffered file count."); return; }
        String line=Snapshot.lastLine(api.call("service-log","export").text,"EXPORT ");
        if (line.isEmpty() || previous.equals(line)) return;
        previous=line;
        switch(line.substring(line.lastIndexOf(' ')+1)) {
            case "WAITING": runOnUiThread(()->result.setText("Waiting for Drive Log to switch to USB…")); break;
            case "COPYING": runOnUiThread(()->result.setText("Copying and verifying buffered files…")); break;
            case "PARK": finishExport("Park could not be confirmed. Check P and try again."); break;
            case "NO_USB": finishExport("Connect a logging drive or tap Set up USB."); break;
            case "MOUNT": finishExport("USB changed. Check the connection and try again."); break;
            case "LOGGER": finishExport("Check the logger and allow 300 MB free on USB."); break;
            case "PENDING": finishExport("Export not confirmed. Leave USB connected for retries."); break;
            case "DONE": finishExport("Drive Log export complete. Live logging continues. EV copies run separately."); break;
        }
    }
}
