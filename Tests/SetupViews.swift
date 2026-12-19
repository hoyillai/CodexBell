import AppKit
import SwiftUI

@main struct SetupViews {
    static func picture<V:View>(_ content:V,_ name:String, _ appearance:NSAppearance.Name = .aqua) throws {
        let host=NSHostingController(rootView:content.background(Color(nsColor:.windowBackgroundColor)))
        host.sizingOptions = [.preferredContentSize,.minSize]
        let w=NSWindow(contentViewController:host)
        w.styleMask = [.titled,.closable,.miniaturizable,.fullSizeContentView]
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.appearance = NSAppearance(named:appearance)
        w.isReleasedWhenClosed=false
        w.setContentSize(host.view.fittingSize)
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        RunLoop.main.run(until:Date().addingTimeInterval(0.33))
        host.view.layoutSubtreeIfNeeded()
        let frame=host.view.bounds
        print(name,frame, "fitting",host.view.fittingSize)
        guard frame.width >= 360, frame.height > 300, frame.height < 690,
            let rep=host.view.bitmapImageRepForCachingDisplay(in:frame) else {fatalError("layout")}
        host.view.cacheDisplay(in:frame,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/\(name).png"))
        w.close()
    }
    static func main() throws {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        let location=InstallLocation(home:FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let view=InstallerView(location:location,upgrade:false,proceed:{ _,_,_ in },cancel:{})
        try picture(view,"install")
        let model=BellModel()
        model.login=true
        model.info=MonitorStatus(health:"正在监听",active:0,waiting:0)
        let welcome=GettingStartedView(model:model,config:ApprovalConfig(folder:location.codex),first:true,done:{},configured:true,message:"")
        try picture(welcome,"welcome")
        try picture(Panel(model:model),"new-panel")
        try picture(Panel(model:model),"panel-dark",.darkAqua)
        try picture(view,"install-dark",.darkAqua)
        model.info.health="暂时无法读取任务记录"
        try picture(GettingStartedView(model:model,config:ApprovalConfig(folder:location.codex),first:true,done:{},configured:false,message:"请先在这台 Mac 上运行一次本地 Codex，再回来设置。"),"no-codex")
    }
}
