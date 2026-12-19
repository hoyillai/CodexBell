import Foundation
import SQLite3

var count = 0
func verify(_ value: Bool, _ label: String) {
    guard value else { fatalError("FAIL: " + label) }
    count += 1
    print("ok", count, label)
}
extension Array where Element == Effect {
    var played: [Cue] {
        compactMap { if case let .play(cue,_) = $0 { return cue }; return nil }
    }
}
func interactionChecks() {
    var custom = Preferences()
    custom.delay = 12
    custom.volume = 0.43
    custom.completeSound = "mac:Glass"
    let legacy = try! JSONEncoder().encode(custom)
    verify(!String(decoding:legacy,as:UTF8.self).contains("stopOn"), "fixture has pre-1.2 preference schema")
    let restored = try! JSONDecoder().decode(Preferences.self,from:legacy)
    verify(restored.stopOnInteraction && restored.delay == 12 && restored.volume == 0.43 && restored.completeSound == "mac:Glass","upgrade preserves existing preferences, enables stop on interaction")
    custom.stopOnInteraction = false
    let new = try! JSONEncoder().encode(custom)
    verify(!(try! JSONDecoder().decode(Preferences.self,from:new)).stopOnInteraction,"interaction toggle persists")

    let idle = InteractionSample(time:1, inputs:[18,2,1,0,8])
    let other = InteractionSample(time:1.1, inputs:nil)
    verify(!idle.interacted(since:idle),"foreground Codex with no new input stays audible")
    verify(!other.interacted(since:idle) && !other.interacted(since:other),"other apps do not silence Codex")
    verify(!InteractionSample(time:1.18, inputs:[54,8,1,0,18]).interacted(since:other),"return without click ignores earlier activity elsewhere")
    verify(InteractionSample(time:1.18,inputs:[54,9,1,0,18],clickAge:0.02).interacted(since:other),"click into Codex")
    verify(!InteractionSample(time:1.18,inputs:[54,9,1,0,18],clickAge:0.5).interacted(since:other),"stale click cannot stop a new reminder")
    for (i,label) in ["typing","click","right click","middle click","scroll"].enumerated() {
        var now=idle
        var inputs=now.inputs!
        inputs[i] += 1
        now = InteractionSample(time:1.08,inputs:inputs)
        verify(now.interacted(since:idle), label + " in Codex while already foreground")
    }
    var sample=idle
    var reads=0, stopped=[String]()
    let watcher=InteractionWatcher { reads+=1; return sample }
    watcher.onInteraction={ stopped.append($0) }
    watcher.watch([])
    watcher.check()
    verify(!watcher.isWatching && reads == 0,"no interaction sampling while silent")
    watcher.watch(["A"])
    sample = InteractionSample(time:1.05,inputs:[19,2,1,0,8])
    watcher.watch(["A","B"])
    watcher.check()
    verify(stopped==["A"],"earlier input cannot silence a later concurrent alert")
    watcher.watch(["B"])
    watcher.check()
    verify(stopped==["A"],"input is consumed once")
    watcher.watch([])
    verify(!watcher.isWatching,"stops polling after last sound")
}

func engineChecks() {
    var p = Preferences()
    var engine = Engine()
    let q = Slot(thread:"A",kind:.question)
    let b = Slot(thread:"B",kind:.approval)
    func tick(_ t: Double, _ signals: [Signal] = []) -> [Cue] {
        engine.update(signals.map { Event($0,t) },now:t,settings:p).played
    }
    verify(tick(100,[.complete("A","1")]).isEmpty,"completion silent at start")
    verify(tick(101.99,[.complete("A","1")]).isEmpty,"completion de-duplicated")
    verify(tick(102)==[.complete] && tick(109,[.complete("A","1")]).isEmpty,"exactly once at two seconds")
    verify(tick(110,[.ask(q,"Q")]) == [.question],"short cue without delay")
    verify(tick(110.3,[.ask(q,"duplicate")]).isEmpty,"deduplicate question from multiple sources")
    verify(tick(111,[.ask(b,"B")]) == [.question] && engine.waiting == 2,"two separate threads")
    verify(tick(115.99,[.answer(q)]).isEmpty && tick(116).isEmpty && engine.waiting==1,"response cancels only A at threshold")
    verify(tick(117) == [.timeout] && tick(130).isEmpty,"B timeout once")
    verify(tick(131,[.answer(b)]).isEmpty && engine.waiting == 0,"approval resolves")
    verify(tick(132,[.ask(q,"q2"),.answer(q)]).isEmpty,"already answered in same batch")
    verify(tick(133,[.ask(b,"b2")]) == [.question],"next request rings")
    verify(tick(135,[.cancel("B")]).isEmpty && tick(144).isEmpty,"interrupt is quiet and cancels reminders")
    verify(tick(150,[.ask(b,"b3")]) == [.question],"active alert")
    p.enabled=false
    verify(tick(151).isEmpty && tick(157,[.complete("A","2")]).isEmpty && engine.waiting == 0,"master off clears pending alerts")
    p.enabled=true;p.delay=3;p.shortEnabled=false
    verify(tick(160,[.ask(q,"q3")]).isEmpty && tick(163) == [.timeout],"timeout works without short sound")
    p.longEnabled=false;p.shortEnabled=true;p.completeEnabled=false
    verify(tick(170,[.ask(b,"b4")]) == [.question] && tick(176,[.complete("B","3")]).isEmpty && tick(179).isEmpty,"only short enabled")
    p=Preferences()
    verify(engine.update([Event(.ask(b,"batch"),180)],now:189,settings:p).played == [.question] && tick(190).isEmpty,"late feed cannot play short and long together")
    verify(tick(195,[.answer(b)]).isEmpty,"response wins a tie")
    _ = tick(200,[.ask(b,"b5")])
    verify(tick(203,[.toolEnded("B",200.02)]).isEmpty && tick(209).isEmpty,"matching command completion cancels reminder")
    _ = tick(210,[.toolEnded("B",209.7)])
    verify(engine.update([Event(.ask(b,"slow"),209.73)],now:215,settings:p).isEmpty,"late request discarded after observed tool end")
    _ = tick(220,[.ask(q,"q4")])
    verify(tick(225,[.complete("A","other")]).isEmpty && tick(226).isEmpty && tick(227) == [.complete],"completed turn clears interactive state")
    _ = tick(230,[.complete("A","4")])
    verify(tick(400).isEmpty,"no stale replay after sleep")
    verify(tick(410,[.complete("A","5"),.complete("B","6")]).isEmpty && tick(412)==[.complete,.complete],"both conversations finish")
    verify(engine.update([Event(.answer(q),408)],now:412.1,settings:p).isEmpty,"late activity from earlier turn cannot stop a new sound")
    verify(engine.update([Event(.answer(q),413)],now:413,settings:p)==[.hush("finish/A/5")],"new reply stops only the corresponding conversation's completion")
    verify(engine.update([Event(.answer(q),414)],now:414,settings:p).isEmpty,"duplicate reply ignored")
    verify(engine.update([Event(.answer(Slot(thread:"B",kind:.question)),415)],now:415,settings:p)==[.hush("finish/B/6")],"second conversation independently resolves")
    let saved=try! JSONEncoder().encode(p)
    verify((try! JSONDecoder().decode(Preferences.self,from:saved)).delay == 6,"settings round trip")
}
func traceChecks() {
    var activity=Activity()
    var eng=Engine()
    func row(_ id:Int64,_ t:Double,_ tag:String,_ thread:String="")->Trace {
        Trace(id:id, at:t, process:"app", thread:thread, tag:tag)
    }
    let start=[row(1,101,"tool","A"),row(2,101.008,"item/started"),row(3,101.0081,"thread/status/changed")]
    verify(activity.read(start,now:101.05).isEmpty,"settle lifecycle boundary")
    let ask=activity.read([],now:101.16)
    verify(eng.update(ask,now:101.16,settings:Preferences()).played == [.question],"observed approval start pattern")
    let done=activity.read([row(4,104.435,"serverRequest/resolved"), row(5,104.4351,"exec_approval","A"), row(6,104.4352,"thread/status/changed")],now:104.6)
    verify(eng.update(done,now:104.6,settings:Preferences()).played.isEmpty && eng.update([],now:109,settings:Preferences()).isEmpty,"observed 3.427s approval cancels timeout")
    verify(activity.read(start+[row(7,101.0082,"turn/completed")],now:102).isEmpty,"real turn end pattern is not an approval")
    var other=Activity()
    verify(other.read([row(8,122,"tool","A"),row(9,122.002,"item/started"),row(10,122.004,"thread/status/changed"),row(11,122.0041,"turn/started")],now:123).isEmpty,"no spurious turn start")
    verify(other.read([row(12,130,"tool","A"),row(13,130.22,"item/started")],now:131).isEmpty,"ordinary command never rings")
}
final class Fixture {
    private let db: OpaquePointer
    init(_ dir:URL,_ name:String) {
        var ptr: OpaquePointer?
        precondition(sqlite3_open(dir.appendingPathComponent(name+".sqlite").path,&ptr)==SQLITE_OK)
        db=ptr!
        run("PRAGMA journal_mode=WAL;")
    }
    func run(_ text:String) {
        if sqlite3_exec(db,text,nil,nil,nil) != SQLITE_OK { fatalError(String(cString:sqlite3_errmsg(db))) }
    }
    deinit { sqlite3_close(db) }
}
func dbChecks(_ root: URL) {
    let state=Fixture(root,"state_5"), db=Fixture(root,"thread_history_1"), logs=Fixture(root,"logs_2")
    state.run("CREATE TABLE threads(id TEXT,source TEXT,thread_source TEXT,agent_role TEXT); INSERT INTO threads VALUES('A','vscode','user',NULL),('B','vscode','user',NULL),('S','subagent','subagent',NULL);")
    db.run("""
      CREATE TABLE thread_turns(thread_id TEXT,turn_id TEXT,status TEXT,completed_at INTEGER,final_agent_item_id TEXT,started_at INTEGER);
      CREATE TABLE thread_items(thread_id TEXT,turn_id TEXT,item_id TEXT,created_at_ms INTEGER,item_type TEXT,item_json TEXT,started_at_ms INTEGER,completed_at_ms INTEGER);
      INSERT INTO thread_turns VALUES ('A','old','completed',99,'old',98),('A','a','inProgress',NULL,NULL,99);
    """)
    logs.run("CREATE TABLE logs(id INTEGER PRIMARY KEY,ts INTEGER,ts_nanos INTEGER,process_uuid TEXT,thread_id TEXT,target TEXT,feedback_log_body TEXT);")
    let reader=Reader(home:root,desktopRoot:nil)
    var e=Engine()
    func tick(_ t:Double)->[Cue] { e.update(reader.poll(now:t),now:t,settings:Preferences()).played }
    verify(tick(100).isEmpty && reader.active==1 && reader.health=="正在监听","connect without replay")
    db.run("""
        INSERT INTO thread_items VALUES ('A','a','q',101000,'agentMessage','{"delivery":"async","questions":[{}]}',101000,101000);
        INSERT INTO thread_items VALUES ('A','a','other',101000,'agentMessage','{"text":"?"}',101000,101000);
    """)
    verify(tick(101.1)==[.question],"structured question, plain question mark ignored")
    db.run("INSERT INTO thread_items VALUES ('A','a','u',102000,'userMessage','{}',102000,102000);")
    verify(tick(102.1).isEmpty && tick(108).isEmpty && e.waiting==0,"reply via thread history")
    db.run("INSERT INTO thread_items VALUES ('A','a','c',109000,'contextCompaction','{}',108000,109000);")
    verify(tick(109).isEmpty && tick(113).isEmpty,"automatic compaction during task ignored")
    db.run("UPDATE thread_turns SET status='completed',completed_at=114,final_agent_item_id='answer' WHERE turn_id='a'; INSERT INTO thread_turns VALUES ('S','s','completed',114,'child',113);")
    verify(tick(114).isEmpty && tick(116)==[.complete],"only primary thread completion")
    db.run("INSERT INTO thread_turns VALUES ('B','compact','completed',119,NULL,117); INSERT INTO thread_items VALUES ('B','compact','c',119000,'contextCompaction','{}',117000,119000);")
    verify(tick(119).isEmpty && tick(121)==[.complete],"standalone manual compaction")
    logs.run("""
    INSERT INTO logs VALUES (1,122,0,'p','A','codex_core::stream_events_utils','sample: ToolCall: exec thread_id=A'),
        (2,122,10000000,'p',NULL,'codex_app_server::outgoing_message','app-server event: item/started targeted_connections=2'),
        (3,122,10008000,'p',NULL,'codex_app_server::outgoing_message','app-server event: thread/status/changed targeted_connections=0');
    """)
    verify(tick(122.24)==[.question],"approval via SQLite labels")
    logs.run("INSERT INTO logs VALUES(4,123,0,'p','A','codex_core::session::handlers','id=x operation=\"exec_approval\" extra');")
    verify(tick(123.2).isEmpty && tick(129).isEmpty && e.waiting==0,"explicit approval response")
    db.run("INSERT INTO thread_turns VALUES ('A','failed','failed',131,NULL,130),('B','stopped','interrupted',131,NULL,130);")
    verify(tick(131).isEmpty && tick(134).isEmpty,"failed and interrupted turns do not ring")
    let desktop=DesktopTail(root:root)
    let t=Date(timeIntervalSince1970:100)
    let str="1970-01-01T00:01:40.000Z info [desktop-notifications] "
    verify(desktop.parse(str+"received turn-complete conversationId=remote turnId=abc",now:t.timeIntervalSince1970) != nil,"desktop remote completion fallback")
    verify(desktop.parse(str+"show notification conversationId=remote kind=permission requestId=18",now:100) != nil &&
           desktop.parse("1970-01-01T00:01:40.400Z [host-app-server-manager] Sending server response id=18 method=item/commandExecution/requestApproval",now:101) != nil,"desktop approval and resolution")
}
func hookCheck(_ home: URL) throws {
    let dir=home.appendingPathComponent("Library/Application Support/CodexBell")
    let pipe=HookPipe(directory:dir)!
    let id=UUID().uuidString.lowercased()
    let reader=Reader(home:home,desktopRoot:nil,pipe:pipe)
    var engine=Engine()
    let prefs=Preferences()
    func poll(_ now: Double) -> [Cue] {
        engine.update(reader.poll(now:now),now:now,settings:prefs).played
    }
    let start=Date().timeIntervalSince1970
    verify(poll(start).isEmpty,"empty local reader")
    let cmd=Process()
    cmd.executableURL=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("dist/Codex 小铃铛.app/Contents/Helpers/BellHook")
    cmd.environment = ["HOME":home.path,"CFFIXED_USER_HOME":home.path]
    let input=Pipe(),out=Pipe()
    cmd.standardInput=input;cmd.standardOutput=out
    try cmd.run()
    let payload=["session_id":id,"turn_id":UUID().uuidString,"hook_event_name":"PermissionRequest","tool_name":"Bash"]
    try input.fileHandleForWriting.write(contentsOf:JSONEncoder().encode(payload))
    try input.fileHandleForWriting.close()
    cmd.waitUntilExit()
    verify(cmd.terminationStatus==0 && out.fileHandleForReading.readDataToEndOfFile().isEmpty,"observer never sends an approval decision")
    let now=Date().timeIntervalSince1970
    verify(poll(now)==[.question] && engine.waiting==1,"packaged hook to private pipe to reader to short sound")
    let logs=Fixture(home,"logs_2")
    logs.run("INSERT INTO logs VALUES(5,\(Int(now)+2),0,'p','\(id)','codex_core::session::handlers','operation=\"exec_approval\" approved');")
    verify(poll(now+2.1).isEmpty && engine.waiting==0 && poll(now+6.1).isEmpty,"real hook plus staged approval cancels second sound")
}
@main struct CoreTests {
    static func main() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        interactionChecks();engineChecks();traceChecks();dbChecks(dir);try hookCheck(dir)
        print("PASS", count)
    }
}
