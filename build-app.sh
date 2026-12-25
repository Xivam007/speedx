#!/bin/sh
# Builds SpeedX.app into ./build.
#   --install  also copies the app to ~/Applications
#   --release  also makes build/SpeedX-<version>.zip and .dmg (+ .sha256) for a GitHub release
set -e
cd "$(dirname "$0")"

VERSION="0.2.0"
APP="build/SpeedX.app"

# Universal binary (Apple Silicon + Intel)
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/SpeedX"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SpeedX"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>SpeedX</string>
  <key>CFBundleDisplayName</key><string>SpeedX</string>
  <key>CFBundleIdentifier</key><string>io.github.xivam007.speedx</string>
  <key>CFBundleExecutable</key><string>SpeedX</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature so macOS will run it (not notarized).
codesign --force --sign - "$APP"
echo "Built $APP $VERSION"

if [ "$1" = "--install" ]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/SpeedX.app"
  cp -R "$APP" "$HOME/Applications/SpeedX.app"
  echo "Installed to $HOME/Applications/SpeedX.app"
fi

if [ "$1" = "--release" ]; then
  ZIP="build/SpeedX-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  shasum -a 256 "$ZIP" | tee "$ZIP.sha256"

  DMG="build/SpeedX-$VERSION.dmg"
  STAGE="build/dmg-stage"
  rm -rf "$STAGE" "$DMG"
  mkdir -p "$STAGE"
  ditto "$APP" "$STAGE/SpeedX.app"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "SpeedX" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
  rm -rf "$STAGE"
  shasum -a 256 "$DMG" | tee "$DMG.sha256"
  echo "Release files: $ZIP, $DMG"
fi
