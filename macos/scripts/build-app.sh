#!/bin/bash
# Builds build/DisplayToggle.app with Command Line Tools only (no Xcode needed).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build

APP=build/DisplayToggle.app
VERSION=${VERSION:-0.1.2}
BUNDLE_ID=io.github.displaytoggle

# Universal binary when both architectures build; otherwise the host architecture.
BINS=()
for ARCH in x86_64 arm64; do
  # Separate scratch paths: the two architectures must not share a build database.
  OPTS=(-c release --arch "$ARCH" --scratch-path ".build/$ARCH")
  if swift build "${OPTS[@]}" >build/"build-$ARCH.log" 2>&1; then
    BINS+=("$(swift build "${OPTS[@]}" --show-bin-path)/DisplayToggle")
    echo "built $ARCH"
  else
    echo "warning: $ARCH build failed (see build/build-$ARCH.log)"
    # Releases and CI must have both; a build for your own Mac can do with one.
    if [ -n "${REQUIRE_UNIVERSAL:-}" ]; then cat "build/build-$ARCH.log"; exit 1; fi
  fi
done
[ ${#BINS[@]} -gt 0 ] || { echo "build failed"; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/DisplayToggle"

# App icon from Resources/AppIcon-1024.png (regenerate with: swift scripts/make-icon.swift)
ICONSET=build/AppIcon.iconset
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for S in 16 32 128 256 512; do
  sips -z $S $S Resources/AppIcon-1024.png --out "$ICONSET/icon_${S}x${S}.png" >/dev/null
  sips -z $((S*2)) $((S*2)) Resources/AppIcon-1024.png --out "$ICONSET/icon_${S}x${S}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Display Toggle</string>
  <key>CFBundleDisplayName</key><string>Display Toggle</string>
  <key>CFBundleExecutable</key><string>DisplayToggle</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST

codesign -s - --force --deep "$APP"
echo "architectures: $(lipo -archs "$APP/Contents/MacOS/DisplayToggle")"
echo "done: $APP"
