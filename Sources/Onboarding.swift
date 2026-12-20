import SwiftUI
import ServiceManagement

private struct AuthorLine: View {
    var body: some View {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        HStack(spacing: 5) {
            Text("第一作者")
            Text(BellCredits.first).fontWeight(.medium).foregroundStyle(.primary)
            Text("· 第二作者")
            if let address = BellCredits.secondProfile {
                Link(BellCredits.second, destination:address).help("查看 " + BellCredits.second + " 的 GitHub 主页")
            } else {
                Text(BellCredits.second)
            }
            Spacer()
            Text("MIT 许可 ·")
            Text("版本 " + version).monospacedDigit()
        }
        .font(.system(size:12)).foregroundStyle(.secondary)
    }
}

struct BellHeading: View {
    let title: String
    let subtitle: String
    var body: some View {
        HStack(spacing:12) {
            if let path=Bundle.main.path(forResource:"Bell",ofType:"icns"), let icon=NSImage(contentsOfFile:path) {
                Image(nsImage:icon).resizable().interpolation(.high).frame(width:72,height:72)
            } else {
                Image(systemName:"bell.fill").font(.system(size:32)).foregroundStyle(.blue).frame(width:72,height:72)
            }
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.system(size:23,weight:.semibold))
                Text(subtitle).font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
        }.padding(.leading,-7)
    }
}

private struct BellRow<T: View>: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String
    @ViewBuilder var control: T
    var body: some View {
        HStack(spacing:12) {
            Image(systemName:icon).font(.system(size:16,weight:.medium)).foregroundStyle(tint)
                .frame(width:33,height:33).background(tint.opacity(0.11),in:RoundedRectangle(cornerRadius:10))
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.system(size:14,weight:.medium))
                Text(subtitle).font(.system(size:12)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:2)
            control
        }.padding(.vertical,14).padding(.horizontal,15)
    }
}
private extension View {
    func groupStyle() -> some View {
        self.background(Color(nsColor:.controlBackgroundColor).opacity(0.8),in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(.primary.opacity(0.08)))
    }
}
struct InstallerView: View {
    let location: InstallLocation
    let upgrade: Bool
    let proceed: (Bool,Bool,@escaping (String)->Void)->Void
    let cancel: ()->Void
    @State private var login=true
    @State private var includeHook=true
    @State private var busy=false
    @State private var error=""
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            BellHeading(title:upgrade ? "更新 Codex 小铃铛" : "安装 Codex 小铃铛",subtitle:"任务完成或需要回应时，听到一声提醒。")
            VStack(spacing:0) {
                BellRow(icon:"folder.fill",tint:.blue,title:"安装到个人「应用程序」",subtitle:upgrade ? "保留已选音色、提醒时间和登录启动设置。" : "仅供当前用户使用，无需管理员密码。") { EmptyView() }
                if !upgrade {
                    Divider().padding(.leading,60)
                    BellRow(icon:"power",tint:.teal,title:"登录时自动启动",subtitle:"每次登录 Mac，小铃铛都会出现在菜单栏。") {
                        Toggle("登录时自动启动",isOn:$login).labelsHidden().toggleStyle(.switch)
                    }
                }
                Divider().padding(.leading,60)
                BellRow(icon:"bolt.fill",tint:.orange,title:"配置即时审批提醒",subtitle:"添加本机 Codex Hook，需你确认一次信任。关闭此项仍可接收完成和提问提醒。") {
                    Toggle("配置即时审批提醒",isOn:$includeHook).labelsHidden().toggleStyle(.switch)
                }
            }.groupStyle()
            HStack(spacing:6) {
                Image(systemName:"lock.fill")
                Text("数据留在这台 Mac 上。小铃铛不会代你批准操作。")
            }.font(.system(size:12)).foregroundStyle(.secondary)
            if !error.isEmpty {
                Text(error).font(.system(size:12)).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
            AuthorLine()
            HStack {
                Button("取消",action:cancel).keyboardShortcut(.cancelAction)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(upgrade ? "更新并启动" : "安装并启动") {
                    busy=true;error=""
                    proceed(!upgrade && login, includeHook) { msg in busy=false;error=msg }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }
        .disabled(busy).padding(26).frame(width:462).fixedSize(horizontal:false,vertical:true)
    }
}

struct GettingStartedView: View {
    @ObservedObject var model: BellModel
    let config: ApprovalConfig
    let first: Bool
    let done: ()->Void
    @State var configured: Bool
    @State var message: String
    @State private var confirmRemoval=false
    private func changeConfig(_ on: Bool) {
        do {
            try config.set(on)
            configured = try config.configured()
            message=""
        } catch { message=error.localizedDescription }
    }
    private func openCodex() {
        let fm = FileManager.default
        let userApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        for name in ["Codex.app","ChatGPT.app"] {
            for dir in [URL(fileURLWithPath:"/Applications"),userApps] {
                let url=dir.appendingPathComponent(name)
                if fm.fileExists(atPath:url.path), NSWorkspace.shared.open(url) { return }
            }
        }
        message="没有找到桌面版。请先安装 Codex，或使用下方的终端版。"
    }
    private func openCLI() {
        guard let script=Bundle.main.url(forResource:"Review",withExtension:"command"),
              NSWorkspace.shared.open(script) else {
            message="请在 Codex CLI 中输入 /hooks，找到 BellHook 并确认信任。"
            return
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            BellHeading(title:first ? "小铃铛已安装" : "安装与使用",subtitle:"点击屏幕顶部的铃铛，随时更换声音或暂停提醒。")
            VStack(spacing:0) {
                BellRow(icon:"speaker.wave.2.fill",tint:.blue,title:"听听提示音",subtitle:"声音从 Mac 当前的音频设备播放。") {
                    Button(model.playing == .question ? "停止" : "试听") { model.audition(.question) }
                }
                Divider().padding(.leading,60)
                BellRow(icon:"power",tint:.teal,title:"登录时自动启动",subtitle:model.login ? "下次登录会在后台自动运行。" : "关闭后需要手动打开小铃铛。") {
                    Toggle("登录时自动启动",isOn:Binding(get:{ model.login },set:model.setLogin)).labelsHidden().toggleStyle(.switch)
                }
            }.groupStyle()
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:7) {
                    Image(systemName:"bolt.fill").foregroundStyle(.orange)
                    Text("即时审批提醒").font(.system(size:14,weight:.semibold))
                    Spacer()
                    if configured {
                        Button("移除配置") { confirmRemoval=true }.buttonStyle(.link).font(.caption)
                    }
                }
                if configured {
                    Text("已添加 BellHook。首次使用时，请在 Codex 的「设置 → Hooks」中核对 PermissionRequest 下的 BellHook 并信任。已信任可跳过。")
                    Text("没有该入口？打开终端版，在 Codex 内输入 /hooks 并回车。").foregroundStyle(.secondary)
                    HStack(spacing:10) {
                        Button("打开 Codex",action:openCodex)
                        Button("打开终端版",action:openCLI)
                    }
                } else {
                    Text("需要审批时，基础提醒可能延迟。可向 ~/.codex/hooks.json 添加本地 Hook，再由你确认信任。")
                    Button("添加审批提醒",action:{changeConfig(true)})
                }
            }.font(.system(size:12)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                .padding(15).frame(maxWidth:.infinity,alignment:.leading).groupStyle()
            if !message.isEmpty || !model.problem.isEmpty {
                Text(message.isEmpty ? model.problem : message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
            if model.info.health != "正在监听" && model.info.health != "正在连接" {
                Text("请先在本机 Codex 中开始一次对话。若仍无法连接，请检查版本及数据目录。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            AuthorLine()
            HStack {
                Label(model.info.health,systemImage:"circle.fill").font(.caption)
                    .foregroundStyle(model.info.health == "正在监听" ? Color.green : Color.secondary)
                Spacer()
                Button("完成",action:done).buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            }
        }.padding(26).frame(width:462).fixedSize(horizontal:false,vertical:true)
            .confirmationDialog("移除小铃铛的审批提醒配置？",isPresented:$confirmRemoval,titleVisibility:.visible) {
                Button("仅移除 BellHook",role:.destructive) { changeConfig(false) }
                Button("取消",role:.cancel){}
            }
    }
}
