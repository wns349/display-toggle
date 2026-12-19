#!/bin/bash
# Real-display check of the last-display guard. Turns displays off for ~2 s, then back on.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O Sources/DisplayToggle/{DisplayManager,Display,DisplayKeys,LastDisplayGuard,SleepRestore,HotKeys,HotKeyAction,ShortcutRules}.swift Tests/LastDisplay/main.swift -o build/last-display-test
build/last-display-test
