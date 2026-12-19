#!/bin/zsh
set -eu
cd "${0:A:h}/.."
app=".build/GUITest.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/tones/*.wav "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.hongyi.CodexBell.Test "$app/Contents/Info.plist"
swiftc -module-cache-path .build/modules -swift-version 5 -target arm64-apple-macos14 Sources/{Engine,Interaction,Activity,HookPipe,Reader,DesktopTail,Sound,Model,Panel}.swift Tests/GUI.swift Tests/Playback.swift -o "$app/Contents/MacOS/CodexBell"
