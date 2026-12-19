#!/bin/bash
# Unit tests for the app's pure logic (plain swiftc: Command Line Tools have no XCTest).
# Touches no displays and needs no permissions.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O \
  Sources/DisplayToggle/{DisplayKeys,LastDisplayGuard,SleepRestore,Display,HotKeyAction,ShortcutRules}.swift \
  Tests/Unit/*.swift -o build/unit-tests
build/unit-tests
