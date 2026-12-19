import AppKit
import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

struct MonitorStatus: Equatable {
    var health = "正在连接"
    var active = 0
    var waiting = 0
}

// Serialized processing prevents a database read racing the timeout on the main run loop.
final class Monitor {
    private let queue = DispatchQueue(label: "local.codexbell.monitor", qos: .userInitiated)
    private let reader: Reader
    private var engine = Engine()
    private var prefs: Preferences
    private var last = MonitorStatus()
    private var timer: DispatchSourceTimer?
    var receive: (([Effect], MonitorStatus, [String]) -> Void)?
    init(settings: Preferences, home: URL, logs: URL?) {
        prefs = settings
        reader = Reader(home: home, desktopRoot: logs, pipe: HookPipe(directory: Voice.folder.deletingLastPathComponent()))
    }
    func configure(_ settings: Preferences) { queue.async { self.prefs = settings; self.tick() } }
    func start() {
        let source = DispatchSource.makeTimerSource(queue: queue)
        timer = source
        source.schedule(deadline: .now(), repeating: .milliseconds(175), leeway: .milliseconds(24))
        source.setEventHandler { [weak self] in autoreleasepool { self?.tick() } }
        source.resume()
    }
    deinit { timer?.cancel() }
    private func tick() {
        let now = Date().timeIntervalSince1970
        let events = reader.poll(now: now)
        let effects = engine.update(events, now: now, settings: prefs)
        let info = MonitorStatus(health: reader.health, active: reader.active, waiting: engine.waiting)
        guard info != last || !effects.isEmpty || !events.isEmpty else { return }
        var summary = [String]()
        for event in events {
            switch event.signal {
            case .ask(let s, let key): summary.append((key.hasPrefix("hook-") ? "hook " : "request ") + String(describing:s.kind))
            case .answer(let s): summary.append("answer \(s.kind)")
            case .complete: summary.append("completed")
            case .cancel, .toolEnded: break
            }
        }
        if info != last { summary.append("monitor \(info.health) active=\(info.active) waiting=\(info.waiting)") }
        last = info
        let details = summary
        DispatchQueue.main.async { [weak self] in self?.receive?(effects, info, details) }
    }
}

final class BellModel: ObservableObject {
    static let defaultsKey = "settings.v1"
    @Published var prefs: Preferences {
        didSet {
            if let data = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(data, forKey: Self.defaultsKey) }
            if oldValue.volume != prefs.volume { audio.volume(prefs.volume) }
            for (key, item) in audio.streams where key != "preview" && !prefs.allows(item.cue) { audio.stop(key) }
            if !prefs.enabled && oldValue.enabled { audio.stopAll() }
            if prefs.stopOnInteraction != oldValue.stopOnInteraction { updateInteraction() }
            monitor?.configure(prefs)
            onIconChange?()
        }
    }
    @Published var info = MonitorStatus()
    @Published var playing: Cue?
    @Published var custom = Voice.custom()
    @Published var login = false
    @Published var problem = ""
    @Published var recent = [String]()
    var onHelp: (() -> Void)?
    var onIconChange: (() -> Void)?
    var onImport: ((Bool) -> Void)?
    let audio = Sound()
    private let interaction: InteractionWatcher
    private var alertIDs: Set<String> { Set(audio.streams.keys).subtracting(["preview"]) }
    var ringing: Bool { !alertIDs.isEmpty }
    private var monitor: Monitor?
    private var audit: FileHandle?
    private var auditUntil = Date.distantPast
    private let timestamp = ISO8601DateFormatter()
    private let time = DateFormatter()
    init(interaction: InteractionWatcher = InteractionWatcher()) {
        self.interaction = interaction
        prefs = UserDefaults.standard.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
        time.dateFormat = "HH:mm:ss"
        timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        audio.onError = { [weak self] message in self?.problem = message }
        audio.onChange = { [weak self] in
            guard let self else { return }
            playing = audio.streams["preview"]?.cue ?? audio.streams.values.first?.cue
            updateInteraction()
            onIconChange?()
        }
        interaction.onInteraction = { [weak self] id in self?.audio.stop(id) }
        audio.status = { [weak self] line in self?.record(line) }
    }
    private func updateInteraction() {
        interaction.watch(prefs.stopOnInteraction ? alertIDs : [])
    }
    // Silence is not a response. No event is sent to the engine or Codex.
    func stopAlerts() {
        for id in alertIDs { audio.stop(id) }
    }
    // Only an explicit diagnostic launch records event types, timing and playback state.
    func enableAudit() {
        let dir = Voice.folder.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("playback-check.log")
        try? Data().write(to: url, options: .atomic)
        audit = try? FileHandle(forWritingTo: url)
        auditUntil = Date().addingTimeInterval(1200)
        record("started")
    }
    func record(_ message: String) {
        guard let file = audit else { return }
        guard Date() < auditUntil else { try? file.close(); audit = nil; return }
        try? file.write(contentsOf: Data((timestamp.string(from: Date()) + " " + message + "\n").utf8))
    }
    func start() {
        let root = FileManager.default.homeDirectoryForCurrentUser
        let monitor = Monitor(settings: prefs, home: root.appendingPathComponent(".codex"),
                              logs: root.appendingPathComponent("Library/Logs/com.openai.codex"))
        self.monitor = monitor
        monitor.receive = { [weak self] effects, state, lines in
            guard let self else { return }
            for line in lines { record(line) }
            if info != state { info = state; onIconChange?() }
            apply(effects)
        }
        monitor.start()
        refreshLogin()
    }
    func apply(_ effects: [Effect]) {
        for effect in effects {
            switch effect {
            case .play(let cue, let id):
                guard prefs.allows(cue) else { continue }
                audio.play(cue, id: id, prefs: prefs)
                recent.insert(time.string(from: Date()) + "  " + cue.title, at: 0)
                recent = Array(recent.prefix(8))
            case .hush(let id): audio.stop(id)
            case .stopAll: audio.stopAll()
            }
        }
    }
    func refreshLogin() {
        let state = SMAppService.mainApp.status
        login = state == .enabled
        if state == .requiresApproval { problem = "请在系统设置的「登录项」中允许启动" }
        record("login status=\(state.rawValue) enabled=\(login)")
    }
    func setLogin(_ value: Bool) {
        problem = ""
        do {
            let app = SMAppService.mainApp
            if value && app.status != .enabled { try app.register() }
            if !value && app.status != .notRegistered { try app.unregister() }
        } catch {
            problem = "无法更改登录项，请检查系统设置"
            record("login error=\((error as NSError).code)")
        }
        refreshLogin()
    }
    func select(_ voice: Voice, for cue: Cue) {
        switch cue {
        case .question: prefs.shortSound = voice.id
        case .timeout: prefs.longSound = voice.id
        case .complete: prefs.completeSound = voice.id
        }
    }
    func audition(_ cue: Cue) {
        if playing == cue {
            for (id,item) in audio.streams where item.cue == cue { audio.stop(id) }
        } else {
            audio.play(cue, id: "preview", prefs: prefs)
        }
    }
    func choose(_ cue: Cue) {
        onImport?(true)
        defer { onImport?(false) }
        let open = NSOpenPanel()
        open.allowedContentTypes = [.audio]
        open.title = "为「\(cue.title)」选择声音"
        open.prompt = "导入"
        open.allowsMultipleSelection = false
        open.canChooseDirectories = false
        if open.runModal() == .OK, let url = open.url {
            do {
                let voice = try Voice.importAudio(url)
                custom = Voice.custom()
                select(voice, for: cue)
                problem = ""
                auditionIfNeeded(cue)
            } catch { problem = "无法导入，请尝试 MP3、WAV、M4A 或 AIFF" }
        }
    }
    private func auditionIfNeeded(_ cue: Cue) {
        audio.play(cue, id: "preview", prefs: prefs)
    }
}
