import Foundation

enum Cue: String, CaseIterable, Codable {
    case question, timeout, complete
    var title: String {
        switch self {
        case .question: return "等待回应"
        case .timeout: return "超时未回应"
        case .complete: return "任务完成"
        }
    }
    var symbol: String {
        switch self {
        case .question: return "bubble.left.and.bubble.right.fill"
        case .timeout: return "timer"
        case .complete: return "checkmark.circle.fill"
        }
    }
}

struct Preferences: Codable {
    var enabled = true
    var shortEnabled = true
    var longEnabled = true
    var completeEnabled = true
    var shortSound = "bell"
    var longSound = "signal"
    var completeSound = "piano"
    var delay: Double = 6
    var shortDuration: Double = 0.7
    var longDuration: Double = 5
    var volume: Double = 0.6
    // nil in settings saved before 1.2. Preserve all saved sounds/timings on upgrade.
    private var stopOnInput: Bool? = nil
    var stopOnInteraction: Bool {
        get { stopOnInput ?? true }
        set { stopOnInput = newValue }
    }

    func allows(_ cue: Cue) -> Bool {
        enabled && (cue == .question ? shortEnabled : cue == .timeout ? longEnabled : completeEnabled)
    }
    func sound(_ cue: Cue) -> String {
        switch cue {
        case .question: return shortSound
        case .timeout: return longSound
        case .complete: return completeSound
        }
    }
    func duration(_ cue: Cue) -> Double { cue == .question ? shortDuration : longDuration }
}

enum RequestType: Hashable { case question, approval }
struct Slot: Hashable {
    var thread: String
    var kind: RequestType
}
enum Signal {
    case ask(Slot, String)
    case answer(Slot)
    case toolEnded(String, Double)
    case cancel(String)
    case complete(String, String)
}
struct Event {
    let signal: Signal
    let at: Double
    init(_ signal: Signal, _ at: Double) { self.signal = signal; self.at = at }
}
enum Effect: Equatable {
    case play(Cue, String)
    case hush(String)
    case stopAll
}

// All timestamps are seconds since 1970. The caller drains input *before* checking deadlines.
struct Engine {
    private struct Wait {
        let id: String
        let at: Double
        let alerted: Double
        var warned: Bool
    }
    private struct Completion {
        let thread: String
        let at: Double
    }
    private var waits = [Slot: Wait]()
    private var finishes = [String: Completion]()
    // Keep only a short-lived handle for stopping the right conversation's
    // completion cue if a follow-up arrives, including from a different client.
    private var sounded = [String: Completion]()
    private var seen = [String: Double]()
    private var lastResponse = [Slot: Double]()
    var waiting: Int { Set(waits.keys.map(\.thread)).count }
    var needsTimer: Bool { !finishes.isEmpty || waits.values.contains { !$0.warned } }
    private var ended = [String: [(Double, Double)]]()
    private var wasEnabled = true

    mutating func update(_ events: [Event], now: Double, settings p: Preferences) -> [Effect] {
        var output = [Effect]()
        var dings = [(Slot, String)]()
        defer { wasEnabled = p.enabled }
        guard p.enabled else {
            waits.removeAll(); finishes.removeAll(); sounded.removeAll()
            return wasEnabled ? [.stopAll] : []
        }
        if !p.completeEnabled { finishes.removeAll(); sounded.removeAll() }
        if !sounded.isEmpty { sounded = sounded.filter { now - $0.value.at < 30 } }
        if !p.longEnabled && !p.shortEnabled {
            output += waits.values.map { .hush($0.id) }
            waits.removeAll()
        }
        func answer(_ slot: Slot, at: Double) {
            lastResponse[slot] = max(lastResponse[slot] ?? 0, at)
            if let current = waits[slot], current.at <= at {
                waits.removeValue(forKey: slot)
                output.append(.hush(current.id))
            }
        }
        for e in events.sorted(by: { $0.at < $1.at }) {
            switch e.signal {
            case .ask(let slot, let token):
                let id = slot.thread + "/" + token
                guard p.shortEnabled || p.longEnabled, e.at > (lastResponse[slot] ?? 0),
                      seen[id] == nil, now - e.at < 15 else { continue }
                seen[id] = now
                // An approval from a delayed log batch may already have finished.
                if slot.kind == .approval, ended[slot.thread]?.contains(where: {
                    abs($0.0 - e.at) < 0.7 && $0.1 >= e.at - 0.05
                }) == true { continue }
                // Two independent feeds can describe the same on-screen request.
                if let existing = waits[slot] {
                    if e.at - existing.at < 1.25 { continue }
                    output.append(.hush(existing.id))
                }
                waits[slot] = Wait(id: id, at: e.at, alerted: now, warned: !p.longEnabled)
                if p.shortEnabled { dings.append((slot, id)) }
            case .toolEnded(let thread, let started):
                let slot = Slot(thread: thread, kind: .approval)
                ended[thread, default: []].append((started, e.at))
                ended[thread] = Array((ended[thread] ?? []).suffix(30))
                if let current = waits[slot], abs(current.at - started) < 0.7 {
                    answer(slot, at: e.at)
                }
            case .answer(let slot):
                answer(slot, at: e.at)
                if slot.kind == .question {
                    for (id, cue) in sounded where cue.thread == slot.thread && e.at >= cue.at {
                        output.append(.hush(id))
                        sounded.removeValue(forKey: id)
                    }
                }
            case .cancel(let thread), .complete(let thread, _):
                for kind in [RequestType.approval, .question] {
                    answer(Slot(thread: thread, kind: kind), at: e.at)
                }
                if case let .complete(_, turn) = e.signal {
                    let id = "finish/" + thread + "/" + turn
                    if p.completeEnabled && seen[id] == nil && now - e.at < 15 {
                        seen[id] = now
                        finishes[id] = Completion(thread: thread, at: e.at)
                    }
                }
            }
        }
        for (slot, id) in dings where waits[slot]?.id == id {
            output.append(.play(.question, id))
        }
        for (slot, wait) in waits {
            if !p.longEnabled { waits[slot]?.warned = true }
            if now - wait.at > 86_400 { waits.removeValue(forKey: slot); continue }
            if p.longEnabled && !wait.warned && now >= wait.alerted + p.delay {
                waits[slot]?.warned = true
                if now - wait.alerted - p.delay < 10 { output.append(.play(.timeout, wait.id)) }
            }
        }
        for (id, f) in finishes where now >= f.at + 2 {
            finishes.removeValue(forKey: id)
            if now - f.at < 12 {
                sounded[id] = f
                output.append(.play(.complete, id))
            }
        }
        if ended.count > 64 { ended = ended.filter { now - ($0.value.last?.1 ?? 0) < 30 } }
        if seen.count > 128 { seen = seen.filter { now - $0.value < 180 } }
        if lastResponse.count > 128 { lastResponse = lastResponse.filter { now - $0.value < 180 } }
        return output
    }
}
