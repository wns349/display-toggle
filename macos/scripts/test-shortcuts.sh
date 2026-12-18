#!/bin/bash
# Live-system shortcut checks: macOS shortcut list and hotkey registration (no permissions needed).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O Sources/DisplayToggle/ShortcutRules.swift Tests/ShortcutRules/main.swift -o build/shortcut-tests
build/shortcut-tests
