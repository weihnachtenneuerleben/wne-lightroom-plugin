#!/bin/sh
# Erzeugt dist/WNELightroomPlugin-<Version>.zip für ein GitHub-Release.
# Die Leiste muss schon gebaut sein (sh tools/build-panel.sh, nur auf dem Mac).
# Aufruf aus dem Repo-Ordner: sh tools/zip-plugin.sh
set -e
cd "$(dirname "$0")/.."
INFO=WNELightroomPlugin.lrplugin/Info.lua
V=$(sed -n 's/.*major = \([0-9]*\), minor = \([0-9]*\), revision = \([0-9]*\).*/\1.\2.\3/p' "$INFO")
[ -n "$V" ] || { echo "Version in $INFO nicht gefunden"; exit 1; }
# Leiste aus demselben Stand? Sonst fehlt sie oder passt nicht zum Plugin
APP="WNELightroomPlugin.lrplugin/WNE Leiste.app/Contents"
[ -x "$APP/MacOS/WNE Leiste" ] && [ -f "$APP/_CodeSignature/CodeResources" ] || { echo "FEHLER: WNE Leiste.app fehlt, erst sh tools/build-panel.sh"; exit 1; }
grep -A1 CFBundleShortVersionString "$APP/Info.plist" | grep -qF "<string>$V</string>" || { echo "FEHLER: WNE Leiste.app hat nicht die Version $V"; exit 1; }
mkdir -p dist
OUT="dist/WNELightroomPlugin-$V.zip"
rm -f "$OUT"
zip -r -X "$OUT" WNELightroomPlugin.lrplugin -x '*.DS_Store'
echo "Fertig: $OUT"
