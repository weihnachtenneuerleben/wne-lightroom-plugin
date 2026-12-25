#!/bin/sh
# Baut die schwebende Leiste (panel/) nach WNELightroomPlugin.lrplugin/WNE Leiste.app.
# Nur auf dem Mac, braucht die Command Line Tools. Lokal signiert, nicht von
# Apple beglaubigt: für die Weitergabe reicht das noch nicht.
# Aufruf aus dem Repo-Ordner: sh tools/build-panel.sh
set -e
cd "$(dirname "$0")/.."
V=$(sed -n 's/.*major = \([0-9]*\), minor = \([0-9]*\), revision = \([0-9]*\).*/\1.\2.\3/p' WNELightroomPlugin.lrplugin/Info.lua)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/WNE Leiste.app"
mkdir -p "$APP/Contents/MacOS"
# ARCHS=arm64 baut schneller, nur für den eigenen Mac
PIDS=
for ARCH in ${ARCHS:-arm64 x86_64}; do
	swiftc -O -swift-version 5 -target "$ARCH-apple-macos13.0" -o "$TMP/bin-$ARCH" panel/*.swift &
	PIDS="$PIDS $!"
done
for P in $PIDS; do wait "$P"; done
lipo -create "$TMP"/bin-* -output "$APP/Contents/MacOS/WNE Leiste"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>CFBundleExecutable</key><string>WNE Leiste</string>
	<key>CFBundleIdentifier</key><string>com.github.weihnachtenneuerleben.wnepresetsync.leiste</string>
	<key>CFBundleName</key><string>WNE Leiste</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$V</string>
	<key>CFBundleVersion</key><string>$V</string>
	<key>LSMinimumSystemVersion</key><string>13.0</string>
	<key>LSUIElement</key><true/>
	<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
rm -rf "WNELightroomPlugin.lrplugin/WNE Leiste.app"
mv "$APP" WNELightroomPlugin.lrplugin/
echo "Fertig: WNELightroomPlugin.lrplugin/WNE Leiste.app ($V)"
