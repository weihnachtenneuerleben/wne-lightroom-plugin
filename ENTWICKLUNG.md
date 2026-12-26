# Entwicklung und Technik

Hintergründe zum [WNE Lightroom Plugin](README.md): was es auf dem Rechner tut, wie die Regeln funktionieren und wie eine neue Version entsteht.

Bis Version 0.13 hieß das Plugin „Preset Sync“. Wer es so installiert hat, entfernt es einmal im Zusatzmodul-Manager und fügt den neuen Ordner hinzu; Name und Einstellungen bleiben.

## Prüfung beim Start

Kurz nach dem Start von Lightroom prüft das Plugin im Hintergrund, ob es neue Presets oder eine neue Plugin-Version gibt, höchstens alle 6 Stunden bei GitHub. Es meldet sich nur, wenn etwas zu tun ist, und zu demselben Stand nur einmal. **Jetzt aktualisieren** installiert neue Presets direkt. Ohne Internet bleibt es still. Abschalten: Zusatzmodul-Manager > WNE Lightroom Plugin > **Einstellungen**.

## Plugin aktualisieren

Gibt es eine neue Plugin-Version, steht oben im Fenster ein Hinweis. Außerdem zeigt **Datei > Zusatzmodul-Manager > WNE Lightroom Plugin** im Bereich **Updates** den Stand, mit **Erneut prüfen**, **Was ist neu** und **Update installieren**.

- **Mac:** **Update installieren** lädt die neue Version, prüft sie und ersetzt den Plugin-Ordner. Danach Lightroom neu starten. Presets und Name bleiben erhalten.
- **Windows:** Zip über **Was ist neu** laden, entpacken, den alten Ordner `WNELightroomPlugin.lrplugin` damit ersetzen und Lightroom neu starten.

Das Fenster merkt sich die Abfrage 6 Stunden, der Zusatzmodul-Manager fragt jedes Mal neu.

## Woher die Presets kommen

1. Neuestes Release von [wne-lightroom-presets](https://github.com/weihnachtenneuerleben/wne-lightroom-presets). Es wird einmal heruntergeladen und unter `Adobe/Lightroom/WNE Lightroom Plugin/Paket` zwischengespeichert.
2. Ohne Internet: das zuletzt heruntergeladene oder das im Plugin mitgelieferte Paket (`presets/`), je nachdem, welches neuer ist.

Unten im Fenster steht, welches Paket gerade gilt.

## Was das Plugin auf dem Rechner tut

| Art | Ziel (Mac) | Ziel (Windows) |
| --- | --- | --- |
| Entwicklung (.xmp) | `~/Library/Application Support/Adobe/CameraRaw/Settings/WNE` | `%APPDATA%\Adobe\CameraRaw\Settings\WNE` |
| Export (.lrtemplate) | `~/Library/Application Support/Adobe/Lightroom/Export Presets/WNE` | `%APPDATA%\Adobe\Lightroom\Export Presets\WNE` |

- Es schreibt nur in die Unterordner `WNE`. Eigene Presets bleiben unberührt.
- Liegt ein WNE-Preset mit gleicher Kennung an anderer Stelle (z. B. vom Vorjahr unter „Benutzervorgaben“), wird diese Datei ins Backup verschoben und das Preset nach `WNE` gelegt. So erscheint es nur einmal.
- Eine WNE-Datei mit anderem Inhalt wird vor dem Überschreiben gesichert.
- Das Backup liegt unter `Adobe/Lightroom/WNE Lightroom Plugin/Backup/<Zeitpunkt>`, mit dem ursprünglichen Ordnerpfad.
- Nicht unterstützt: die Lightroom-Einstellung „Vorgaben mit Katalog speichern“. Dann liegen Presets beim Katalog, und das Plugin findet sie nicht.

## Datumsstichwort

Das Plugin bringt die Nachbearbeitungsaktion **WNE Datumsstichwort** mit (Export-Dialog, links unter „Nachbearbeitungsaktionen“). Sie schreibt das Aufnahmedatum als Stichwort `JJJJMMTT`, z. B. `20261210`, in jede exportierte Datei, zusätzlich zu den vorhandenen Stichwörtern und ohne Doppel.

Dafür liegt [ExifTool](https://exiftool.org/) von Phil Harvey im Plugin (Ordner `exiftool`). Auf dem Mac läuft sie mit dem Perl von macOS, unter Windows (64 Bit) mit dem mitgelieferten im Ordner `perl-windows`. Der entsteht mit `sh tools/update-perl-windows.sh`. In Lightroom unter Windows noch nicht getestet.

## Rauschreduzierung nach ISO

Datei > Plug-in-Extras > **Rauschreduzierung nach ISO...** setzt für die ausgewählten Raw-Fotos die Luminanz- und Farb-Rauschreduzierung nach den Team-Regeln.

- Die Regeln stehen in `iso-regeln.txt` im Preset-Repo und kommen mit dem Preset-Release. Je Kamera gibt es eine Zeile für Luminanz und optional eine für Farbe: ISO-Bereich, in dem der Wert logarithmisch steigt (darunter gilt der Lightroom-Standard), Zuschläge für angehobene Belichtung und Tiefen (Tiefen in Prozent oder Punkten), Obergrenze und ob nur Werte auf dem Lightroom-Standard geändert werden, sodass von Hand gesetzte Werte bleiben. Für jede Art gilt die genaueste Zeile: Modell vor Hersteller vor Standard; ohne passende Zeile bleibt der Wert.
- Vorher zeigt ein Fenster, wie viele Fotos sich ändern, je Kamera mit der verwendeten Regel. Erst „… Fotos anpassen“ wendet es an, rückgängig in einem Schritt.
- Ist nichts ausgewählt, gilt es für alle Fotos im Filmstreifen; das Fenster sagt das dazu.
- Übersprungen werden JPEGs, Videos, HDR- und Pano-DNGs und Fotos ohne ISO. Geänderte Fotos bekommen das Stichwort aus der Datei (z. B. `auto-iso-update`).

## Leiste (Prototyp, nur Mac)

Datei > Plug-in-Extras > **Leiste einblenden** zeigt eine kleine Leiste, die beim Arbeiten über Lightroom bleibt. Sie zeigt, wie viele der ausgewählten Fotos Rauschreduzierung brauchen, und den Stand der Presets. **Anpassen** wendet die Regeln direkt an, **Vorschau …** zeigt vorher die Liste. **Farbe + Rauschreduzierung** gibt allen noch unbearbeiteten Raw-Fotos der Auswahl in einem Schritt das Preset „farbe“ und die passende Rauschreduzierung; schon bearbeitete Fotos bleiben, wie sie sind. Die Werte kommen direkt aus dem Preset-Paket, ein neues „farbe“ gilt also ohne Neustart. Ohne Auswahl macht die Leiste nichts. Sie lässt sich überall anfassen und verschieben; der Pfeil oben rechts klappt sie zu einer schmalen Zeile ein. Platz und Form merkt sie sich.

**Tastenkürzel:** ⌃W blendet die Leiste aus und wieder ein, solange Lightroom vorne ist; ausgeblendet läuft sie weiter. In den Einstellungen lässt sich ein anderes wählen oder das Kürzel entfernen. Es braucht Control, weil Lightroom fast alle anderen Kombinationen selbst nutzt; die wenigen dort und in macOS belegten sind gesperrt. Gespeichert wird es in den Einstellungen der Leiste, nicht im Plugin (`Shortcut.swift`). Das × beendet die Leiste, dann hilft nur das Menü.

**Stories:** Darunter stehen Stories aus einer Textdatei, nach Bereichen gegliedert. Ein Klick gibt den ausgewählten Fotos die Stichwörter der Story, ein Foto darf mehrere haben. Haben schon alle Fotos die Story, entfernt der Klick sie wieder; Stichwörter, die eine andere Story des Fotos braucht, bleiben. Beides ist ein Rückgängig-Schritt. Die mitgelieferte `stories.txt` enthält erfundene Beispiele und erklärt den Aufbau; solange sie gilt, heißt der Abschnitt „Stories (Beispiele)“. Eine eigene Liste unter `Adobe/Lightroom/WNE Lightroom Plugin/stories.txt` geht vor und bleibt bei Updates erhalten. Unter Windows gibt es die Zuweisung noch nicht.

**Exportieren:** Der Knopf unter den Stories exportiert die ausgewählten Fotos ohne Export-Dialog (`Export.lua`), mit WNE Social Media oder dem Preset, das in den Einstellungen gewählt ist. Wählbar sind auch eigene Presets, sofern sie auf die Festplatte in einen festen Ordner exportieren und keine Aktionen anderer Zusatzmodule enthalten. Eine Nachbearbeitung wie „In anderer Anwendung öffnen“ führt der Knopf nicht aus. Fehlt das gewählte Preset, exportiert er nichts. Er ist frei, sobald jedes ausgewählte Foto eine Story hat. Größe, Ordner und Dateiname kommen aus dem Preset. Ohne eingetragenen Namen führt er stattdessen zum Namensfeld. Das Datumsstichwort schreibt der Export selbst.

**Einstellungen:** Zahnrad, Name oben in der Leiste und **Datei > Plug-in-Extras > Einstellungen...** führen zur selben Ansicht: Name, Installieren, Neu prüfen, Plugin-Update, Preset für den Export-Knopf, Tastenkürzel und zwei Schalter für den Start von Lightroom (die Leiste kommt, sobald der Katalog antwortet). Ohne Leiste, also auch unter Windows, öffnet der Menüpunkt ein kleines Fenster (`Settings.lua`). Nach neuen Entwicklungs-Presets oder einem Plugin-Update steht unten „Bitte Lightroom neu starten“, bis das geschehen ist. Nur solange diese Ansicht offen ist und jemand in ein Namensfeld klickt, bekommt die Leiste die Tastatur. Das Fenster **Presets synchronisieren...** bleibt im Menü, für Windows und falls macOS die Leiste blockiert.

Die Leiste ist ein kleines Programm im Plugin-Ordner (`WNE Leiste.app`, Quelltext in `panel/`). Ist ein anderes Programm vorne, bleibt die Leiste über dem Fenster von Lightroom liegen, aber hinter dem anderen. Sie beendet sich mit Lightroom und braucht keine Freigabe für Bedienungshilfen. Das Programm ist nicht von Apple beglaubigt: Nach einem Download im Browser muss man es einmal in den Systemeinstellungen freigeben. Die fertige App liegt nicht im Repo, GitHub baut sie bei jedem Release aus dem Quelltext. Selbst bauen: `sh tools/build-panel.sh`, testen: `sh test/panel_test.sh`.

## Presets ändern und Plugin veröffentlichen

**Presets ändern:** im Repo [wne-lightroom-presets](https://github.com/weihnachtenneuerleben/wne-lightroom-presets), Anleitung dort. Erst ein neues Release kommt bei den Fotografen an.

**Plugin veröffentlichen:**

1. Version in `WNELightroomPlugin.lrplugin/Info.lua` erhöhen (und in `test/logic_test.lua`).
2. `sh tools/update-presets.sh` holt das neueste Preset-Release nach `presets/` (Rückfall ohne Internet). GitHub macht das beim Release auch selbst, falls es vergessen wurde.
3. Die Änderung über einen Pull Request nach `main` bringen. `main` ist geschützt: Direkt pushen geht nicht, und die Tests müssen grün sein.
4. Auf dem neuen Stand von `main` einen Tag `v<Version>` setzen. Die Nachricht wird zum Release-Text:

   ```
   git tag -a v0.8.0 -m "Was sich geändert hat"
   git push origin v0.8.0
   ```

GitHub holt dann das neueste Preset-Paket, führt die Tests aus (Lua 5.1 wie in Lightroom), prüft mit `tools/check-release.sh`, dass Tag und `Info.lua` zusammenpassen und `presets/` dem neuesten Preset-Release entspricht, baut auf einem Mac die Leiste und danach die Zip mit `tools/zip-plugin.sh` und legt das Release an. Schlägt etwas fehl, entsteht kein Release; den Fehler zeigt der Reiter **Actions**. Beide Skripte laufen auch lokal.

## Tests

```
lua test/logic_test.lua
lua test/iso_test.lua
lua test/ui_test.lua
lua test/ui_test.lua windows
sh test/exiftool_test.sh
```

`ui_test.lua windows` stellt Lightroom unter Windows nach. `exiftool_test.sh` schreibt das Datumsstichwort wirklich in Dateien; GitHub führt es auch auf einem Windows-Rechner aus.

## Lizenz

MIT, siehe [LICENSE](LICENSE). Die mitgelieferte ExifTool steht unter der Lizenz von Perl (siehe `WNELightroomPlugin.lrplugin/exiftool/README`), ebenso das Perl für Windows (Lizenzen in `WNELightroomPlugin.lrplugin/perl-windows`).
