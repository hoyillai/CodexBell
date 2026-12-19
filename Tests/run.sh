#!/bin/zsh
set -eu
cd "${0:A:h}/.."
mkdir -p .build
swiftc -module-cache-path .build/modules -swift-version 5 Sources/{Engine,Interaction,Activity,HookPipe,Reader,DesktopTail}.swift Tests/Core.swift -o .build/core-tests
.build/core-tests
python3 Tests/validate_hook.py
python3 Tests/pipe_test.py
