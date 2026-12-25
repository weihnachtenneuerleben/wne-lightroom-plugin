#!/bin/sh
# Holt das neueste Release von wne-lightroom-presets nach presets/ im Plugin
# (Rückfall ohne Internet). Ersetzt den Ordner erst, wenn alles geladen ist.
# Aufruf aus dem Repo-Ordner: sh tools/update-presets.sh
# Braucht gh (angemeldet oder GH_TOKEN) und curl.
set -e
cd "$(dirname "$0")/.."
REPO=weihnachtenneuerleben/wne-lightroom-presets
P=WNELightroomPlugin.lrplugin/presets
TAG=$(gh api "repos/$REPO/releases/latest" --jq .tag_name)
case "$TAG" in ''|*[!A-Za-z0-9._-]*) echo "FEHLER: ungültiger Tag '$TAG'"; exit 1;; esac
if [ "$(tr -d ' \r\n' < "$P/VERSION")" = "$TAG" ]; then
	echo "ok: presets/ ist schon $TAG"
	exit 0
fi
RAW="https://raw.githubusercontent.com/$REPO/$TAG"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
NEW="$TMP/presets"
mkdir "$NEW"
curl -fsSL -o "$NEW/manifest.txt" "$RAW/manifest.txt"
grep -v '^[[:space:]]*#' "$NEW/manifest.txt" | grep '|' | cut -d'|' -f2 | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' > "$TMP/files"
[ -s "$TMP/files" ] || { echo "FEHLER: manifest.txt ohne Presets"; exit 1; }
while IFS= read -r f; do
	case "$f" in *..*|/*) echo "FEHLER: ungültiger Pfad $f"; exit 1;; esac
	mkdir -p "$NEW/$(dirname "$f")"
	curl -fsSL -o "$NEW/$f" "$RAW/$(printf '%s' "$f" | sed 's/ /%20/g; s/&/%26/g')"
done < "$TMP/files"
curl -fsSL -o "$NEW/iso-regeln.txt" "$RAW/iso-regeln.txt"
printf '%s\n' "$TAG" > "$NEW/VERSION"
rm -rf "$P"
cp -R "$NEW" "$P"
echo "Fertig: presets/ ist jetzt $TAG"
