package dev.sirishant.drivelog;
class DashboardTest {
    static String line="DL1 100 WAIT usb0 135 180 4 1760000000 0 boot 90 CURRENT usb0 1760000001";
    static Snapshot at(String l) { return Snapshot.parse(l,"boot",105); }
    public static void main(String[] args) {
        assert Snapshot.lastLine("...\nDL1 old\ntext\n"+line+"\nmore","DL1 ").equals(line);
        assert Snapshot.lastLine(line,"DL1 ").equals(line);
        assert Snapshot.lastLine("not DL1 test\nno data","DL1 ").isEmpty();
        Snapshot wait=at(line);
        Snapshot park=at(line.replace("WAIT","PARK_WAIT"));
        assert park.armed() && !park.canEject() && park.driveDetail().contains("Live USB");
        Snapshot live=at(line.replace("WAIT","LIVE").replace("180 4","180 0"));
        assert live.canEject() && !wait.canEject();
        assert live.mountedSince("usb0",100) && !live.mountedSince("usb0",101) && !live.mountedSince("usb1",99);
        live.ev="WAIT"; assert live.canEject();
        live.evSlot="usb1"; assert !live.canEject(); live.evSlot="usb0";
        live.ev="COPYING"; assert !live.canEject();
        live.ev="UNKNOWN"; assert !live.canEject();
        Snapshot.Session session=new Snapshot.Session();
        assert !session.read(line,null,105).canExport();
        assert !session.read(line,null,106).canExport();
        assert session.read(line.replace("100","105"),null,107).canExport();
        assert !session.read(line.replace("boot","other"),null,108).canExport();
        assert wait.canExport() && !wait.armed() && wait.driveDetail().contains("0:45");
        assert wait.pending==4 && wait.age==5 && wait.evAge==15;
        assert wait.evCopied==1760000001L && wait.copied==1760000000L;
        assert "UNKNOWN".equals(at(line.replace("90 CURRENT","39 CURRENT")).ev);
        assert "UNKNOWN".equals(at(line.replace("boot","prior")).drive);
        assert "UNKNOWN".equals(at(line.replace("135","181")).drive);
        assert "UNKNOWN".equals(at(line.replace("100","84")).drive);
        assert "UNKNOWN".equals(at(line.replace("100","106")).drive);
        assert "UNKNOWN".equals(at(line.replace("135","bad")).drive);
        assert "UNKNOWN".equals(at("DL1 100 LIVE").drive);
        assert "UNKNOWN".equals(at(line.replace("usb0","usb8")).drive);
        for(String state:"INTERNAL WAIT BLOCKED FULL COPYING RETRY LIVE LIVE_BLOCKED PAUSED STOPPED UNKNOWN".split(" ")) {
            Snapshot s=at(line.replace("WAIT",state));
            assert s.drive.equals(state) && !s.driveTitle().isEmpty() && !s.driveDetail().isEmpty();
            assert !s.removal().contains("Safe") && s.canExport()==state.equals("WAIT");
            if(s.armed()) assert s.removal().contains("Keep");
        }
        for(String state:"INTERNAL WAIT COPYING CURRENT ERROR STREAM PAUSED UNKNOWN".split(" ")) {
            Snapshot s=at(line.replace("CURRENT",state));
            assert s.ev.equals(state) && !s.evTitle().isEmpty() && !s.evDetail().isEmpty();
            if (state.equals("COPYING")||state.equals("STREAM")) assert s.removal().contains("Keep");
        }
        EjectState e=new EjectState();
        e.observe("usb0",false,true,wait,100); assert !e.confirmed(101);
        e.observe("usb0",true,false,wait,102); assert !e.confirmed(103);
        e.observe("usb1",false,true,wait,104); assert !e.confirmed(105);
        e.observe("usb0",false,true,wait,106); assert e.confirmed(107);
        assert !e.confirmed(15107);
        e.observe("usb0",true,false,wait,20000);
        e.observe("usb0",false,true,wait,20001);
        e.observe("usb0",false,false,wait,20002); assert !e.confirmed(20003);
        System.out.println("PASS dashboard states, freshness, timing, eject and remount");
    }
}
