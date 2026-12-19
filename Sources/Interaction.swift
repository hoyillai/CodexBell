import AppKit

/// Samples carry only activity totals, never key codes, characters, or coordinates.
struct InteractionSample {
    let time: TimeInterval
    let inputs: [UInt32]?    // nil outside the Codex desktop app
    var clickAge: TimeInterval = .infinity

    static func current() -> Self {
        let now = ProcessInfo.processInfo.systemUptime
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.openai.codex" else {
            return Self(time: now, inputs: nil)
        }
        let counts = [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
            .map { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) }
        let age = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        return Self(time: now, inputs: counts, clickAge: age)
    }

    func interacted(since previous: Self) -> Bool {
        guard let inputs else { return false }
        if let prior = previous.inputs { return inputs != prior }
        // A click may bring the Codex window forward. Ignore keystrokes from the
        // other application and focus changes without any click.
        return clickAge >= 0 && clickAge < min(0.18, time - previous.time)
    }
}

/// Main queue only. Armed for the lifetime of automatic sounds, never for previews.
/// Keep a separate baseline for each player so an older input cannot cut a new cue.
final class InteractionWatcher {
    private let sample: () -> InteractionSample
    private var baselines = [String: InteractionSample]()
    private var timer: DispatchSourceTimer?
    var onInteraction: ((String) -> Void)?
    var isWatching: Bool { timer != nil }

    init(sample: @escaping () -> InteractionSample = InteractionSample.current) {
        self.sample = sample
    }

    func watch(_ ids: Set<String>) {
        baselines = baselines.filter { ids.contains($0.key) }
        guard !ids.isEmpty else {
            timer?.cancel()
            timer = nil
            return
        }
        let new = ids.subtracting(baselines.keys)
        if !new.isEmpty {
            let initial = sample()
            for id in new { baselines[id] = initial }
        }
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + .milliseconds(90), repeating: .milliseconds(90), leeway: .milliseconds(10))
        source.setEventHandler { [weak self] in self?.check() }
        timer = source
        source.resume()
    }

    func check() {
        guard !baselines.isEmpty else { return }
        let current = sample()
        let stop = baselines.compactMap { current.interacted(since: $0.value) ? $0.key : nil }
        for id in baselines.keys { baselines[id] = current }
        // Stopping a player can synchronously disarm this watcher.
        for id in stop { onInteraction?(id) }
    }

    deinit { timer?.cancel() }
}
