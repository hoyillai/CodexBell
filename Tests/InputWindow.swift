import AppKit

// Isolated focus target for exercising the same aggregate event counters as the app.
// Launch this test from Finder or Launch Services. It never opens a Codex conversation.
@main final class InputWindow: NSObject, NSApplicationDelegate {
    let status = NSTextField(labelWithString:"")
    let detection = NSTextField(labelWithString:"")
    let local = NSButton(checkboxWithTitle:"用测试窗口收到的事件验证停声逻辑", target:nil, action:nil)
    let focus = NSTextField(labelWithString:"")
    let field = NSTextField(string:"")
    let window = NSWindow(contentRect:NSMakeRect(0,0,420,252),styleMask:[.titled,.closable], backing:.buffered,defer:false)
    lazy var watcher = InteractionWatcher { [unowned self] in
        let current = InteractionSample.current()
        guard self.local.state == .on, current.inputs != nil else { return current }
        return InteractionSample(time:current.time,inputs:[self.appActions])
    }
    var appActions: UInt32 = 0
    var sourceCounts = [UInt32]()
    var began = 0.0
    var token:Any?
    var kinds:[CGEventType] { [.leftMouseDown,.rightMouseDown,.keyDown,.scrollWheel] }
    func sampled() -> [UInt32] {
        [CGEventSourceStateID.combinedSessionState,.hidSystemState].flatMap { state in
            kinds.map { CGEventSource.counterForEventType(state,eventType:$0) }
        }
    }
    func probe() {
        guard began > 0 else { return }
        let duration = ProcessInfo.processInfo.systemUptime - began
        let changed = sampled() != sourceCounts
        let recent = [CGEventSourceStateID.combinedSessionState,.hidSystemState].contains { state in
            kinds.contains { CGEventSource.secondsSinceLastEventType(state,eventType:$0) < duration }
        }
        detection.stringValue="窗口操作 \(appActions) · 系统计数变化 \(changed) · 时间变化 \(recent)"
    }
    let sound = Sound()
    var count = 0
    var stops = 0
    var timer: Timer?
    static func main() {
        let app=NSApplication.shared
        let delegate=InputWindow()
        app.setActivationPolicy(.regular)
        app.delegate=delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification:Notification) {
        let button = NSButton(title:"播放测试音",target:self,action:#selector(play))
        let finish = NSButton(title:"结束测试",target:NSApp,action:#selector(NSApplication.terminate(_:)))
        let box=NSStackView(views:[focus,field,status,detection,local,NSStackView(views:[button,finish])])
        box.orientation = .vertical
        box.spacing = 12
        box.frame = NSMakeRect(14,12,392,228)
        field.placeholderString = "仅用于测试按键，不发送或保存文字"
        field.widthAnchor.constraint(equalToConstant:348).isActive=true
        status.stringValue="等待测试"
        window.title="小铃铛 · 独立输入测试"
        window.contentView?.addSubview(box)
        window.center()
        window.isReleasedWhenClosed=false
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps:true)
        // Local only, for the standalone target. The production app has no event monitor.
        token=NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.keyDown,.scrollWheel]) { [weak self] event in
            if let self, event.window === self.window, !self.sound.streams.isEmpty { self.appActions &+= 1 }
            return event
        }
        watcher.onInteraction = { [weak self] id in
            guard let self, self.sound.streams[id] != nil else { return }
            self.stops+=1
            self.sound.stop(id)
            self.status.stringValue="检测到操作，已停声 · 共 \(self.stops) 次"
        }
        sound.onChange = { [weak self] in
            guard let self else { return }
            self.probe()
            if self.sound.streams.isEmpty { self.began=0 }
            self.watcher.watch(Set(self.sound.streams.keys))
            self.status.stringValue=self.sound.streams.isEmpty ? "播放已结束" : "正在播放 · 第 \(self.count) 次"
        }
        timer=Timer.scheduledTimer(withTimeInterval:0.23,repeats:true) { [weak self] _ in
            guard let self else { return }
            self.probe()
            let active=NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier
            let keys=CGEventSource.counterForEventType(.combinedSessionState,eventType:.keyDown)>0
            self.focus.stringValue="前台 \(active) · 计数可用 \(keys) · 监听权限 \(CGPreflightListenEventAccess())"
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+130) { NSApp.terminate(nil) }
    }
    @objc func play() {
        count+=1
        var p=Preferences()
        p.volume=0.08
        p.longDuration=5
        window.makeFirstResponder(field)
        appActions=0
        sourceCounts=sampled()
        began=ProcessInfo.processInfo.systemUptime
        sound.play(.complete,id:"test",prefs:p)
    }
}
