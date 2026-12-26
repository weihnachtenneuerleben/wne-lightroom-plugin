# WNE Lightroom Plugin

Plugin für Lightroom Classic, für das Fototeam von [Weihnachten neu erleben](https://weihnachten-neu-erleben.de/). Es hält die gemeinsamen Presets aktuell, setzt deinen Namen in die exportierten Dateinamen, passt die Rauschreduzierung an die ISO an und schreibt beim Export das Aufnahmedatum als Stichwort in die Fotos.

![Presets aktuell, weniger Rauschen, Export fertig benannt](bilder/ueberblick.svg)

## Installieren

1. Die Zip-Datei der [neuesten Version](https://github.com/weihnachtenneuerleben/wne-lightroom-plugin/releases/latest) laden und entpacken.
2. Den entpackten Ordner mit der Endung `.lrplugin` an einen festen Ort legen, z. B. `Dokumente/Lightroom Plugins`.
3. In Lightroom **Datei > Zusatzmodul-Manager > Hinzufügen** wählen und den Ordner auswählen.

## Benutzen

Alles liegt unter **Datei > Plug-in-Extras**.

**Presets synchronisieren...** Beim ersten Mal Vor- und Nachnamen eintragen, dann **Installieren / aktualisieren**. Danach Lightroom neu starten, damit die Entwicklungs-Presets erscheinen. Gibt es später neue Presets, meldet sich das Plugin beim Start.

**Rauschreduzierung nach ISO...** Raw-Fotos auswählen und aufrufen. Du siehst vorher, was sich ändert, und kannst alles in einem Schritt rückgängig machen. Ohne Auswahl gilt es für alle Fotos im Filmstreifen.

![Vorher und nachher: Das Rauschen bei hoher ISO ist verringert (schematisch)](bilder/rauschreduzierung.svg)

**Datumsstichwort:** Im Export-Preset „WNE Social Media“ ist es schon dabei. Für eigene Exporte im Export-Dialog links unten **WNE Datumsstichwort** einfügen.

![Exportierter Dateiname aus Datum, Uhrzeit, deinem Namen und Originalname, dazu das Datum als Stichwort](bilder/export.svg)

**Leiste einblenden** (nur Mac, noch in Erprobung): Eine kleine Leiste bleibt über Lightroom und passt mit einem Klick die Rauschreduzierung an, weist Stories zu und exportiert. **⌃W** blendet sie aus und wieder ein, das Kürzel änderst du in ihren Einstellungen. Die mitgelieferten Stories sind erfundene Beispiele.

Beim ersten Mal blockiert macOS die Leiste, weil sie nicht von Apple geprüft ist. So gibst du sie einmalig frei:

1. In der Warnung auf **Fertig** klicken, nicht auf „In den Papierkorb legen“.
2. **Systemeinstellungen > Datenschutz & Sicherheit** öffnen und unten bei „WNE Leiste“ auf **Dennoch öffnen** klicken.
3. Die Leiste in Lightroom noch einmal einblenden.

Ohne Leiste funktioniert alles andere trotzdem.

## Aktualisieren

Eine neue Version zeigt der **Zusatzmodul-Manager** beim WNE Lightroom Plugin unter **Updates**.

- **Mac:** **Update installieren** klicken und Lightroom neu starten.
- **Windows:** Die neue Zip laden, den alten Plugin-Ordner ersetzen und Lightroom neu starten.

## Gut zu wissen

- Deine eigenen Presets bleiben unberührt.
- Deinen Namen änderst du unter **Datei > Plug-in-Extras > Einstellungen...**
- Die Lightroom-Einstellung „Vorgaben mit Katalog speichern“ muss aus sein, sonst findet das Plugin die Presets nicht.

Technik, Regeln und Veröffentlichung: [ENTWICKLUNG.md](ENTWICKLUNG.md). Lizenz: [MIT](LICENSE), enthält [ExifTool](https://exiftool.org/) von Phil Harvey.
