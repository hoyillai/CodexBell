#!/bin/zsh
set -eu
cd "${0:A:h}/.."
mkdir -p .build/modules
swiftc -swift-version 5 -module-cache-path .build/modules Sources/Install.swift Tests/Installation.swift -o .build/install-tests
.build/install-tests "${1:-dist/Codex 小铃铛.app}"
