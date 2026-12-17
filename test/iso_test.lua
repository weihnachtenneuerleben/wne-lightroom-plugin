-- Tests für IsoRules (Rauschreduzierung nach ISO): lua test/iso_test.lua
package.path = 'WNEPresetSync.lrplugin/?.lua;' .. package.path
local R = require 'IsoRules'

local n = 0
local function eq(a, b, what)
	n = n + 1
	if a ~= b then error(what .. ': erwartet ' .. tostring(b) .. ', bekommen ' .. tostring(a), 2) end
end
local function fails(text, part, what)
	local c, e = R.parse(text)
	eq(c, nil, what)
	eq(e:find(part, 1, true) ~= nil, true, what .. ' (' .. tostring(e) .. ')')
end

local text = [[
# Kamera | Art | ISO von-bis | Wert von-bis | je +1 EV | je +10 Tiefen | höchstens | nur bei Standard
Standard   | Luminanz | 1600-16000 | 0-30 | +10 | +10% | 50 | ja
Nikon Z6_3 | Luminanz | 1600-6400  | 0-50 | +10 | +0   | 50 | nein
Nikon Z6_3 | Farbe    | 1600-6400  | 0-50 | +10 | +10  | 50 | nein
Olympus    | Luminanz |  800-1600  | 0-40 | +10 | +10% | 50 | nein
Stichwort  | auto-iso-update
]]
local cfg, err = R.parse(text)
eq(err, nil, 'gültige Datei')
eq(#cfg.rules, 4, 'vier Regeln')
eq(cfg.keyword, 'auto-iso-update', 'Stichwort')
eq(cfg.rules[1].shadowPct, true, 'Tiefen in Prozent')
eq(cfg.rules[3].shadowPct, false, 'Tiefen in Punkten')
eq(cfg.rules[3].art, 'farbe', 'Art Farbe')
eq(cfg.rules[1].onlyDefault, true, 'nur bei Standard')

-- Fehler mit Zeilennummer
fails('Kamera | Art | ISO von-bis | Wert von-bis | je +1 EV | je +10 Tiefen | höchstens | nur bei Standard', 'Art muss', 'Kopfzeile ohne # ist keine Regel')
fails('Standard | Luminanz | 3200-1600 | 0-40 | +10 | +10% | 50 | ja', 'Zeile 1: ISO', 'ISO verkehrt herum')
fails('Standard | Luminanz | 1600-3200 | 0-140 | +10 | +10% | 50 | ja', 'Wert von-bis', 'Wert über 100')
fails('Standard | Luminanz | 1600-3200 | 0-40 | +10 | 50 | ja', '8 Felder', 'zu wenig Felder')
fails('Standard | Schärfe | 1600-3200 | 0-40 | +10 | +10% | 50 | ja', 'Luminanz oder Farbe', 'unbekannte Art')
fails('Standard | Luminanz | 1600-3200 | 0-40 | +10 | 10 pt | 50 | ja', 'Tiefen', 'Tiefen mit Einheit pt')
fails('Standard | Luminanz | 1600-3200 | 0-40 | +10 | +10% | 50 | vielleicht', 'ja oder nein', 'nur bei Standard ungültig')
fails('Standard | Luminanz | 1600-3200 | 0-40 | +10 | +10% | 50 | ja\nstandard | luminanz | 100-200 | 0-1 | 0 | 0 | 1 | nein', 'Zeile 2: standard / Luminanz steht doppelt', 'doppelt')
eq(R.parse('Standard | Luminanz | 1600-3200 | 0-40 | +10 | +10% | 50 | ja\nStandard | Farbe | 1600-3200 | 0-40 | +10 | +10% | 50 | ja') ~= nil, true, 'Luminanz und Farbe je Kamera')
fails('Stichwort | a;b', 'Stichwort', 'Stichwort mit Sonderzeichen')
eq(select(2, R.parse('')), 'iso-regeln.txt enthält keine Regel', 'leere Datei')
eq(select(2, R.parse(nil)), 'iso-regeln.txt fehlt', 'keine Datei')

-- Zuordnung je Art: Modell vor Hersteller vor Standard
local r, how = R.match(cfg.rules, 'Nikon', 'NIKON Z6_3', 'luminanz')
eq(r.name, 'Nikon Z6_3', 'Modell')
eq(how, 'Modell', 'wie genau')
eq(R.match(cfg.rules, 'Nikon', 'NIKON Z6_3', 'farbe').name, 'Nikon Z6_3', 'Farbe Modell')
r, how = R.match(cfg.rules, 'NIKON CORPORATION', 'NIKON Z 6_2', 'luminanz')
eq(r.name, 'Standard', 'andere Nikon nimmt Standard')
eq(how, 'Standard', 'wie genau: Standard')
eq(R.match(cfg.rules, 'NIKON CORPORATION', 'NIKON Z 6_2', 'farbe'), nil, 'keine Farb-Regel: Farbe bleibt')
eq(R.match(cfg.rules, 'OLYMPUS CORPORATION', 'E-M1MarkIII', 'luminanz').name, 'Olympus', 'Hersteller als erstes Wort')
eq(R.match(cfg.rules, 'OM Digital Solutions', 'OM-1', 'luminanz').name, 'Olympus', 'OM System zählt als Olympus')
eq(R.match(cfg.rules, 'OLYMPUSX', 'A', 'luminanz').name, 'Standard', 'kein Teilwort-Treffer')
local sony = R.parse('Sony ILCE-7M3 | Luminanz | 100-200 | 0-1 | 0 | 0 | 1 | nein')
eq(R.match(sony.rules, 'SONY', 'ILCE-7M3', 'luminanz').name, 'Sony ILCE-7M3', 'Hersteller plus Modell')
eq(R.match(sony.rules, 'SONY', 'ILCE-7M4', 'luminanz'), nil, 'ohne Standard keine Regel')

-- Werte Canon-Standard (1600-16000 -> 0-30, +10/EV, +10 %/+10 Tiefen, max 50)
local std = cfg.rules[1]
eq(R.value(std, 800, 0, 0), 0, 'unter dem Bereich')
eq(R.value(std, 3200, 0, 0), 9, 'ISO 3200')
eq(R.value(std, 5060, 0, 0), 15, 'logarithmische Mitte')
eq(R.value(std, 6400, 0, 0), 18, 'ISO 6400')
eq(R.value(std, 25600, 0, 0), 30, 'über dem Bereich')
eq(R.value(std, 6400, 0.5, 30), 30, 'Beispiel: 18 + 5 = 23, +30 % = 29,9')
eq(R.value(std, 1600, -1, -30), 0, 'Absenken zählt nicht')
eq(R.value(std, 16000, 3, 50), 50, 'Obergrenze')

-- Werte Nikon Z6_3 (1600-6400 -> 0-50; Farbe +10 Punkte je +10 Tiefen)
local zl, zf = cfg.rules[2], cfg.rules[3]
eq(R.value(zl, 3200, 0, 0), 25, 'Z6_3 Luminanz ISO 3200')
eq(R.value(zl, 4500, 0, 0), 37, 'Z6_3 Luminanz ISO 4500')
eq(R.value(zl, 3200, 0, 40), 25, 'Z6_3 Tiefen +0')
eq(R.value(zf, 3200, 0, 20), 45, 'Z6_3 Farbe 25 + 2 x 10 Punkte')
eq(R.value(zf, 3200, 1, 20), 50, 'Z6_3 Farbe mit Obergrenze')
eq(R.value(zf, 720, 0, 0), 25, 'Z6_3 Farbe unter dem Bereich: Lightroom-Standard 25')
eq(R.value(zf, 1600, 0, 0), 0, 'Z6_3 Farbe an der unteren Grenze: Startwert')
eq(R.value(zf, 720, 1, 20), 50, 'Zuschläge auch unter dem Bereich')
eq(R.value(zl, 720, 0.5, 0), 5, 'Luminanz unter dem Bereich mit +0,5 EV')

-- Fotos
eq(R.isRaw('RAW', '/a/b.NEF'), true, 'NEF')
eq(R.isRaw('DNG', '/a/b.dng'), true, 'DNG')
eq(R.isRaw('DNG', '/a/b-HDR.dng'), false, 'HDR-DNG')
eq(R.isRaw('DNG', '/a/b-HDR-2.dng'), false, 'HDR-DNG mit Nummer')
eq(R.isRaw('DNG', '/a/b-Pano.dng'), false, 'Pano-DNG')
eq(R.isRaw('JPG', '/a/b.jpg'), false, 'JPEG')
eq(R.plan(cfg.rules, { fileFormat = 'JPG', iso = 3200 }).reason, 'kein Raw', 'JPEG übersprungen')
eq(R.plan(cfg.rules, { fileFormat = 'RAW', path = '/a.NEF' }).reason, 'keine ISO', 'ohne ISO')
eq(R.plan(sony.rules, { fileFormat = 'RAW', path = '/a.ARW', make = 'SONY', model = 'X', iso = 100 }).reason, 'keine Regel', 'ohne Regel')

-- Canon-Standard: nur bei 0, Farbe bleibt
local c = { fileFormat = 'RAW', path = '/a.CR2', make = 'Canon', model = 'Canon EOS 5D Mark IV', iso = 16000, lum = 0, color = 25 }
local p = R.plan(cfg.rules, c)
eq(p.state, 'change', 'Canon ändern')
eq(p.lum, 30, 'ISO 16000 -> 30')
eq(p.color, nil, 'Farbe ohne Regel bleibt')
eq(p.used.luminanz.rule.name, 'Standard', 'benutzte Regel')
eq(p.used.farbe, nil, 'keine Farb-Regel benutzt')
c.lum = 12
eq(R.plan(cfg.rules, c).state, 'same', 'von Hand gesetzt bleibt')
c.lum = nil
eq(R.plan(cfg.rules, c).lum, 30, 'fehlender Wert zählt als Standard')
c.iso, c.lum = 800, 0
eq(R.plan(cfg.rules, c).state, 'same', 'unter dem Bereich bleibt 0')

-- Nikon Z6_3: immer setzen, auch Farbe
local z = { fileFormat = 'RAW', path = '/a.NEF', make = 'Nikon', model = 'NIKON Z6_3', iso = 3200, lum = 12, color = 25 }
p = R.plan(cfg.rules, z)
eq(p.lum, 25, 'Z6_3 überschreibt von Hand gesetzte Luminanz')
eq(p.color, nil, 'Z6_3 Farbe stimmt schon')
z.iso = 720
p = R.plan(cfg.rules, z)
eq(p.lum, 0, 'Z6_3 ISO 720 Luminanz zurück auf 0')
eq(p.color, nil, 'Z6_3 ISO 720 Farbe bleibt 25')
z.lum = 0
eq(R.plan(cfg.rules, z).state, 'same', 'Z6_3 unbearbeitet unter dem Bereich: nichts zu tun')
z.exposure = 1
p = R.plan(cfg.rules, z)
eq(p.lum, 10, 'Z6_3 ISO 720 +1 EV Luminanz')
eq(p.color, 35, 'Z6_3 ISO 720 +1 EV Farbe')

-- Farbe nur bei Standard 25
local fc = R.parse('Standard | Farbe | 1600-3200 | 25-40 | 0 | 0 | 50 | ja').rules
eq(R.plan(fc, { fileFormat = 'RAW', path = '/a', iso = 3200, color = 25 }).color, 40, 'Farbe auf Standard wird gesetzt')
eq(R.plan(fc, { fileFormat = 'RAW', path = '/a', iso = 3200, color = 10 }).state, 'same', 'Farbe von Hand bleibt')

-- Referenz-Messwerte aus Lightroom (Nikon Z6_3, ISO 1600-64000 -> 0-50, +10 je EV,
-- Farbe +10 Punkte je +10 Tiefen, höchstens 50)
local bd = R.parse([[
Nikon Z6_3 | Luminanz | 1600-64000 | 0-50 | +10 | +0  | 50 | nein
Nikon Z6_3 | Farbe    | 1600-64000 | 0-50 | +10 | +10 | 50 | nein
]]).rules
for _, m in ipairs({
	{ iso = 2500, lum = 6, color = 6 }, { iso = 2800, lum = 8, color = 8 },
	{ iso = 3200, lum = 9, color = 9 }, { iso = 4500, lum = 14, color = 14 },
	{ iso = 1800, exposure = 0.3, shadows = 14, lum = 5, color = 19 },
}) do
	local what = 'Messwert ISO ' .. m.iso
	eq(R.value(bd[1], m.iso, m.exposure, m.shadows), m.lum, what .. ' Luminanz')
	eq(R.value(bd[2], m.iso, m.exposure, m.shadows), m.color, what .. ' Farbe')
end

-- Sammlungen: angepasst und übersprungen (ohne ISO / ohne Regel, nicht "kein Raw")
eq(R.COLLECTIONS.changed, 'WNE · Rauschreduzierung angepasst', 'Name Sammlung angepasst')
eq(R.COLLECTIONS.skipped, 'WNE · Rauschreduzierung übersprungen', 'Name Sammlung übersprungen')
local entries = {}
for i, photo in ipairs({
	{ fileFormat = 'RAW', path = '/1.CR2', make = 'Canon', model = 'EOS', iso = 16000, lum = 0 },  -- ändern
	{ fileFormat = 'RAW', path = '/2.CR2', make = 'Canon', model = 'EOS', iso = 800, lum = 0 },    -- passt
	{ fileFormat = 'RAW', path = '/3.NEF' },                                                         -- keine ISO
	{ fileFormat = 'JPG', path = '/4.jpg', iso = 3200 },                                             -- kein Raw
	{ fileFormat = 'VIDEO', path = '/5.mov', iso = 3200 },                                           -- Video
	{ fileFormat = 'DNG', path = '/6-HDR.dng', iso = 3200 },                                         -- HDR
	{ fileFormat = 'DNG', path = '/7-Pano.dng', iso = 3200 },                                        -- Pano
	{ fileFormat = 'RAW', path = '/8.NEF', make = 'Nikon', model = 'NIKON Z6_3', iso = 3200, lum = 0, color = 25 }, -- ändern
}) do entries[i] = { id = i, plan = R.plan(cfg.rules, photo) } end
local function ids(t) local o = {} for i, e in ipairs(t) do o[i] = e.id end return table.concat(o, ',') end
local ch, sk = R.sortForCollections(entries)
eq(ids(ch), '1,8', 'angepasst: nur geänderte Fotos')
eq(ids(sk), '3', 'übersprungen: ohne ISO, ohne JPEG, Video, HDR, Pano')
local noRule = { { id = 1, plan = R.plan(sony.rules, { fileFormat = 'RAW', path = '/a.ARW', make = 'SONY', model = 'X', iso = 100 }) } }
eq(ids(select(2, R.sortForCollections(noRule))), '1', 'übersprungen: ohne passende Regel')
ch, sk = R.sortForCollections({})
eq(#ch + #sk, 0, 'leerer Lauf: beide Sammlungen leer')
ch, sk = R.sortForCollections({ entries[2] })
eq(#ch + #sk, 0, 'nur passende Fotos: nichts in den Sammlungen')

print('OK, ' .. n .. ' Tests')
