import Foundation
import SQLite3

private struct DBError: Error {}
private struct Row {
    let stmt: OpaquePointer
    func int(_ index: Int32) -> Int64 { sqlite3_column_int64(stmt, index) }
    func text(_ index: Int32) -> String {
        guard let p = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: p)
    }
}

private final class Database {
    let path: String
    private let db: OpaquePointer
    private var version: Int64 = -1
    init(_ url: URL) throws {
        path = url.path
        var handle: OpaquePointer?
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let handle else { sqlite3_close(handle); throw DBError() }
        db = handle
        sqlite3_busy_timeout(db, 60)
        sqlite3_exec(db, "PRAGMA query_only=ON; PRAGMA trusted_schema=OFF; PRAGMA cache_size=-640;", nil, nil, nil)
    }
    deinit { sqlite3_close(db) }
    func rows(_ sql: String, _ parameter: String? = nil, _ read: (Row) -> Void) throws {
        var p: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &p, nil) == SQLITE_OK, let p else { throw DBError() }
        defer { sqlite3_finalize(p) }
        if let parameter {
            sqlite3_bind_text(p, 1, parameter, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        while true {
            switch sqlite3_step(p) {
            case SQLITE_ROW: read(Row(stmt: p))
            case SQLITE_DONE: return
            default: throw DBError()
            }
        }
    }
    func scalar(_ sql: String) throws -> Int64 {
        var result: Int64 = 0
        try rows(sql) { result = $0.int(0) }
        return result
    }
    func changed() throws -> Bool {
        let v = try scalar("PRAGMA data_version")
        defer { version = v }
        return v != version
    }
}

private func database(_ home: URL, _ prefix: String) throws -> Database {
    let name = try FileManager.default.contentsOfDirectory(atPath: home.path)
        .filter { $0.hasPrefix(prefix + "_") && $0.hasSuffix(".sqlite") &&
            Int($0.dropFirst(prefix.count + 1).dropLast(7)) != nil }
        .max { $0.localizedStandardCompare($1) == .orderedAscending }
    guard let name else { throw DBError() }
    return try Database(home.appendingPathComponent(name))
}

private final class TraceReader {
    let db: Database
    var last: Int64
    init(home: URL) throws {
        db = try database(home, "logs")
        last = try db.scalar("SELECT max(id) FROM logs")
    }
    func poll(now: Double) throws -> [Trace] {
        guard try db.changed() else { return [] }
        let high = try db.scalar("SELECT max(id) FROM logs")
        guard high > last else { last = high; return [] }
        var rows = [Trace]()
        // Project only event labels. Never return command lines, arguments or answers.
        try db.rows("""
        SELECT id,ts,ts_nanos,process_uuid,thread_id,
          CASE
          WHEN target='codex_app_server::outgoing_message' THEN
            substr(feedback_log_body,instr(feedback_log_body,'app-server event: ')+18,52)
          WHEN target='codex_core::session::handlers' THEN
            substr(feedback_log_body,instr(feedback_log_body,'operation="')+11,54)
          ELSE substr(feedback_log_body,instr(feedback_log_body,'ToolCall: ')+10,55) END,
          target
        FROM logs WHERE id>\(last) AND id<=\(high) AND ts>=\(Int(now)-15) AND (
          (target='codex_app_server::outgoing_message' AND
            (feedback_log_body LIKE '%app-server event: thread/%' OR feedback_log_body LIKE '%app-server event: turn/%'
              OR feedback_log_body LIKE '%app-server event: item/started %'
              OR feedback_log_body LIKE '%app-server event: serverRequest/resolved%'))
          OR (target='codex_core::stream_events_utils' AND instr(feedback_log_body,'ToolCall: ')>0)
          OR (target='codex_core::session::handlers' AND instr(feedback_log_body,'operation="')>0)
        ) ORDER BY id
        """) { row in
            var tag = String(row.text(5).prefix { $0 != " " && $0 != "\"" })
            if row.text(6) == "codex_core::stream_events_utils" {
                if tag.hasSuffix("request_user_input_async") { tag = "request_user_input_async" }
                else if tag.hasSuffix("request_user_input") { tag = "request_user_input" }
                else if ["wait", "write_stdin", "send_message_to_user_async"].contains(tag) { return }
                else { tag = "tool" }
            }
            rows.append(Trace(id: row.int(0), at: Double(row.int(1)) + Double(row.int(2)) / 1e9,
                              process: row.text(3), thread: row.text(4), tag: tag))
        }
        last = high
        return rows
    }
}

private final class HistoryReader {
    let db: Database
    let state: Database
    private var lastItem: Int64
    private var lastTurn: Int64
    private var running = Set<Int64>()
    private var visibility = [String: Bool]()
    private let began: Double
    private var compact = Set<String>()
    private var hasUser = Set<String>()
    private(set) var active = Set<String>()
    init(home: URL, now: Double) throws {
        began = now
        db = try database(home, "thread_history")
        state = try database(home, "state")
        lastItem = try db.scalar("SELECT max(rowid) FROM thread_items")
        lastTurn = try db.scalar("SELECT max(rowid) FROM thread_turns")
        try db.rows("SELECT rowid FROM thread_turns WHERE status='inProgress' AND rowid<=\(lastTurn)") {
            running.insert($0.int(0))
        }
    }
    func visible(_ thread: String) -> Bool {
        if let yes = visibility[thread] { return yes }
        if visibility.count > 512 { visibility.removeAll() }
        try? state.rows("SELECT source,thread_source,agent_role FROM threads WHERE id=?1", thread) {
            let source = $0.text(0), type = $0.text(1)
            visibility[thread] = !source.contains("subagent") && !["guardian_review","subagent","memory_consolidation"].contains(type) && $0.text(2).isEmpty
        }
        return visibility[thread] ?? true
    }
    func poll(now: Double) throws -> [Event] {
        guard try db.changed() else { return [] }
        var result = [Event]()
        let high = try db.scalar("SELECT max(rowid) FROM thread_items")
        if high > lastItem {
            try db.rows("""
            SELECT thread_id, turn_id, item_id, created_at_ms, item_type,
                CASE WHEN item_type='agentMessage' THEN
                  json_array_length(item_json,'$.questions') ELSE 0 END, started_at_ms,completed_at_ms
              FROM thread_items WHERE rowid>\(lastItem) AND rowid<=\(high)
              AND item_type IN ('agentMessage','userMessage','contextCompaction','commandExecution','mcpToolCall','fileChange') ORDER BY rowid
            """) { row in
                let thread = row.text(0), turn = row.text(1), at = Double(row.int(3)) / 1000
                if ["commandExecution","mcpToolCall","fileChange"].contains(row.text(4)), row.int(7) > 0 {
                    let end = Double(row.int(7))/1000
                    if end >= began - 1 {
                        result.append(Event(.toolEnded(thread,Double(row.int(6))/1000),end))
                    }
                    return
                }
                guard at >= began - 1 && now - at < 20 else { return }
                let slot = Slot(thread: thread, kind: .question)
                switch row.text(4) {
                case "agentMessage" where row.int(5) > 0:
                    result.append(Event(.ask(slot, row.text(2)), at))
                case "userMessage":
                    hasUser.insert(turn)
                    result.append(Event(.answer(slot), at))
                case "contextCompaction": compact.insert(turn)
                default: break
                }
            }
        }
        lastItem = high
        let watch = running.map(String.init).joined(separator: ",")
        var next = Set<Int64>(), live = Set<String>()
        try db.rows("""
        SELECT rowid, thread_id, turn_id, status, completed_at, final_agent_item_id IS NOT NULL, started_at
          FROM thread_turns WHERE rowid>\(lastTurn) OR rowid IN (\(watch)) ORDER BY rowid
        """) { row in
            let thread = row.text(1), turn = row.text(2), status = row.text(3)
            lastTurn = max(lastTurn, row.int(0))
            if status == "inProgress" {
                next.insert(row.int(0))
                if now - Double(row.int(6)) < 86400 && visible(thread) { live.insert(thread) }
                return
            }
            defer { compact.remove(turn); hasUser.remove(turn) }
            guard Double(row.int(4)) >= began - 1, now - Double(row.int(4)) < 15 else { return }
            // Compaction during an ongoing turn never rings. A standalone compact
            // finishes its own turn, usually with no final agent message.
            if status == "completed", visible(thread),
               row.int(5) != 0 || (compact.contains(turn) && !hasUser.contains(turn)) {
                result.append(Event(.complete(thread, turn), now))
            } else {
                result.append(Event(.cancel(thread), now))
            }
        }
        running = next; active = live
        return result
    }
}

// Confined to the monitor queue. A busy database is retried without blocking the menu.
final class Reader {
    let home: URL
    private var history: HistoryReader?
    private var logs: TraceReader?
    private var activity = Activity()
    private var retryAt = 0.0
    private var desktop: DesktopTail?
    private let hook: HookPipe?
    private var nextCheck = 0.0
    private(set) var health = "正在连接"
    var active: Int { history?.active.count ?? 0 }
    init(home: URL, desktopRoot: URL?, pipe: HookPipe? = nil) {
        hook = pipe
        self.home = home
        desktop = desktopRoot.map(DesktopTail.init)
    }
    func poll(now: Double) -> [Event] {
        if now >= retryAt {
            if history == nil { history = try? HistoryReader(home: home, now: now) }
            if logs == nil { logs = try? TraceReader(home: home) }
            retryAt = now + 2
        }
        if now >= nextCheck {
            nextCheck = now + 30
            for db in [logs?.db, history?.db, history?.state].compactMap({ $0 }) {
                if !FileManager.default.fileExists(atPath: db.path) {
                    history = nil; logs = nil; activity = Activity()
                    break
                }
            }
        }
        var events = [Event]()
        events += hook?.poll(now: now) ?? []
        do { events += try history?.poll(now: now) ?? [] } catch { history = nil }
        do {
            let trace = try logs?.poll(now: now) ?? []
            if !trace.isEmpty || activity.settling {
                events += activity.read(trace, now: now)
            }
        } catch { logs = nil }
        if let desktop {
            for e in desktop.poll(now: now) {
                if case let .complete(thread, _) = e.signal, history?.visible(thread) == false { continue }
                events.append(e)
            }
        }
        health = history == nil ? "暂时无法读取任务记录" : logs == nil ? "审批监听暂不可用" : "正在监听"
        return events
    }
}
