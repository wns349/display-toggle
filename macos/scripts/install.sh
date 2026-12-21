#!/bin/bash
# Builds Display Toggle and installs it to /Applications, replacing an older copy.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh
pkill -x DisplayToggle 2>/dev/null || true   # SIGTERM: the app turns displays back on, then exits
for _ in $(seq 50); do pgrep -x DisplayToggle >/dev/null || break; sleep 0.2; done   # until it has quit (10 s at most)
rm -rf /Applications/DisplayToggle.app
cp -R build/DisplayToggle.app /Applications/
open /Applications/DisplayToggle.app
echo "installed: /Applications/DisplayToggle.app"
