import Foundation

private var n=0
func ok(_ value:Bool,_ text:String) {
    guard value else { fatalError("Failed: "+text) }
    n += 1
    print("PASS",n,text)
}
func rejected(_ title:String,_ block:() throws->Void) {
    do { try block(); fatalError("Expected refusal: "+title) }
    catch { ok(true,title) }
}
@main struct InstallTest {
    static func main() throws {
        let fm=FileManager.default
        let testDir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let loc=InstallLocation(home:testDir.appendingPathComponent("全新 用户 A"))
        let app=URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "dist/Codex 小铃铛.app")
        try fm.createDirectory(at:loc.home,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:testDir) }
        let config=ApprovalConfig(folder:loc.codex)
        let build=try loc.verifiedBuild(app)
        let first=try loc.place(app)
        ok(try loc.verifiedBuild(loc.target) == build,"copy to fresh home with non-ASCII path")
        let plist = try Data(contentsOf:loc.target.appendingPathComponent("Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from:plist,format:nil) as! [String:Any]
        ok(info["BellAuthor"] as? String == "Jiaxin Ni" && info["BellCoauthor"] as? String == "Larry H Lai",
           "installed app preserves author order")
        ok(info["BellCoauthorGitHub"] as? String == "hoyillai" && info["NSHumanReadableCopyright"] as? String == "© 2026 Larry H Lai",
           "profile and copyright stay separate from first author")
        ok(first.previous == nil && loc.isTarget(first.target),"identify installed path")
        first.finish()
        ok(!config.hasHome,"installation alone does not change Codex")
        rejected("missing Codex is handled without creating a profile") { try config.set(true) }
        try fm.createDirectory(at:loc.codex,withIntermediateDirectories:true)
        let marker=loc.codex.appendingPathComponent("config.toml")
        let data=Data("notify = [\"preserve-me\"]".utf8)
        try data.write(to:marker)
        ok(try config.set(true),"first hook addition")
        ok(try config.configured(),"detect own hook")
        let file=try Data(contentsOf:config.url)
        let template=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:"hooks.json"))) as! NSDictionary
        let user=try JSONSerialization.jsonObject(with:file) as! NSDictionary
        ok((user["hooks"] as! NSDictionary).isEqual(template["hooks"]!),"installed hook matches CLI-tested template")
        ok(try !config.set(true),"repeat hook addition is a no-op")
        ok(try Data(contentsOf:config.url)==file,"no change on reinstall")
        ok(try Data(contentsOf:marker)==data,"notify and config.toml untouched")
        let changed=try loc.place(app)
        ok(changed.previous != nil,"update stages old copy")
        _=changed.launchFailed()
        ok(try loc.verifiedBuild(loc.target) == build,"rollback on failed launch")
        let next=try loc.place(app)
        next.finish()
        ok(!fm.fileExists(atPath:next.previous!.path),"update leaves one app")
        let other=Data(#"{"description":"other","hooks":{"PermissionRequest":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo other"}]}],"Stop":[{"hooks":[{"type":"command","command":"echo keep"}]}]}}"#.utf8)
        try other.write(to:config.url)
        try config.set(true)
        let merged=try JSONSerialization.jsonObject(with:Data(contentsOf:config.url)) as! [String:Any]
        let groups=merged["hooks"] as! [String:[Any]]
        ok(groups["PermissionRequest"]?.count==2 && groups["Stop"]?.count==1,"preserve existing approvals and Stop")
        let backups=try fm.contentsOfDirectory(at:loc.codex,includingPropertiesForKeys:nil).filter { $0.pathExtension=="bak" }
        ok(try backups.count==1 && Data(contentsOf:backups[0])==other,"saved original bytes before modifying")
        try config.set(false)
        let after=try JSONSerialization.jsonObject(with:Data(contentsOf:config.url)) as! NSDictionary
        ok(try after.isEqual(JSONSerialization.jsonObject(with:other)),"removal preserves unrelated entries")
        for s in ["{invalid", #"{"hooks":{"PermissionRequest":42}}"#, #"{"hooks":{"PermissionRequest":[{"hooks":[{"command":"/other/Contents/Helpers/BellHook"}]}]}}"#] {
            let bad=Data(s.utf8)
            try bad.write(to:config.url)
            rejected("malformed or conflicting configuration rejected") { try config.set(true) }
            ok(try Data(contentsOf:config.url)==bad,"conflict leaves bytes untouched")
        }
        try fm.removeItem(at:config.url)
        try fm.createSymbolicLink(at:config.url,withDestinationURL:marker)
        rejected("symlink config rejected") { try config.set(true) }
        ok(try Data(contentsOf:marker)==data,"link target untouched")
        let path=loc.applications.appendingPathComponent("bad.app")
        try fm.copyItem(at:app,to:path)
        try Data("not sound".utf8).write(to:path.appendingPathComponent("Contents/Resources/piano.wav"))
        rejected("reject broken app signature") { _=try loc.place(path) }
        ok(try loc.verifiedBuild(loc.target)==build,"protected working version")
        let foreign=InstallLocation(home:testDir.appendingPathComponent("other user"))
        try fm.createDirectory(at:foreign.applications,withIntermediateDirectories:true)
        try data.write(to:foreign.target)
        rejected("foreign file at destination rejected") { _=try foreign.place(app) }
        ok(try Data(contentsOf:foreign.target)==data,"foreign file untouched")
        print("Installation checks passed:",n)
    }
}
