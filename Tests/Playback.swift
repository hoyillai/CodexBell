import AppKit
import AVFoundation

extension GUI {
    // Test the unmodified foreground predicate against a real desktop session.
    // Nothing is sent to the app. Only the player's lifetime is reported.
    static func liveReturn() {
        let model = BellModel()
        var prefs = Preferences()
        prefs.longDuration = 15
        prefs.volume = 0.09
        model.prefs = prefs
        defer { model.prefs = Preferences() }
        model.audio.status = { print($0); fflush(stdout) }
        model.apply([.play(.complete, "live")])
        guard let audio = model.audio.streams["live"]?.player, audio.isPlaying else { fatalError("No audio") }
        let start = ProcessInfo.processInfo.systemUptime
        while model.ringing && ProcessInfo.processInfo.systemUptime-start < 17 {
            RunLoop.main.run(until:Date().addingTimeInterval(0.02))
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        print(elapsed < 14.9 && !audio.isPlaying ? "PASS real Codex foreground input stopped playback" : "No early stop observed")
    }
    static func stopChecks() {
        func pump(_ duration: TimeInterval) { RunLoop.main.run(until:Date().addingTimeInterval(duration)) }
        var input = InteractionSample(time:0, inputs:[0,0,0,0,0])
        let watcher = InteractionWatcher { input }
        let model = BellModel(interaction: watcher)
        var prefs = Preferences()
        prefs.volume = 0.10
        model.prefs = prefs
        model.audio.status = { print($0) }
        var engine = Engine()
        let a = Slot(thread:"A",kind:.question), b = Slot(thread:"B",kind:.approval)
        func update(_ time:Double, _ signals:[Signal]=[]) {
            model.apply(engine.update(signals.map { Event($0,time) },now:time,settings:model.prefs))
        }
        func playing(_ key:String) -> AVAudioPlayer {
            guard let audio = model.audio.streams[key]?.player, audio.isPlaying else { fatalError("Expected playback") }
            return audio
        }
        func interact(_ sample: InteractionSample, _ audio: AVAudioPlayer) {
            let now = ProcessInfo.processInfo.systemUptime
            input = sample
            while audio.isPlaying && ProcessInfo.processInfo.systemUptime - now < 0.6 { pump(0.005) }
            let delta = ProcessInfo.processInfo.systemUptime - now
            precondition(!audio.isPlaying && delta < 0.5)
            print("PASS stopped after simulated input within",Int(delta * 1000),"ms")
        }
        precondition(!watcher.isWatching && !model.ringing)
        update(100,[.complete("A","first")])
        precondition(!watcher.isWatching)
        update(102)
        let first = playing("finish/A/first")
        precondition(watcher.isWatching && !NSApplication.shared.isActive)
        pump(0.35)
        precondition(first.isPlaying)
        input = InteractionSample(time:1, inputs:nil)
        pump(0.24)
        input = InteractionSample(time:2, inputs:[53,0,0,0,4])
        pump(0.23)
        precondition(first.isPlaying)
        print("PASS foreground idling, activity elsewhere and returning without input kept real completion sound playing")
        interact(InteractionSample(time:2.1,inputs:[54,0,0,0,4]), first)
        precondition(!model.ringing && !watcher.isWatching)
        update(110,[.ask(a,"q")])
        let ding = playing("A/q")
        pump(0.15)
        interact(InteractionSample(time:2.3,inputs:[54,1,0,0,4]),ding)
        precondition(engine.waiting == 1 && !watcher.isWatching)
        update(115.99)
        precondition(!model.ringing)
        update(116)
        let long = playing("A/q")
        pump(0.3)
        interact(InteractionSample(time:2.5,inputs:[54,1,0,0,5]),long)
        update(123)
        precondition(engine.waiting == 1 && !model.ringing)
        print("PASS silencing did not answer, timeout played exactly once")
        update(124,[.answer(a)])
        update(130,[.ask(a,"q2"),.ask(b,"p")])
        let qa = playing("A/q2"), pb = playing("B/p")
        update(130.1,[.answer(a)])
        precondition(!qa.isPlaying && pb.isPlaying && engine.waiting == 1)
        model.stopAlerts()
        precondition(!pb.isPlaying && !watcher.isWatching)
        update(136)
        let approval = playing("B/p")
        precondition(model.audio.streams.count == 1)
        update(136.1,[.answer(b)])
        precondition(!approval.isPlaying && !model.ringing && engine.waiting == 0)
        print("PASS one-click hush, independent timers, real responses stop matching short/long audio")
        model.prefs.stopOnInteraction = false
        precondition(!BellModel().prefs.stopOnInteraction)
        update(140,[.complete("B","second")])
        update(142)
        let second = playing("finish/B/second")
        input = InteractionSample(time:3,inputs:[60,1,0,0,5])
        pump(0.25)
        precondition(!watcher.isWatching && second.isPlaying)
        model.prefs.stopOnInteraction = true
        pump(0.22)
        precondition(watcher.isWatching && second.isPlaying)
        model.stopAlerts()
        model.audition(.complete)
        let preview = playing("preview")
        input = InteractionSample(time:5,inputs:[62,2,0,0,9])
        pump(0.18)
        precondition(!watcher.isWatching && preview.isPlaying)
        model.stopAlerts()
        precondition(preview.isPlaying)
        model.audition(.complete)
        precondition(!preview.isPlaying)
        print("PASS setting persisted, prior activity ignored, previews unaffected")
        model.prefs.stopOnInteraction = false
        update(180,[.complete("A","lastA"), .complete("B","lastB")])
        update(182)
        let lastA = playing("finish/A/lastA"), lastB = playing("finish/B/lastB")
        pump(0.22)
        update(183,[.answer(a)])
        precondition(!lastA.isPlaying && lastB.isPlaying && !watcher.isWatching)
        model.stopAlerts()
        print("PASS follow-up stops one of two playing completions, including with automatic hush disabled")
        model.prefs = Preferences()
        print("PASS AVAudioPlayer and interaction watcher in background test app")
    }
}
