# 构建、测试与工作原理

## 从源码构建

开发环境需要 Mac、Xcode、Python 3 和 zsh。运行应用不依赖 Python。两个目标架构均以 macOS 14 为最低版本。当前开发和界面验证使用 Apple 芯片 Mac。

```sh
./build.sh
./Tests/install.sh
./Tests/run.sh
```

- `build.sh` 在本机合成提示音、绘制图标，分别编译 arm64 与 x86_64，合并主程序和 BellHook，再签名并验证。产物位于 `dist/Codex 小铃铛.app`。构建不会替换已安装的应用。
- `Tests/install.sh` 使用临时目录检查首次安装、升级、回滚、配置合并及路径冲突。
- `Tests/run.sh` 运行模拟时钟、SQLite、事件去重、并发和私有管道测试。最后一组 CLI 检查需要 PATH 中有支持 Hooks 的 `codex`。检查使用临时配置，不替用户选择信任。

## 生成安装包

```sh
./Tests/render-setup.sh
python3 Distribution/package.py
```

第一条命令会短暂显示测试窗口。打包程序将教程图片内嵌在 HTML 里，并将应用、离线教程和 MIT 许可证放进同一个 ZIP。打包时会逐字节核对仓库的 `LICENSE`、应用资源和压缩包中的 `LICENSE.txt`。没有刚生成的截图时，它会使用 `docs/images` 中的版本。打包完成后，在 `Release` 中可找到 ZIP 和同名 `.sha256` 文件。程序会先用系统工具解压，检查文件内容、通用架构、签名及执行权限，再用解压后的应用运行安装测试。

用于 GitHub 发布时，将 ZIP 与对应的校验文件一起附在同版本的 Release 下。打包目录和本机验收日志均被 Git 忽略。当前构建脚本不使用 Developer ID，也不提交 Apple 公证。

## 界面和有声测试

```sh
python3 Tests/first_launch.py
./Tests/gui.sh
.build/GUITest.app/Contents/MacOS/CodexBell --settings
.build/GUITest.app/Contents/MacOS/CodexBell --return-test
```

首次安装测试使用临时目录、独立的 bundle ID 和测试构建，核对新进程启动及欢迎页。GUI 测试使用独立偏好设置。`--settings` 测试偏好、界面和音频导入，`--return-test` 用模拟输入计数检验实际播放器停声。去掉参数会播放一组约 20 秒的有声测试。`--live-return` 启动最长 15 秒的真实前台输入测试。

`./Tests/input-window.sh` 另建一个独立窗口应用，可对比系统输入计数与该测试窗口接收的事件。窗口内的事件监视器仅供测试，不会打包进主应用。部分自动化工具直接向窗口发送输入，无法模拟系统计数变化。实体键鼠到播放中断的全过程、Intel 硬件和跨设备云任务仍需单独验证。

离线教程的可选显示测试使用 Node.js、Playwright 和 Chrome。将 `CHROME_BINARY` 指向本地浏览器可执行文件，有需要时将 `PLAYWRIGHT_MODULE` 指向已有模块，然后执行 `node Tests/guide.cjs`。

## 数据如何流动

| 组件 | 职责 |
| --- | --- |
| `Reader.swift`、`Activity.swift`、`DesktopTail.swift` | 只读查询本地任务状态，增量识别结构化提问、操作回应和完成事件，补充桌面端同步的通知事件 |
| `Hook/main.swift`、`HookPipe.swift` | 接收异步 PermissionRequest，将会话 UUID 和时间写入当前用户的本机管道，无审批输出 |
| `Engine.swift` | 按对话与请求类型分别计时，按轮次去重，先处理回应再检查超时 |
| `Sound.swift`、`Interaction.swift` | 通过 AVAudioPlayer 直接播放。仅自动提醒响起时，以约 90 毫秒间隔检查前台应用与操作计数 |
| `Install.swift`、`Onboarding.swift` | 验证新副本、替换及失败回滚，管理可选的审批助手，显示安装与使用说明 |

程序读取默认目录下的本地数据。Codex 的数据库和日志格式有可能随版本变动。延迟写入的审批日志可能使短促的审批请求漏报或二次提醒延后。普通文本问句按回复完成处理。后台子任务、中断、失败以及任务内自动压缩不会单独播放完成音。

## 本地文件

- `~/Applications/Codex 小铃铛.app` 存放应用和助手。
- `~/Library/Application Support/CodexBell/Sounds` 保存自选音频副本。同级的 `events.pipe` 是本机命名管道。
- `~/.codex/hooks.json` 仅在选择配置助手时添加对应条目。改写已有文件前会留下 `.bak` 备份。发生配置冲突时保留原文件。仓库根目录的 `hooks.json` 是测试模板，请勿直接覆盖个人配置。
- 设置由 UserDefaults 保存。普通启动只在内存保留最近八条提醒的时间和类型。显式加 `--diagnose` 才会限时写入本机播放诊断，最长 20 分钟。

参考 [Codex Hooks](https://developers.openai.com/codex/hooks/) · [macOS 前台应用](https://developer.apple.com/documentation/appkit/nsworkspace/frontmostapplication) · [Quartz 事件计数](https://developer.apple.com/documentation/coregraphics/cgeventsource/counterforeventtype%28_%3Aeventtype%3A%29)
