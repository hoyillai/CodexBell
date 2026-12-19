import AppKit
import SwiftUI

final class App: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private let pop = NSPopover()
    private let model = BellModel()
    private var importing = false
    private let location = InstallLocation(home: FileManager.default.homeDirectoryForCurrentUser)
    private var setup: NSWindow?
    private var installing = false

    private func window<Content:View>(_ view:Content,installer:Bool) {
        let host=NSHostingController(rootView:view)
        host.sizingOptions = [.preferredContentSize, .minSize]
        let w = NSWindow(contentViewController:host)
        w.styleMask = [.titled,.closable,.miniaturizable,.fullSizeContentView]
        w.title = installer ? "安装 Codex 小铃铛" : "Codex 小铃铛"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.setContentSize(host.view.fittingSize)
        w.center()
        setup = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    private func presentInstaller() {
        installing=true
        NSApp.setActivationPolicy(.regular)
        let view=InstallerView(location:location,upgrade:location.exists, proceed:install, cancel:{ NSApp.terminate(nil) })
        window(view,installer:true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        installing
    }
    private func install(_ login:Bool, _ hook:Bool, _ failed:@escaping (String)->Void) {
        let current = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier:InstallLocation.identifier)
        if others.contains(where: { $0.processIdentifier != current && !$0.isTerminated }) {
            failed("小铃铛已在运行。请先点击菜单栏铃铛，选择「… → 退出小铃铛」，再点更新。")
            return
        }
        setup?.standardWindowButton(.closeButton)?.isEnabled=false
        let source=Bundle.main.bundleURL, destination=location
        let report: (String)->Void = { [weak self] message in
            self?.setup?.standardWindowButton(.closeButton)?.isEnabled=true
            failed(message)
        }
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                let copy=try destination.place(source)
                DispatchQueue.main.async {
                    let configuration = NSWorkspace.OpenConfiguration()
                    configuration.createsNewApplicationInstance=true
                    configuration.activates=true
                    configuration.arguments=["--bell-welcome"] + (login ? ["--enable-login"] : []) + (hook ? ["--bell-hook"] : [])
                    NSWorkspace.shared.openApplication(at:copy.target,configuration:configuration) { app,err in
                        DispatchQueue.main.async {
                            guard let app, err == nil, app.processIdentifier != current else {
                                report(copy.launchFailed())
                                return
                            }
                            copy.finish()
                            NSApp.terminate(nil)
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async { report(error.localizedDescription) }
            }
        }
    }
    private func help(first:Bool, add:Bool) {
        pop.performClose(nil)
        if let current=setup, current.isVisible {
            current.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps:true)
            return
        }
        let config=ApprovalConfig(folder:location.codex)
        var configured=false, message=""
        do {
            if add { try config.set(true) }
            if config.hasHome { configured=try config.configured() }
        } catch { message=error.localizedDescription }
        model.refreshLogin()
        let view=GettingStartedView(model:model,config:config,first:first,done: { [weak self] in
            self?.setup?.close()
            self?.show()
        },configured:configured,message:message)
        window(view,installer:false)
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard location.isTarget(Bundle.main.bundleURL) else {
            if CommandLine.arguments.contains("--bell-welcome") {
                let alert=NSAlert()
                alert.messageText="请在个人「应用程序」中打开小铃铛"
                alert.informativeText="macOS 还在使用临时路径。请从访达打开 ~/Applications 中的副本。"
                alert.runModal()
                NSApp.terminate(nil)
            } else { presentInstaller() }
            return
        }
        NSApp.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.setAccessibilityLabel("Codex 小铃铛")
        pop.behavior = .transient
        pop.animates = true
        let host = NSHostingController(rootView: Panel(model:model))
        host.sizingOptions = [.preferredContentSize]
        pop.contentViewController = host
        model.onHelp = { [weak self] in self?.help(first:false,add:false) }
        model.onIconChange = { [weak self] in self?.icon() }
        model.onImport = { [weak self] active in
            self?.importing = active
            self?.pop.behavior = active ? .applicationDefined : .transient
        }
        icon()
        let args = CommandLine.arguments
        if args.contains("--diagnose") { model.enableAudit() }
        model.start()
        if args.contains("--enable-login") { model.setLogin(true) }
        if args.contains("--bell-welcome") {
            help(first:true,add:args.contains("--bell-hook"))
        } else if args.contains("--show") { show() }
    }
    private func icon() {
        let enabled = model.prefs.enabled
        let symbol = !enabled ? "bell.slash" : model.ringing ? "bell.fill" : model.info.waiting > 0 ? "bell.badge.fill" : "bell"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Codex 小铃铛")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "Codex 小铃铛 · " + (model.ringing ? "点一下停止本次播放" : enabled ? model.info.health : "提醒已暂停")
        item.button?.setAccessibilityLabel(model.ringing ? "停止本次提醒" : "Codex 小铃铛")
    }
    @objc private func toggle() {
        if model.ringing { model.stopAlerts(); return }
        if importing { return }
        if pop.isShown { pop.performClose(nil) } else { show() }
    }
    private func show() {
        guard let button = item.button else { return }
        model.refreshLogin()
        model.custom = Voice.custom()
        NSApp.activate(ignoringOtherApps:true)
        pop.show(relativeTo: button.bounds, of:button, preferredEdge:.minY)
        pop.contentViewController?.view.window?.makeKey()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let setup, setup.isVisible { setup.makeKeyAndOrderFront(nil) }
        else if !installing && !pop.isShown { show() }
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        model.audio.stopAll()
    }
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.run()
