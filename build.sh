#!/bin/zsh
set -eu
cd "${0:A:h}"
app="$PWD/dist/Codex 小铃铛.app"
mkdir -p .build/modules .build/universal "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
cp Info.plist "$app/Contents/Info.plist"
if [[ ! -f .build/tones/signal-short.wav || Tools/tones.py -nt .build/tones/signal-short.wav ]]; then
    python3 Tools/tones.py .build/tones
fi
cp .build/tones/*.wav "$app/Contents/Resources/"
if [[ ! -f .build/Bell.icns || Tools/Icon.swift -nt .build/Bell.icns ]]; then
    xcrun swift -module-cache-path .build/modules Tools/Icon.swift .build/Bell.iconset
    iconutil --convert icns .build/Bell.iconset --output .build/Bell.icns
fi
cp .build/Bell.icns "$app/Contents/Resources/Bell.icns"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
cp Distribution/Review.command "$app/Contents/Resources/Review.command"
chmod 755 "$app/Contents/Resources/Review.command"
for arch in arm64 x86_64; do
    opts=(-swift-version 5 -module-cache-path .build/modules -target "$arch-apple-macos14" -O -whole-module-optimization)
    xcrun swiftc "${opts[@]}" Sources/*.swift -o ".build/universal/Bell-$arch"
    xcrun swiftc "${opts[@]}" Hook/main.swift -o ".build/universal/Hook-$arch"
done
lipo -create .build/universal/Bell-{arm64,x86_64} -output "$app/Contents/MacOS/CodexBell"
lipo -create .build/universal/Hook-{arm64,x86_64} -output "$app/Contents/Helpers/BellHook"
plutil -lint "$app/Contents/Info.plist"
for target in "$app/Contents/Helpers/BellHook" "$app"; do
    codesign --force --sign - --options runtime --timestamp=none "$target"
done
codesign --verify --deep --strict --all-architectures --verbose=2 "$app"
du -sh "$app"
