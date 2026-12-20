import SwiftUI
import ServiceManagement

enum BellCredits {
    private static let info = Bundle.main.infoDictionary ?? [:]
    static let first = info["BellAuthor"] as? String ?? ""
    static let second = info["BellCoauthor"] as? String ?? ""
    static let secondProfile = (info["BellCoauthorGitHub"] as? String)
        .flatMap { URL(string:"https://github.com/" + $0) }
    static let byline = "第一作者  " + first + "\n第二作者  " + second
}

struct Panel: View {
    @ObservedObject var model: BellModel
    private var healthy: Bool { model.info.health == "正在监听" }
    private var subtitle: String {
        if !model.prefs.enabled { return "提醒已暂停" }
        if !healthy { return model.info.health }
        if model.info.waiting > 0 { return "\(model.info.waiting) 个对话等待回应" }
        return model.info.active > 0 ? "正在监听 · \(model.info.active) 个任务进行中" : "正在监听 · 暂无任务"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11).fill(LinearGradient(colors: model.prefs.enabled ?
                        [Color(red:0.35,green:0.56,blue:1),Color(red:0.28,green:0.30,blue:0.83)] : [.gray,.secondary],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: model.prefs.enabled ? "bell.fill" : "bell.slash.fill")
                        .font(.system(size: 21, weight: .medium)).foregroundStyle(.white)
                }.frame(width: 40,height: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Codex 小铃铛").font(.system(size:16,weight:.semibold))
                    HStack(spacing: 5) {
                        Circle().fill(model.prefs.enabled ? (healthy && model.info.waiting == 0 ? Color.green : .orange) : .gray)
                            .frame(width: 6,height: 6)
                        Text(subtitle).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                Toggle("开启提醒",isOn:$model.prefs.enabled).toggleStyle(.switch).labelsHidden().help("开启或暂停全部提醒")
            }
            VStack(spacing: 0) {
                row(.question, $model.prefs.shortEnabled, .blue, "立即")
                Divider().padding(.leading, 45)
                row(.timeout, $model.prefs.longEnabled, .orange, "\(Int(model.prefs.delay)) 秒后")
                Divider().padding(.leading, 45)
                row(.complete, $model.prefs.completeEnabled, .teal, "2 秒后")
            }.background(card)
            VStack(spacing: 11) {
                setting("音量", "speaker.wave.2.fill", $model.prefs.volume, 0...1, 0.01, "\(Int((model.prefs.volume*100).rounded()))%")
                setting("短音时长", "waveform", $model.prefs.shortDuration, 0.3...1.5, 0.1, String(format:"%.1f 秒",model.prefs.shortDuration))
                setting("长音时长", "waveform.path", $model.prefs.longDuration, 1...15, 1, "\(Int(model.prefs.longDuration)) 秒")
                setting("二次提醒", "clock", $model.prefs.delay, 2...30, 1, "\(Int(model.prefs.delay)) 秒")
            }.padding(13).background(card)
            HStack {
                Image(systemName: "hand.tap").frame(width:17).foregroundStyle(.secondary)
                VStack(alignment:.leading, spacing:3) {
                    Text("操作 Codex 时停声").font(.system(size:13))
                    Text("打字、点击或滚动时停止当前提醒音").font(.system(size:11)).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("操作 Codex 时停声", isOn:$model.prefs.stopOnInteraction)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    .help("只停止播放。未提交回答或审批时，二次提醒仍然有效。")
            }.padding(.horizontal, 10)
            HStack {
                Image(systemName: "power").frame(width: 17).foregroundStyle(.secondary)
                Text("登录时自动启动").font(.system(size:13))
                Spacer()
                Toggle("登录时自动启动", isOn: Binding(get: { model.login },set: model.setLogin))
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }.padding(.horizontal, 10)
            if !model.problem.isEmpty {
                HStack {
                    Text(model.problem).foregroundStyle(.orange).font(.caption)
                    Spacer()
                    Button { model.problem = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                }
            }
            Divider()
            HStack(spacing: 8) {
                Image(systemName:"clock.arrow.circlepath").foregroundStyle(.tertiary)
                Text(model.recent.first ?? "本机监听 · 不上传对话").font(.system(size:11)).foregroundStyle(.secondary)
                Spacer()
                if model.playing != nil {
                    Button("停止播放") { model.audio.stopAll() }.buttonStyle(.plain).font(.caption).foregroundStyle(.blue)
                }
                Menu {
                    if !model.recent.isEmpty {
                        Menu("最近提醒") {
                            ForEach(Array(model.recent.enumerated()),id: \.offset) { _, entry in Text(entry) }
                        }
                    }
                    Button("安装与使用…") { DispatchQueue.main.async { model.onHelp?() } }
                    Button("关于 Codex 小铃铛") {
                        DispatchQueue.main.async {
                            NSApp.activate(ignoringOtherApps: true)
                            let license = Bundle.main.url(forResource:"LICENSE", withExtension:"txt")
                                .flatMap { try? String(contentsOf:$0, encoding:.utf8) }
                            let credits = NSAttributedString(
                                string: [BellCredits.byline, license].compactMap { $0 }.joined(separator:"\n\n"),
                                attributes:[
                                    .font:NSFont.systemFont(ofSize:NSFont.smallSystemFontSize),
                                    .foregroundColor:NSColor.labelColor
                                ])
                            NSApp.orderFrontStandardAboutPanel(options:[.credits:credits])
                        }
                    }
                    Button("自定义声音文件夹…") {
                        try? FileManager.default.createDirectory(at: Voice.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(Voice.folder)
                    }
                    Button("系统登录项…") { SMAppService.openSystemSettingsLoginItems() }
                    Button("恢复默认声音与时间") {
                        var reset = Preferences()
                        reset.stopOnInteraction = model.prefs.stopOnInteraction
                        model.prefs = reset
                    }
                    Divider()
                    Button("退出小铃铛") { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size:16)).frame(width:22, height:18)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多选项")
            }.padding(.horizontal, 3)
        }
        .padding(.horizontal, 17).padding(.vertical, 16).frame(width: 364)
        .fixedSize(horizontal: false, vertical: true)
    }
    private var card: some View {
        RoundedRectangle(cornerRadius: 13, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
            .overlay(RoundedRectangle(cornerRadius: 13,style:.continuous).stroke(.primary.opacity(0.065), lineWidth:1))
    }
    private func setting(_ title: String,_ icon: String,_ value: Binding<Double>,_ range: ClosedRange<Double>,_ step: Double,_ amount: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size:12)).foregroundStyle(.secondary).frame(width:16)
            Text(title).frame(width:55,alignment:.leading).font(.system(size:12))
            Slider(value:Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0/step).rounded()*step }),in:range) { Text(title) }.labelsHidden().controlSize(.small)
            Text(amount).monospacedDigit().font(.system(size:12)).foregroundStyle(.secondary).frame(width:47,alignment:.trailing)
        }.frame(height:19)
    }
    private func choices(_ list: [Voice],_ cue: Cue) -> some View {
        ForEach(list) { voice in
            Button { model.select(voice,for:cue) } label: {
                if model.prefs.sound(cue) == voice.id { Label(voice.name,systemImage:"checkmark") }
                else { Text(voice.name) }
            }
        }
    }
    private func row(_ cue: Cue,_ toggle: Binding<Bool>,_ color: Color,_ detail: String) -> some View {
        let isPlaying = model.playing == cue
        let name = (Voice.voices + Voice.system + model.custom).first(where: { $0.id == model.prefs.sound(cue) })?.name ?? "选择声音"
        return HStack(spacing:10) {
            Image(systemName:cue.symbol).foregroundStyle(color).font(.system(size:16,weight:.medium))
                .frame(width:30,height:30).background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
            VStack(alignment:.leading, spacing:3) {
                HStack(alignment:.firstTextBaseline,spacing:7) {
                    Text(cue.title).font(.system(size:13,weight:.medium))
                    Text(detail).font(.system(size:11)).foregroundStyle(.secondary)
                }
                Menu {
                    choices(Voice.voices,cue)
                    Menu("系统提示音") { choices(Voice.system,cue) }
                    if !model.custom.isEmpty { Menu("我的声音") { choices(model.custom,cue) } }
                    Divider()
                    Button("导入音频…") { DispatchQueue.main.async { model.choose(cue) } }
                } label: {
                    HStack(spacing:4) {
                        Text(name).font(.system(size:12)).lineLimit(1).truncationMode(.middle)
                        Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold))
                    }.foregroundStyle(Color.accentColor)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:156,alignment:.leading).help("选择或导入声音")
            }
            Spacer(minLength:0)
            Button { model.audition(cue) } label: {
                Image(systemName:isPlaying ? "stop.fill" : "play.fill")
                    .font(.system(size:10,weight:.bold)).foregroundStyle(isPlaying ? Color.white : Color.accentColor)
                    .offset(x:isPlaying ? 0 : 0.8).frame(width:26,height:26)
                    .background(isPlaying ? Color.accentColor : Color.accentColor.opacity(0.1),in:Circle())
            }.buttonStyle(.plain).accessibilityLabel((isPlaying ? "停止" : "试听") + cue.title).help(isPlaying ? "停止播放" : "试听")
            Toggle(cue.title,isOn:toggle).labelsHidden().toggleStyle(.switch).controlSize(.small).help("启用" + cue.title)
        }.padding(.horizontal,12).frame(height:59)
    }
}
