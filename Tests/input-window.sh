#!/bin/zsh
set -eu
cd "${0:A:h}/.."
app="$PWD/.build/BellInputTest.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/tones/piano.wav "$app/Contents/Resources/"
cp Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.codexbell.InputTest "$app/Contents/Info.plist"
plutil -replace CFBundleName -string BellInputTest "$app/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string BellInputTest "$app/Contents/Info.plist"
plutil -replace LSUIElement -bool NO "$app/Contents/Info.plist"
sed 's/com.openai.codex/local.codexbell.InputTest/' Sources/Interaction.swift > .build/TestInteraction.swift
swiftc -module-cache-path .build/modules -swift-version 5 -target arm64-apple-macos14 Sources/{Engine,Sound}.swift .build/TestInteraction.swift Tests/InputWindow.swift -o "$app/Contents/MacOS/CodexBell"
codesign --force --sign - --options runtime --timestamp=none "$app"
