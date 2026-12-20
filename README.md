<p align="center">
  <img src="docs/images/icon.png" width="92" alt="Codex 小铃铛">
</p>

<h1 align="center">Codex 小铃铛</h1>

<p align="center">第一作者 <strong>Jiaxin Ni</strong> · 第二作者 <a href="https://github.com/hoyillai">Larry H Lai</a></p>

<p align="center">在 Mac 上等 Codex 跑任务时，放心去做别的事。需要你回应，或工作已经完成，它就会响。</p>

<p align="center">
  <strong><a href="https://github.com/hoyillai/CodexBell/releases/download/v1.2.4/CodexBell-1.2.4-macOS.zip">下载 macOS 版 1.2.4</a></strong> ·
  <a href="docs/guide.md">图文教程</a> ·
  <a href="https://github.com/hoyillai/CodexBell/releases">全部版本</a>
</p>

<p align="center">macOS 14 及以上 · Apple 芯片与 Intel 通用 · 中文菜单栏应用 · <a href="LICENSE">免费开源 · MIT</a></p>

## 三种提醒

| 发生了什么 | 默认会听到什么 |
| --- | --- |
| Codex 等你选一个答案，或有操作需要批准 | 检测到请求后，清脆的铃声响一次 |
| 6 秒后仍未回应 | 播放 5 秒明亮和弦。及时回应会取消这次长音 |
| 回复、任务或独立的手动压缩完成 | 等约 2 秒，只播放一段 5 秒钢琴声 |

小铃铛直接通过 Mac 当前的音频设备播放，即使 Codex 窗口已经最小化，也可以收到提醒。各对话单独计时，声音、音量、时长和二次提醒间隔均可调整。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.png">
    <img src="docs/images/panel.png" width="332" alt="三种提醒音、二次提醒时间与自动停声开关">
  </picture>
</p>

## 第一次使用

1. 在这台 Mac 上用 Codex 开始一次本地对话，再下载上方的 **CodexBell-1.2.4-macOS.zip**。安装包内自带离线教程。
2. 在访达解压，双击 **Codex 小铃铛**，点 **安装并启动**。应用装在个人「应用程序」目录，日常使用无需终端。
3. 点 **试听**，再点 **完成**。屏幕顶部出现小铃铛，点开即可设置。

如需即时收到命令审批提示，请在 Codex 的 Hooks 设置或 CLI 的 `/hooks` 界面亲自核对并信任 `PermissionRequest` 下的 `BellHook`。[查看具体步骤](docs/guide.md#approval)。助手只报告事件，批准或拒绝仍由你决定。

> 当前安装包使用本机签名，尚未通过 Apple 公证。如果 macOS 阻止打开，请先核对来源，参阅[首次打开说明](docs/guide.md#first-open)。

## 回来看进度时，怎么让声音停下来？

点一下菜单栏铃铛，正在播放的提醒就会停。默认开启的 **操作 Codex 时停声** 也会在系统报告新的按键、点击或滚动时停止当前提醒。只是把 Codex 留在前台、自己去看手机，提醒会照常播放。

停声不会代替提交回答。若还没提交，二次提醒仍会保留。自动停声按桌面应用判断，操作其他对话时也可能停掉此刻播放的声音。终端、网页和部分远程输入可能无法触发自动停声。

## 隐私和兼容性

- 在本机读取 Codex 可用的任务事件和时间，不上传聊天记录或命令。自动停声只比较系统活动计数和点击时间，不读取具体按键、输入文字或鼠标位置。
- 使用默认的 `~/.codex` 数据目录。普通文字问句、延迟写入的审批日志，以及未同步到 Mac 的远端任务可能无法及时识别。当前版本只提供电脑端声音提醒。
- [安装、排查和卸载](docs/guide.md) · [构建、测试与工作原理](docs/development.md) · [版本记录](CHANGELOG.md)

## 开源许可

Codex 小铃铛免费提供，采用 [MIT 许可证](LICENSE)。你可以使用、修改、分发和商用，也可以将它集成到闭源产品中。复制或分发软件的全部或实质性部分时，请保留原版权声明和许可声明。软件按现状提供，不附带担保。

安装包内附 `LICENSE.txt`。安装后也可以点菜单栏铃铛，选择 **… → 关于 Codex 小铃铛** 查看完整条款。

## 作者

- 第一作者 **Jiaxin Ni**
- 第二作者 **Larry H Lai** · [@hoyillai](https://github.com/hoyillai)

© 2026 Larry H Lai。独立开发的 macOS 工具，与 OpenAI 无隶属关系。
