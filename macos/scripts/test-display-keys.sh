#!/bin/bash
# Runs the display-key and nickname checks in Tests/DisplayKeys (plain swiftc: Command Line Tools have no XCTest).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O Sources/DisplayToggle/DisplayKeys.swift Tests/DisplayKeys/main.swift -o build/display-keys-tests
build/display-keys-tests
