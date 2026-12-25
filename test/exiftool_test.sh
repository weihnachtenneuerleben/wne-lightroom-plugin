#!/bin/sh
# Schreibt das Datumsstichwort mit der mitgelieferten ExifTool wirklich in Dateien.
# Läuft auf Mac, Linux und Windows (Git Bash): sh test/exiftool_test.sh [Lua-Programm]
set -e
cd "$(dirname "$0")/.."
LUA=${1:-lua}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# Leerzeichen, Umlaute und Sonderzeichen in den Pfaden, wie sie vorkommen können
mkdir "$TMP/Mein Plugin & mehr" "$TMP/temp ordner"
cp -R WNELightroomPlugin.lrplugin "$TMP/Mein Plugin & mehr/"
B64='/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDABsSFBcUERsXFhceHBsgKEIrKCUlKFE6PTBCYFVlZF9VXVtqeJmBanGQc1tdhbWGkJ6jq62rZ4C8ybqmx5moq6T/2wBDARweHigjKE4rK06kbl1upKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKSkpKT/wAARCAAIAAgDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwCCiiisCD//2Q=='
printf '%s' "$B64" | base64 -d > "$TMP/Grüße & Küsse 100%.jpg"
D="$TMP"
if command -v cygpath > /dev/null; then D=$(cygpath -w "$TMP"); fi
# zweimal: das Stichwort darf nicht doppelt drinstehen
"$LUA" test/exiftool_test.lua "$D"
"$LUA" test/exiftool_test.lua "$D"
# je einmal in XMP und IPTC
N=$(LC_ALL=C grep -a -o 20261210 "$TMP/Grüße & Küsse 100%.jpg" | wc -l | tr -d ' ')
[ "$N" = 2 ] || { echo "FEHLER: Stichwort $N mal statt 2 mal in der Datei"; exit 1; }
[ -z "$(ls "$TMP/temp ordner")" ] || { echo "FEHLER: temporäre Dateien liegen noch da"; exit 1; }
echo "OK, Stichwort geschrieben"
