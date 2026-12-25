#!/bin/sh
# Prüft vor einem Release (lokal oder in GitHub Actions):
# 1. Tag passt zur Version in Info.lua (sonst prüft "Update installieren" ins Leere)
# 2. presets/ entspricht dem neuesten Release von wne-lightroom-presets
# Aufruf aus dem Repo-Ordner: sh tools/check-release.sh v0.8.0
# Braucht gh (angemeldet oder GH_TOKEN) und curl.
set -e
cd "$(dirname "$0")/.."
TAG="$1"
[ -n "$TAG" ] || { echo "Aufruf: sh tools/check-release.sh v<Version>"; exit 1; }
INFO=WNELightroomPlugin.lrplugin/Info.lua
V=$(sed -n 's/.*major = \([0-9]*\), minor = \([0-9]*\), revision = \([0-9]*\).*/\1.\2.\3/p' "$INFO")
if [ "$TAG" != "v$V" ]; then
	echo "FEHLER: Tag $TAG passt nicht zur Version $V in $INFO (erwartet v$V)"
	exit 1
fi
echo "ok: Tag $TAG passt zu Info.lua"

REPO=weihnachtenneuerleben/wne-lightroom-presets
LATEST=$(gh api "repos/$REPO/releases/latest" --jq .tag_name)
P=WNELightroomPlugin.lrplugin/presets
HAVE=$(tr -d ' \r\n' < "$P/VERSION")
if [ "$HAVE" != "$LATEST" ]; then
	echo "FEHLER: $P/VERSION ist $HAVE, neuestes Preset-Release ist $LATEST"
	exit 1
fi
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
RAW="https://raw.githubusercontent.com/$REPO/$LATEST"
curl -fsSL -o "$TMP/manifest.txt" "$RAW/manifest.txt"
cmp -s "$TMP/manifest.txt" "$P/manifest.txt" || { echo "FEHLER: $P/manifest.txt weicht von $LATEST ab"; exit 1; }
FAIL=0
grep -v '^[[:space:]]*#' "$P/manifest.txt" | grep '|' | cut -d'|' -f2 | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' > "$TMP/files"
while IFS= read -r f; do
	url="$RAW/$(printf '%s' "$f" | sed 's/ /%20/g; s/&/%26/g')"
	if curl -fsSL -o "$TMP/x" "$url" && cmp -s "$TMP/x" "$P/$f"; then
		echo "ok: $f"
	else
		echo "FEHLER: $f weicht von $LATEST ab"
		FAIL=1
	fi
done < "$TMP/files"
# ISO-Regeln: im Release vorhanden -> identisch mitliefern; sonst auch nicht mitliefern
if curl -fsSL -o "$TMP/iso" "$RAW/iso-regeln.txt" 2>/dev/null; then
	if cmp -s "$TMP/iso" "$P/iso-regeln.txt"; then echo "ok: iso-regeln.txt"; else echo "FEHLER: iso-regeln.txt weicht von $LATEST ab"; FAIL=1; fi
elif [ -e "$P/iso-regeln.txt" ]; then
	echo "FEHLER: $P/iso-regeln.txt gibt es in $LATEST nicht"; FAIL=1
fi
[ "$FAIL" = 0 ] || exit 1
echo "ok: presets/ entspricht Preset-Release $LATEST"
