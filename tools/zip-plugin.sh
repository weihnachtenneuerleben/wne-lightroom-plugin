#!/bin/sh
# Erzeugt dist/WNELightroomPlugin-<Version>.zip für ein GitHub-Release.
# Aufruf aus dem Repo-Ordner: sh tools/zip-plugin.sh
set -e
cd "$(dirname "$0")/.."
INFO=WNELightroomPlugin.lrplugin/Info.lua
V=$(sed -n 's/.*major = \([0-9]*\), minor = \([0-9]*\), revision = \([0-9]*\).*/\1.\2.\3/p' "$INFO")
[ -n "$V" ] || { echo "Version in $INFO nicht gefunden"; exit 1; }
mkdir -p dist
OUT="dist/WNELightroomPlugin-$V.zip"
rm -f "$OUT"
zip -r -X "$OUT" WNELightroomPlugin.lrplugin -x '*.DS_Store'
echo "Fertig: $OUT"
