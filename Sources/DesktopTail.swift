import Foundation

// Fallback for events delivered to Desktop by remote hosts. The audio path is
// always local. The primary history/trace readers operate without these files.
final class DesktopTail {
    private let root: URL
    private let fm = FileManager.default
    private let formatter = ISO8601DateFormatter()
    private var cursors = [URL: UInt64]()
    private var nextScan = 0.0
    private var nextRead = 0.0
    private var started = 0.0
    private var requests = [String: (String, Double)]()
    private let needle = Data("[desktop-notifications] ".utf8)
    private let reply = Data("Sending server response id=".utf8)

    init(root: URL) {
        self.root = root
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    private func discover(_ now: Double) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy/MM/dd"
        var files = Set<URL>()
        for tz in [TimeZone.current, TimeZone(secondsFromGMT: 0)!] {
            f.timeZone = tz
            for seconds in [now,now-86400] {
                let folder = root.appendingPathComponent(f.string(from: Date(timeIntervalSince1970: seconds)))
                for file in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                    where file.pathExtension == "log" && file.lastPathComponent.contains("-t0-") {
                    files.insert(file)
                }
            }
        }
        cursors = cursors.filter { files.contains($0.key) }
        for file in files where cursors[file] == nil {
            guard let a = try? fm.attributesOfItem(atPath: file.path),
                  let size = a[.size] as? UInt64 else { continue }
            cursors[file] = started == 0 ? size : size > 65536 ? size - 65536 : 0
        }
        if started == 0 { started = now }
        nextScan = now + 10
    }

    func poll(now: Double) -> [Event] {
        guard now >= nextRead else { return [] }
        nextRead = now + 0.55
        if now >= nextScan { discover(now) }
        requests = requests.filter { now - $0.value.1 < 3600 }
        var result = [Event]()
        for (url, offset) in cursors {
            guard let a = try? fm.attributesOfItem(atPath: url.path),
                  let end = a[.size] as? UInt64, end != offset else { continue }
            guard let file = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? file.close() }
            var start = end < offset ? 0 : offset
            if end - start > 262144 { start = end - 262144 }
            do {
                try file.seek(toOffset: start)
                let data = try file.read(upToCount: 262144) ?? Data()
                guard let last = data.lastIndex(of: 10) else { continue }
                cursors[url] = start + UInt64(last + 1)
                guard data.range(of: needle) != nil || data.range(of: reply) != nil else { continue }
                for line in data[...last].split(separator: 10) where line.range(of: needle) != nil || line.range(of: reply) != nil {
                    if let e = parse(String(decoding: line.prefix(750), as: UTF8.self), now: now) { result.append(e) }
                }
            } catch { continue }
        }
        return result
    }

    func parse(_ line: String, now: Double) -> Event? {
        guard let time = formatter.date(from: String(line.prefix(24)))?.timeIntervalSince1970,
              time >= started, now - time < 15 else { return nil }
        func field(_ label: String) -> String? {
            guard let r = line.range(of: label + "=") else { return nil }
            let value = line[r.upperBound...].prefix(while: { !$0.isWhitespace })
            return value.isEmpty || value == "undefined" || value.count > 150 ? nil : String(value)
        }
        if line.contains("[host-app-server-manager] Sending server response id="), let id = field("id"),
           let (thread, _) = requests.removeValue(forKey: id) {
            return Event(.answer(Slot(thread: thread, kind: .approval)), time)
        }
        guard let thread = field("conversationId") else { return nil }
        if line.contains("[desktop-notifications] received turn-complete "), let turn = field("turnId") {
            return Event(.complete(thread, turn), time)
        }
        guard line.contains("[desktop-notifications] show notification ") else { return nil }
        switch field("kind") {
        case "question":
            return Event(.ask(Slot(thread: thread, kind: .question), "desktop\(time)"), time)
        case "permission","commandExecution","fileChange","elicitation","approval":
            if let id = field("requestId") { requests[id] = (thread, time) }
            return Event(.ask(Slot(thread: thread, kind: .approval), "desktop\(time)"), time)
        default: return nil
        }
    }
}
