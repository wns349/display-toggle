#!/bin/bash
# Builds Display Toggle and installs it to /Applications, replacing an older copy.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh
osascript -e 'quit app id "io.github.displaytoggle"' 2>/dev/null || true
pkill -x DisplayToggle 2>/dev/null || true
sleep 1
rm -rf /Applications/DisplayToggle.app
cp -R build/DisplayToggle.app /Applications/
open /Applications/DisplayToggle.app
echo "installed: /Applications/DisplayToggle.app"
