import Darwin
import Foundation

/// No disk payload or polling of transcripts. Each write is much smaller than PIPE_BUF.
final class HookPipe {
    private let fd: Int32
    private var fragment = ""
    init?(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories:true,
                                                 attributes:[.posixPermissions:0o700])
        let path = directory.appendingPathComponent("events.pipe").path
        guard mkfifo(path,0o600) == 0 || errno == EEXIST else { return nil }
        let file = open(path,O_RDWR | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard file >= 0 else { return nil }
        var s = stat()
        guard fstat(file,&s) == 0, (s.st_mode & S_IFMT) == S_IFIFO,
              s.st_uid == getuid(), s.st_mode & 0o077 == 0 else { close(file); return nil }
        fd = file
    }
    deinit { close(fd) }
    func poll(now: Double) -> [Event] {
        var data = [UInt8](repeating:0,count:4096)
        let count = read(fd,&data,4096)
        guard count > 0 else { return [] }
        let chunks = (fragment + String(decoding:data.prefix(count),as:UTF8.self)).components(separatedBy:"\n")
        fragment = String((chunks.last ?? "").suffix(100))
        return chunks.dropLast().compactMap { line in
            let fields = line.split(separator:" ")
            guard fields.count == 2, UUID(uuidString:String(fields[0])) != nil,
                  let t = Double(fields[1]), abs(t-now) < 5 else { return nil }
            return Event(.ask(Slot(thread:String(fields[0]),kind:.approval),"hook-\(t)"),t)
        }
    }
}
