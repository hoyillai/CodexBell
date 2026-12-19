#!/bin/zsh
# Open the official, local CLI. Never submit a prompt or a trust decision.
cd "$HOME/Library/Application Support/CodexBell" || exit 1
print '进入 Codex 后输入 /hooks 并回车，只核对 PermissionRequest 下的小铃铛 BellHook。'
print '确认后可以退出终端。小铃铛会继续在菜单栏运行。'
for cli in "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex" \
  "/Applications/Codex.app/Contents/Resources/codex" \
  "$HOME/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex" \
  "$HOME/Applications/Codex.app/Contents/Resources/codex" \
  /opt/homebrew/bin/codex /usr/local/bin/codex "${commands[codex]:-}"; do
    if [[ -n "$cli" && -x "$cli" && -f "$cli" ]]; then
        exec "$cli" --no-alt-screen
    fi
done
print '未找到 Codex CLI。可以在桌面版「设置 → Hooks」中核对，或先使用基础提醒。'
read -r '?按回车关闭。'
