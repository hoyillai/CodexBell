import Darwin
import Foundation

// Background observer. Codex receives no output, even if this process has no listener.
struct Input: Decodable {
    let hook_event_name: String
    let session_id: String
    let turn_id: String?
}
func emit() {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard let event = try? JSONDecoder().decode(Input.self, from: data),
          event.hook_event_name == "PermissionRequest", let id = UUID(uuidString:event.session_id) else { return }
    let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/CodexBell/events.pipe")
    let fd = open(file.path,O_WRONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
    guard fd >= 0 else { return }
    defer { close(fd) }
    var s = stat()
    guard fstat(fd,&s) == 0, (s.st_mode & S_IFMT) == S_IFIFO, s.st_uid == getuid() else { return }
    let stamp = Date().timeIntervalSince1970
    let line = "\(id.uuidString.lowercased()) \(stamp)\n"
    signal(SIGPIPE,SIG_IGN)
    _ = line.withCString { write(fd, $0, strlen($0)) }
}
emit()
