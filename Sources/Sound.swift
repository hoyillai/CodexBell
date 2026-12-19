import AVFoundation
import Foundation

struct Voice: Identifiable {
    let id: String
    let name: String
    static let voices = [
        Voice(id: "bell", name: "清脆铃声"), Voice(id: "piano", name: "柔和钢琴"),
        Voice(id: "drop", name: "水滴"), Voice(id: "signal", name: "明亮和弦")
    ]
    static let system = ["Glass","Ping","Tink","Hero","Pop","Bottle","Submarine","Blow","Purr","Frog","Basso","Funk","Morse","Sosumi"]
        .map { Voice(id: "mac:" + $0, name: $0) }.filter { FileManager.default.fileExists(atPath: $0.url(short: false).path) }
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CodexBell/Sounds")
    }
    static func custom() -> [Voice] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .filter { !$0.hasDirectoryPath }
            .map { Voice(id: "file:" + $0.lastPathComponent, name: $0.deletingPathExtension().lastPathComponent) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func url(short: Bool) -> URL {
        if id.hasPrefix("mac:") {
            return URL(fileURLWithPath: "/System/Library/Sounds/").appendingPathComponent(String(id.dropFirst(4)) + ".aiff")
        }
        if id.hasPrefix("file:") {
            return Voice.folder.appendingPathComponent(URL(fileURLWithPath: String(id.dropFirst(5))).lastPathComponent)
        }
        return Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/").appendingPathComponent(id + (short ? "-short" : "") + ".wav")
    }
    static func importAudio(_ url: URL) throws -> Voice {
        let player = try AVAudioPlayer(contentsOf: url)
        guard player.duration > 0.05, player.prepareToPlay() else { throw CocoaError(.fileReadCorruptFile) }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var dest = folder.appendingPathComponent(url.lastPathComponent)
        var i = 1
        while fm.fileExists(atPath: dest.path) {
            i += 1
            dest = folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent + " \(i)." + url.pathExtension)
        }
        try fm.copyItem(at: url, to: dest)
        return Voice(id: "file:" + dest.lastPathComponent, name: dest.deletingPathExtension().lastPathComponent)
    }
}

final class Sound {
    struct Playing {
        let player: AVAudioPlayer
        let cue: Cue
        let start: Double
    }
    private(set) var streams = [String: Playing]()
    var status: ((String) -> Void)?
    var onChange: (() -> Void)?
    var onError: ((String) -> Void)?
    private var clock: Double { ProcessInfo.processInfo.systemUptime }
    func play(_ cue: Cue, id: String, prefs: Preferences) {
        let key = prefs.sound(cue)
        let voice = Voice(id: key, name: key)
        var player = try? AVAudioPlayer(contentsOf: voice.url(short: cue == .question))
        if player == nil {
            onError?("声音文件不可用，已换用清脆铃声")
            player = try? AVAudioPlayer(contentsOf: Voice.voices[0].url(short: cue == .question))
        }
        guard let audio = player else { onError?("声音文件无法打开"); return }
        stop(id)
        if id != "preview" { stop("preview") }
        audio.volume = Float(prefs.volume)
        audio.numberOfLoops = -1
        guard audio.prepareToPlay(), audio.play() else {
            onError?("播放失败，请检查音频输出设备")
            status?("play-failed \(cue.rawValue)"); return
        }
        let duration = max(0.2, min(prefs.duration(cue), 30))
        streams[id] = Playing(player: audio, cue: cue, start: clock)
        status?("start \(cue.rawValue) planned=\(duration) active=\(audio.isPlaying)")
        onChange?()
        let fade = min(0.14, duration * 0.25)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration - fade) { [weak self, weak audio] in
            guard let audio, self?.streams[id]?.player === audio else { return }
            audio.setVolume(0, fadeDuration: fade)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self, weak audio] in
            guard let audio, self?.streams[id]?.player === audio else { return }
            self?.stop(id)
        }
    }
    func volume(_ level: Double) {
        for item in streams.values { item.player.volume = Float(level) }
    }
    func stop(_ id: String) {
        guard let item = streams.removeValue(forKey: id) else { return }
        let elapsed = String(format: "%.3f", clock - item.start)
        let position = String(format: "%.3f", item.player.currentTime)
        status?("stop \(item.cue.rawValue) elapsed=\(elapsed) position=\(position) active=\(item.player.isPlaying)")
        item.player.stop()
        onChange?()
    }
    func stopAll() { for key in Array(streams.keys) { stop(key) } }
}
