import Foundation
import SwiftUI
import AppKit
import AVFoundation

@main
struct GUI {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        precondition(Bundle.main.bundleIdentifier == "local.hongyi.CodexBell.Test")
        if CommandLine.arguments.contains("--live-return") { liveReturn(); return }
        if CommandLine.arguments.contains("--return-test") { stopChecks(); return }
        let panel = BellModel()
        panel.prefs = Preferences()
        panel.prefs.delay = 13
        panel.prefs.volume = 0.34
        panel.select(Voice.system[0],for:.timeout)
        panel.prefs.completeEnabled=false
        let reopened=BellModel()
        precondition(reopened.prefs.delay == 13 && reopened.prefs.volume == 0.34 && !reopened.prefs.completeEnabled && reopened.prefs.longSound == "mac:Glass")
        panel.prefs = Preferences()
        print("PASS settings autosaved and restored in isolated bundle")
        let testFile=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".aiff")
        try! FileManager.default.copyItem(at:Voice.system[0].url(short:true),to:testFile)
        let copied=try! Voice.importAudio(testFile)
        try! FileManager.default.removeItem(at:testFile)
        precondition(Voice.custom().contains { $0.id == copied.id })
        let decoded=try! AVAudioPlayer(contentsOf:copied.url(short:false))
        precondition(decoded.duration>0.05)
        try! FileManager.default.removeItem(at:copied.url(short:false))
        print("PASS imported AIFF remains playable without original")

        let host = NSHostingView(rootView:Panel(model:panel).background(Color(nsColor:.windowBackgroundColor)))
        panel.info = MonitorStatus(health:"正在监听",active:2,waiting:0)
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:364,height:470), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.setContentSize(host.fittingSize)
        window.orderBack(nil)
        print("window",host.fittingSize)
        for (mode, name) in [(NSAppearance.Name.aqua,"light"), (.darkAqua,"dark")] {
            window.appearance = NSAppearance(named:mode)
            RunLoop.main.run(until:Date().addingTimeInterval(0.3))
            host.layoutSubtreeIfNeeded()
            guard let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds) else { fatalError("snapshot") }
            host.cacheDisplay(in:host.bounds,to:rep)
            try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath: ".build/\(name).png"))
        }
        window.orderOut(nil)
        if CommandLine.arguments.contains("--settings") {
            for v in Voice.system + Voice.voices {
                for short in [false,true] {
                    let p=try! AVAudioPlayer(contentsOf:v.url(short:short))
                    precondition(p.duration>0.05)
                }
            }
            print("PASS 18 voices and interface")
            return
        }
        let sound = panel.audio
        sound.status = { line in print(Date(), line); fflush(stdout) }
        sound.onError = { problem in print("ERROR",problem);exit(2) }
        var prefs=Preferences()
        prefs.volume=0.24
        var e=Engine()
        let preheat = try! AVAudioPlayer(contentsOf:Voice.voices[0].url(short:true))
        _ = preheat.prepareToPlay()
        preheat.stop()
        let zero=Date().timeIntervalSince1970
        let a=Slot(thread:"A",kind:.approval), b=Slot(thread:"B",kind:.question)
        let timeline:[Event]=[Event(.ask(a,"ask1"),zero), Event(.answer(a),zero+1.4),
            Event(.ask(b,"ask2"),zero+2.4),Event(.answer(b),zero+13.8),Event(.complete("C","turn"),zero+12)]
        var i=0, heard=[Cue]()
        while Date().timeIntervalSince1970-zero < 20 {
            let now=Date().timeIntervalSince1970
            var new=[Event]()
            while i<timeline.count && timeline[i].at <= now {
                print(String(format:"%.2f",now-zero),timeline[i].signal)
                new.append(timeline[i]); i+=1
            }
            for effect in e.update(new,now:now,settings:prefs) {
                switch effect {
                case .play(let cue,let id):
                    print("background",!app.isActive,"time",String(format:"%.2f",now-zero))
                    sound.play(cue,id:id,prefs:prefs)
                    heard.append(cue)
                case .hush(let id):sound.stop(id)
                case .stopAll:sound.stopAll()
                }
            }
            RunLoop.main.run(until:Date().addingTimeInterval(0.025))
        }
        precondition(heard == [.question,.question,.timeout,.complete] && sound.streams.isEmpty)
        for v in Voice.system + Voice.voices {
            for short in [false,true] {
                let p=try! AVAudioPlayer(contentsOf:v.url(short:short))
                precondition(p.duration>0.05)
            }
        }
        print("PASS backgrounds, cancellation, timeout, completion, voices",Voice.system.count + Voice.voices.count)
    }
}
