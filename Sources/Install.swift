import Foundation
import Darwin

struct InstallProblem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Only the current user's Applications directory is used. Never copy the workspace.
struct InstallLocation {
    static let identifier = "local.hongyi.CodexBell"
    let home: URL
    let fm = FileManager.default
    var applications: URL { home.appendingPathComponent("Applications", isDirectory:true) }
    var target: URL { applications.appendingPathComponent("Codex 小铃铛.app", isDirectory:true) }
    var codex: URL { home.appendingPathComponent(".codex",isDirectory:true) }
    var exists: Bool { fm.fileExists(atPath:target.path) }
    func isTarget(_ url: URL) -> Bool {
        url.resolvingSymlinksInPath().standardizedFileURL.path == target.resolvingSymlinksInPath().standardizedFileURL.path
    }
    func verifiedBuild(_ url: URL) throws -> Int {
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf:plist),
              let info = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              info["CFBundleIdentifier"] as? String == Self.identifier,
              info["CFBundleExecutable"] as? String == "CodexBell",
              let build = Int(info["CFBundleVersion"] as? String ?? ""),
              fm.isExecutableFile(atPath:url.appendingPathComponent("Contents/MacOS/CodexBell").path),
              fm.isExecutableFile(atPath:url.appendingPathComponent("Contents/Helpers/BellHook").path)
        else { throw InstallProblem("发现同名文件或应用不完整。请在个人「应用程序」中检查后重试。") }
        let check = Process()
        check.executableURL = URL(fileURLWithPath:"/usr/bin/codesign")
        check.arguments = ["--verify","--strict","--deep","--all-architectures",url.path]
        check.standardError = FileHandle.nullDevice
        try check.run()
        check.waitUntilExit()
        guard check.terminationStatus == 0 else {
            throw InstallProblem("应用完整性检查失败。请重新获取完整安装包。")
        }
        return build
    }

    /// Stage on the same filesystem. Keep the previous version until launch succeeds.
    func place(_ source: URL) throws -> InstalledCopy {
        try fm.createDirectory(at:applications,withIntermediateDirectories:true)
        guard !isTarget(source), (try? fm.destinationOfSymbolicLink(atPath:target.path)) == nil else {
            throw InstallProblem("当前路径已在使用，无法覆盖。请从个人「应用程序」打开小铃铛。")
        }
        let stage = applications.appendingPathComponent(".CodexBell-\(UUID().uuidString).app")
        let upgrade = exists
        do {
            try fm.copyItem(at:source,to:stage)
            let build = try verifiedBuild(stage)
            if upgrade {
                guard try verifiedBuild(target) <= build else {
                    throw InstallProblem("已安装更高版本。请直接打开个人「应用程序」里的小铃铛。")
                }
                guard renamex_np(stage.path,target.path,UInt32(RENAME_SWAP)) == 0 else {
                    throw InstallProblem("无法替换旧版。请退出小铃铛后重试。")
                }
            } else {
                guard renamex_np(stage.path,target.path,UInt32(RENAME_EXCL)) == 0 else {
                    throw InstallProblem("无法安装到个人「应用程序」。请检查写入权限和磁盘空间。")
                }
            }
            return InstalledCopy(target:target,previous:upgrade ? stage : nil)
        } catch {
            try? fm.removeItem(at:stage)
            throw error
        }
    }
}

struct InstalledCopy {
    let target: URL
    let previous: URL?
    func finish() { if let previous { try? FileManager.default.removeItem(at:previous) } }
    func launchFailed() -> String {
        if let previous {
            if renamex_np(previous.path,target.path,UInt32(RENAME_SWAP)) == 0 {
                try? FileManager.default.removeItem(at:previous)
                return "新版没有启动，已恢复原来的应用。请查看系统提示。"
            }
            return "未能回退。旧版仍在 \(previous.path)"
        }
        return "文件已安装。请在个人「应用程序」中打开小铃铛，并查看 macOS 的提示。"
    }
}

struct ApprovalConfig {
    typealias Object = [String:Any]
    static let command = #""$HOME/Applications/Codex 小铃铛.app/Contents/Helpers/BellHook""#
    let folder: URL
    let fm = FileManager.default
    var url: URL { folder.appendingPathComponent("hooks.json") }
    var hasHome: Bool {
        var directory: ObjCBool = false
        return fm.fileExists(atPath:folder.path,isDirectory:&directory) && directory.boolValue
    }
    private var group: Object {
        ["hooks":[["type":"command","command":Self.command,"async":true,"timeout":3] as Object]]
    }
    private var invalid: InstallProblem {
        InstallProblem("现有 hooks.json 格式无法安全合并，已保留原文件。基础提醒仍可使用。")
    }
    private func parse() throws -> (Data?,Object,Object,[Object],Int?) {
        guard hasHome else { throw InstallProblem("请先在这台 Mac 上运行一次本地 Codex，再回来设置。") }
        guard (try? fm.destinationOfSymbolicLink(atPath:url.path)) == nil else {
            throw InstallProblem("hooks.json 是链接。为保护原配置，小铃铛没有改写它。")
        }
        guard fm.fileExists(atPath:url.path) else { return (nil,[:],[:],[],nil) }
        let attrs=try fm.attributesOfItem(atPath:url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              (attrs[.size] as? NSNumber)?.intValue ?? Int.max <= 4_194_304 else { throw invalid }
        let raw = try Data(contentsOf:url)
        guard let doc = try? JSONSerialization.jsonObject(with:raw) as? Object,
              let hooks = (doc["hooks"] ?? Object()) as? Object,
              let groups = (hooks["PermissionRequest"] ?? [Object]()) as? [Object] else { throw invalid }
        var existing: Int?
        for (i,g) in groups.enumerated() {
            guard let items = g["hooks"] as? [Object] else { throw invalid }
            for item in items where (item["command"] as? String)?.contains("Contents/Helpers/BellHook") == true {
                guard NSDictionary(dictionary:g).isEqual(to:group), existing == nil else {
                    throw InstallProblem("发现其他版本的 BellHook，已保留原配置。请先在 Codex 中核对，避免重复提醒。")
                }
                existing = i
            }
        }
        return (raw,doc,hooks,groups,existing)
    }
    func configured() throws -> Bool { try parse().4 != nil }

    /// Only modify our exact group, back up preexisting JSON and reject conflicting edits.
    @discardableResult func set(_ on: Bool) throws -> Bool {
        let (old,doc0,hooks0,groups0,index) = try parse()
        guard on != (index != nil) else { return false }
        var doc=doc0, hooks=hooks0, groups=groups0
        if let index { groups.remove(at:index) } else { groups.append(group) }
        if groups.isEmpty { hooks.removeValue(forKey:"PermissionRequest") } else { hooks["PermissionRequest"]=groups }
        doc["hooks"]=hooks
        let data=try JSONSerialization.data(withJSONObject:doc,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
        let tmp=folder.appendingPathComponent(".bell-\(UUID().uuidString).tmp")
        defer { try? fm.removeItem(at:tmp) }
        func privateFile(_ contents:Data, at path:URL) throws {
            let fd = open(path.path,O_CREAT|O_EXCL|O_WRONLY|O_NOFOLLOW,0o600)
            guard fd >= 0 else { throw InstallProblem("无法保存配置，请检查 .codex 的写入权限。") }
            let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            try handle.write(contentsOf:contents)
            try handle.synchronize()
            try handle.close()
        }
        try privateFile(data,at:tmp)
        if let old {
            let backup=folder.appendingPathComponent("hooks.json.bell-\(UUID().uuidString).bak")
            try privateFile(old,at:backup)
            guard (try? fm.destinationOfSymbolicLink(atPath:url.path)) == nil,
                  (try? Data(contentsOf:url)) == old, rename(tmp.path,url.path)==0 else {
                throw InstallProblem("配置发生变化或无法写入。请稍后重试。")
            }
        } else if renamex_np(tmp.path,url.path,UInt32(RENAME_EXCL)) != 0 {
            throw InstallProblem("配置正在被其他程序修改，请重试。")
        }
        return true
    }
}
