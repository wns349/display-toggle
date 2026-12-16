#!/bin/bash
# Runs the shortcut-rule checks in Tests/ (plain swiftc: Command Line Tools have no XCTest).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O Sources/DisplayToggle/ShortcutRules.swift Tests/ShortcutRules/main.swift -o build/shortcut-tests
build/shortcut-tests
