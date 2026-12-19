import Foundation

/// Only the small set of event names and handles selected by Reader reach this layer.
struct Trace {
    let id: Int64
    let at: Double
    let process: String
    let thread: String
    let tag: String
}
struct Activity {
    private struct Candidate {
        let thread: String
        let stamp: Double
        let id: Int64
    }
    private struct Server {
        var tools = [Candidate]()
        var pending = [Candidate]()
        var itemStart = 0.0
        var resolved = 0.0
        var lifecycle = 0.0
        var last = 0.0
        var lastBlocked = [String: Double]()
    }
    private var servers = [String: Server]()
    var settling: Bool { servers.values.contains { !$0.pending.isEmpty } }
    mutating func read(_ rows: [Trace], now: Double) -> [Event] {
        var result = [Event]()
        for r in rows {
            let t = r.at, thread = r.thread
            var s = servers[r.process] ?? Server()
            s.last = t
            switch r.tag {
            case "request_user_input_async", "request_user_input":
                if !thread.isEmpty {
                    result.append(Event(.ask(Slot(thread: thread, kind: .question), "q\(r.id)"), t))
                    s.lastBlocked[thread] = t
                }
            case "tool":
                if !thread.isEmpty {
                    s.tools.append(Candidate(thread: thread, stamp: t, id: r.id))
                    s.tools = Array(s.tools.suffix(24))
                }
            case "item/started":
                s.itemStart = t
            case "serverRequest/resolved":
                s.resolved = t
            case "turn/started", "turn/completed", "thread/started", "thread/closed", "thread/archived":
                s.lifecycle = t
                s.pending.removeAll { abs(t - $0.stamp) < 0.055 }
                s.itemStart = 0
            case "thread/status/changed":
                // Desktop logs omit the thread on this notification. A command approval
                // is preceded by item/started. Normal turn boundaries also emit status
                // changes but immediately announce their lifecycle event. Settle for 100ms.
                if abs(t - s.itemStart) < 0.080, abs(t - s.resolved) > 0.060,
                   abs(t - s.lifecycle) > 0.025,
                   let tool = s.tools.last(where: { t >= $0.stamp - 0.005 && t - $0.stamp < 4.0 }),
                   abs(t - (s.lastBlocked[tool.thread] ?? 0)) > 0.18 {
                    s.pending.append(Candidate(thread: tool.thread, stamp: t, id: r.id))
                }
                s.itemStart = 0
            case "exec_approval", "patch_approval", "apply_patch_approval", "permissions_approval",
                 "permission_approval", "permissions_response", "request_permissions_response",
                 "elicitation_response", "resolve_elicitation", "mcp_server_elicitation_response":
                guard !thread.isEmpty else { continue }
                s.pending.removeAll { $0.thread == thread }
                s.resolved = t
                result.append(Event(.answer(Slot(thread: thread, kind: .approval)), t))
            case "user_input_answer", "user_input_response", "request_user_input_response",
                 "user_input", "user_turn", "turn_input", "steer", "user_steer":
                guard !thread.isEmpty else { continue }
                result.append(Event(.answer(Slot(thread: thread, kind: .question)), t))
                if r.tag.contains("response") || r.tag.contains("answer") {
                    s.pending.removeAll { $0.thread == thread }
                    result.append(Event(.answer(Slot(thread: thread, kind: .approval)), t))
                }
            case "interrupt", "shutdown", "turn_abort":
                guard !thread.isEmpty else { continue }
                s.pending.removeAll { $0.thread == thread }
                result.append(Event(.cancel(thread), t))
            default: continue
            }
            servers[r.process] = s
        }
        for (key, var s) in servers {
            if now - s.last > 45 { servers.removeValue(forKey: key); continue }
            for c in s.pending where now >= c.stamp + 0.10 {
                result.append(Event(.ask(Slot(thread: c.thread, kind: .approval), "a\(c.id)"), c.stamp))
            }
            s.pending.removeAll { now >= $0.stamp + 0.10 }
            s.lastBlocked = s.lastBlocked.filter { now - $0.value <= 4 }
            servers[key] = s
        }
        return result
    }
}
