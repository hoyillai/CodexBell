#!/bin/zsh
set -eu
cd "${0:A:h}/.."
app=".build/SetupViews.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/Bell.icns "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.hongyi.CodexBell.SetupViews "$app/Contents/Info.plist"
swiftc -module-cache-path .build/modules -swift-version 5 -target arm64-apple-macos14 Sources/{Install,Onboarding,Engine,Interaction,Activity,HookPipe,Reader,DesktopTail,Sound,Model,Panel}.swift Tests/SetupViews.swift -o "$app/Contents/MacOS/CodexBell"
"$app/Contents/MacOS/CodexBell"
