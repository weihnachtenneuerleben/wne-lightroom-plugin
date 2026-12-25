#!/bin/sh
# Legt das Perl für Windows nach WNELightroomPlugin.lrplugin/perl-windows. macOS bringt
# Perl mit, Windows nicht. Quelle: das Windows-Paket von exiftool.org (Strawberry
# Perl). ExifTool selbst kommt für beide Systeme aus WNELightroomPlugin.lrplugin/exiftool.
# Aufruf aus dem Repo-Ordner: sh tools/update-perl-windows.sh [schon geladene Zip]
# Für eine neue Fassung VERSION und SUM anpassen (https://exiftool.org/checksums.txt).
set -e
cd "$(dirname "$0")/.."
VERSION=13.71
SUM=5f3fbd6803f8e5850aa7c998e3d482b7c3cd6bd2729d642cfa3d7fd85953bd09
P=WNELightroomPlugin.lrplugin/perl-windows
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
ZIP="$1"
if [ -z "$ZIP" ]; then
	ZIP="$TMP/exiftool.zip"
	curl -fL -o "$ZIP" "https://sourceforge.net/projects/exiftool/files/exiftool-${VERSION}_64.zip/download"
fi
[ "$(shasum -a 256 "$ZIP" | cut -d' ' -f1)" = "$SUM" ] || { echo "FEHLER: Prüfsumme von $ZIP stimmt nicht"; exit 1; }
unzip -q "$ZIP" -d "$TMP/x"
# im Paket sind Ordner schreibgeschützt
chmod -R u+rwX "$TMP/x"
F="$TMP/x/exiftool-${VERSION}_64/exiftool_files"
NEW="$TMP/neu"
mkdir "$NEW"
cp "$F"/perl.exe "$F"/*.dll "$F"/LICENSE "$F"/Licenses_Strawberry_Perl.zip "$NEW/"
cp -R "$F/lib" "$NEW/lib"
# schon im Ordner exiftool vorhanden, oder nur für Perls eigene Tests
rm -rf "$NEW/lib/Image" "$NEW/lib/Test" "$NEW/lib/TAP"
rm -f "$NEW"/lib/File/RandomAccess.*
cat > "$NEW/LIESMICH.txt" <<TXT
Perl für Windows (Strawberry Perl, https://strawberryperl.com/), entnommen aus
exiftool-${VERSION}_64.zip von https://exiftool.org/ (Paket von Oliver Betz).
Führt unter Windows die ExifTool im Ordner exiftool aus. Unverändert bis auf
weggelassene Teile, siehe tools/update-perl-windows.sh im Repo.
Lizenzen: LICENSE und Licenses_Strawberry_Perl.zip
TXT
rm -rf "$P"
mv "$NEW" "$P"
echo "Fertig: $P ($(du -sh "$P" | cut -f1 | tr -d ' '))"
