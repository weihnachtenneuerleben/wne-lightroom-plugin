--[[----------------------------------------------------------------------------
PresetLogic.lua
Reine Hilfsfunktionen ohne Lightroom-Abhängigkeit (testbar mit lua):
Kennung eines Presets lesen, Zielordner beschreiben, Aktion entscheiden.
------------------------------------------------------------------------------]]

local PresetLogic = {}

-- Ordner relativ zu ~/Library/Application Support (Mac) bzw. %APPDATA% (Windows)
PresetLogic.TARGET = {
	develop = { 'Adobe', 'CameraRaw', 'Settings', 'WNE' },
	export = { 'Adobe', 'Lightroom', 'Export Presets', 'WNE' },
	filter = { 'Adobe', 'Lightroom', 'Filter Presets', 'WNE' },
}

-- wo Lightroom Presets dieser Art sonst noch ablegt (Suche nach Doppelten)
PresetLogic.SCAN = {
	develop = { { 'Adobe', 'CameraRaw', 'Settings' }, { 'Adobe', 'CameraRaw', 'ImportedSettings' } },
	export = { { 'Adobe', 'Lightroom', 'Export Presets' } },
	filter = { { 'Adobe', 'Lightroom', 'Filter Presets' } },
}

PresetLogic.EXTENSION = { develop = 'xmp', export = 'lrtemplate', filter = 'lrtemplate' }

PresetLogic.BACKUP = { 'Adobe', 'Lightroom', 'WNE Lightroom Plugin', 'Backup' }
PresetLogic.CACHE = { 'Adobe', 'Lightroom', 'WNE Lightroom Plugin', 'Paket' }

--- eindeutige Kennung eines Presets aus dem Dateiinhalt
--- .xmp: crs:UUID="..."; .lrtemplate: id = "..." (oberste Ebene)
function PresetLogic.presetId(kind, content)
	if type(content) ~= 'string' then return nil end
	if kind == 'develop' then
		return content:match('crs:UUID="([%w%-]+)"')
	end
	return content:match('%sid%s*=%s*"([^"]+)"')
end

--- Was mit einem Preset passiert.
--- existing: Inhalt der Datei am Zielort oder nil
--- elsewhere: Liste der Pfade von Presets mit gleicher Kennung an anderem Ort
--- (z. B. vom Vorjahr in "User Presets"). Sie werden gesichert und entfernt,
--- damit das Preset danach genau einmal im Ordner WNE liegt.
function PresetLogic.decide(content, existing, elsewhere)
	if elsewhere and #elsewhere > 0 then return 'move' end
	if existing then
		if existing == content then return 'current' end
		return 'update'
	end
	return 'install'
end

--- Zustände, bei denen "Installieren" etwas zu tun hat
PresetLogic.PENDING = { install = true, update = true, move = true }

local function norm(path)
	return (path or ''):gsub('\\', '/'):gsub('/+$', '')
end

--- gleiche Datei? Trenner egal, Groß/klein egal (Mac und Windows)
function PresetLogic.samePath(a, b)
	return norm(a):lower() == norm(b):lower()
end

--- Ordnerteile eines Pfads relativ zu base, für den Ort im Backup:
--- base/Adobe/CameraRaw/Settings/x.xmp -> { 'Adobe', 'CameraRaw', 'Settings', 'x.xmp' }
--- Liegt der Pfad nicht unter base, nur der Dateiname.
function PresetLogic.backupParts(base, path)
	local b, p = norm(base), norm(path)
	local rel
	if #p > #b and p:sub(1, #b):lower() == b:lower() and p:sub(#b + 1, #b + 1) == '/' then
		rel = p:sub(#b + 2)
	else
		rel = p:match('([^/]+)$') or p
	end
	local parts = {}
	for part in rel:gmatch('[^/]+') do
		if part ~= '..' and part ~= '.' then parts[#parts + 1] = part end
	end
	return parts
end

--- Name im Dateinamen: "Erika", "Mustermann" -> "ErikaMustermann"
--- Umlaute werden umschrieben, Leer- und Sonderzeichen entfernt
local UMLAUT = { ['ä'] = 'ae', ['ö'] = 'oe', ['ü'] = 'ue', ['Ä'] = 'Ae', ['Ö'] = 'Oe', ['Ü'] = 'Ue', ['ß'] = 'ss' }
function PresetLogic.fileName(first, last)
	local s = (first or '') .. (last or '')
	for k, v in pairs(UMLAUT) do s = s:gsub(k, v) end
	return (s:gsub('[^%w%-]', ''))
end

--- Vor- und Nachname müssen beide etwas Verwertbares enthalten
function PresetLogic.nameComplete(first, last)
	return PresetLogic.fileName(first, '') ~= '' and PresetLogic.fileName(last, '') ~= ''
end

--- Name aus einem Export-Preset lesen (tokenCustomString)
function PresetLogic.nameFromPreset(content)
	if type(content) ~= 'string' then return nil end
	local n = content:match('tokenCustomString%s*=%s*"([^"]*)"')
	if n and n ~= '' then return n end
	return nil
end

--- Namen in ein Export-Preset einsetzen
function PresetLogic.personalize(content, name)
	if type(content) ~= 'string' or not name or name == '' then return content end
	local out = content:gsub('(tokenCustomString%s*=%s*)"[^"]*"', '%1"' .. name .. '"', 1)
	return out
end

-- Wert einer .lrtemplate ab Stelle i lesen: Tabelle, Text, Zahl, true/false.
-- Eigener Leser statt loadstring, damit nie Code aus einer Datei läuft.
local ESCAPE = { n = '\n', r = '\r', t = '\t' }
local function readValue(s, i)
	i = s:find('%S', i)
	local c = i and s:sub(i, i)
	if c == '"' then
		local out = {}
		i = i + 1
		while true do
			local a = s:find('["\\]', i)
			if not a then error('Text ohne Ende', 0) end
			out[#out + 1] = s:sub(i, a - 1)
			if s:sub(a, a) == '"' then return table.concat(out), a + 1 end
			local digits = s:match('^%d%d?%d?', a + 1)
			local e = s:sub(a + 1, a + 1)
			out[#out + 1] = digits and string.char(tonumber(digits)) or ESCAPE[e] or e
			i = a + 1 + (digits and #digits or 1)
		end
	elseif c == '{' then
		local t, n = {}, 0
		i = i + 1
		while true do
			i = s:find('[^%s,;]', i)
			if not i then error('Tabelle ohne Ende', 0) end
			if s:sub(i, i) == '}' then return t, i + 1 end
			local key, after = s:match('^([%a_][%w_]*)%s*=()', i)
			if not key then key, after = s:match('^%["([^"\\]*)"%]%s*=()', i) end
			if key then
				t[key], i = readValue(s, after)
			else
				n = n + 1
				t[n], i = readValue(s, i)
			end
		end
	end
	local word, after = s:match('^([%w%.%-+]+)()', i or #s + 1)
	if word == 'true' then return true, after end
	if word == 'false' then return false, after end
	if tonumber(word or '') then return tonumber(word), after end
	error('unlesbarer Wert', 0)
end

--- Export-Preset als Einstellungen für einen Export ohne Dialog:
--- { values, date = mit Datumsstichwort, reveal = Ordner danach zeigen },
--- oder nil und Grund ('name': Platzhalter statt eigenem Namen).
--- own: kein WNE-Preset, der Name im Dateinamen ist dann keine Pflicht
function PresetLogic.exportSettings(text, own)
	local start = type(text) == 'string' and text:match('^%s*s%s*=%s*(){')
	local ok, preset = pcall(readValue, text, start or nil)
	if not start or not ok or type(preset.value) ~= 'table' then return nil, 'Das Export-Preset ist unlesbar' end
	local v = preset.value
	local name = v.tokenCustomString or ''
	if name == 'VornameNachname' or name == '' and not own then return nil, 'name' end
	-- nur, was ohne Dialog vollständig geht: Dateien auf die Festplatte, fester
	-- Ordner, keine Aktionen anderer Zusatzmodule
	if v.exportServiceProvider and v.exportServiceProvider ~= 'com.adobe.ag.export.file' or v.export_destinationType == 'chooseLater' then
		return nil, 'Das Export-Preset braucht den Export-Dialog'
	end
	local out = { values = {}, date = false, reveal = v.export_postProcessing == 'revealInFinder' }
	for _, f in ipairs(v.exportFilters or {}) do
		if not tostring(f.id):match('%.datumsstichwort$') then return nil, 'Das Export-Preset braucht den Export-Dialog' end
		out.date = true
	end
	-- im SDK heißen die Einstellungen von Lightroom wie im Preset, mit LR_ davor
	for k, x in pairs(v) do out.values['LR_' .. k] = x end
	out.values.LR_exportFilters = nil
	out.values.LR_export_postProcessing = 'doNothing'
	return out
end

-- Versionsnummer als Text ("0.2.3") aus dem Inhalt von Info.lua
function PresetLogic.versionOfInfo(text)
	if type(text) ~= 'string' then return nil end
	local major = text:match('major%s*=%s*(%d+)')
	local minor = text:match('minor%s*=%s*(%d+)')
	local revision = text:match('revision%s*=%s*(%d+)')
	if not (major and minor and revision) then return nil end
	return major .. '.' .. minor .. '.' .. revision
end

--------------------------------------------------------------------------------
-- Paket von GitHub

local function trim(v) return (v:gsub('^%s+', ''):gsub('%s+$', '')) end

--- manifest.txt lesen: eine Zeile je Preset "Art | Datei | Anzeigename",
--- Kommentare mit #. Gibt die Liste zurück oder nil und eine Fehlermeldung.
--- Dateipfade müssen im Ordner der Art liegen (kein "..", kein Unterordner),
--- damit ein Paket nichts außerhalb seines Ordners schreiben kann.
function PresetLogic.parseManifest(text)
	if type(text) ~= 'string' then return nil, 'manifest.txt fehlt' end
	local items, n = {}, 0
	for line in (text .. '\n'):gmatch('([^\r\n]*)\r?\n') do
		n = n + 1
		local l = trim(line)
		if l ~= '' and l:sub(1, 1) ~= '#' then
			local kind, file, name = l:match('^([^|]+)|([^|]+)|([^|]+)$')
			if not kind then return nil, 'manifest.txt Zeile ' .. n .. ' unlesbar' end
			kind, file, name = trim(kind), trim(file), trim(name)
			local ext = PresetLogic.EXTENSION[kind]
			if not ext then return nil, 'manifest.txt Zeile ' .. n .. ': unbekannte Art ' .. kind end
			local folder, leaf = file:match('^([%w]+)/([^/\\]+)$')
			if folder ~= kind or leaf:find('..', 1, true) or leaf:sub(-#ext - 1):lower() ~= '.' .. ext then
				return nil, 'manifest.txt Zeile ' .. n .. ': ungültiger Pfad ' .. file
			end
			items[#items + 1] = { kind = kind, file = file, name = name }
		end
	end
	if #items == 0 then return nil, 'manifest.txt ist leer' end
	return items
end

--- Tag des neuesten Releases aus der Antwort der GitHub-API.
--- Lightroom hat keinen JSON-Parser; das Feld ist ein einfacher Text.
function PresetLogic.releaseTag(json)
	if type(json) ~= 'string' then return nil end
	local tag = json:match('"tag_name"%s*:%s*"([^"]+)"')
	if tag and tag:match('^[%w%._%-]+$') then return tag end
	return nil
end

--- Versionsnummern vergleichen: "v0.5.0" < "0.10.0". Gibt -1, 0, 1 zurück,
--- nil wenn eine der beiden keine Versionsnummer ist. Fehlende Stellen zählen als 0.
local function versionParts(v)
	if type(v) ~= 'string' then return nil end
	local core = v:match('^%s*[vV]?(%d+[%.%d]*)%s*$')
	if not core or core:find('%.%.') or core:sub(-1) == '.' then return nil end
	local parts = {}
	for d in core:gmatch('%d+') do parts[#parts + 1] = tonumber(d) end
	return parts
end

function PresetLogic.compareVersions(a, b)
	local x, y = versionParts(a), versionParts(b)
	if not x or not y then return nil end
	for i = 1, math.max(#x, #y) do
		local p, q = x[i] or 0, y[i] or 0
		if p ~= q then return p < q and -1 or 1 end
	end
	return 0
end

--- Neuere Plugin-Version aus dem Release-Tag ("v0.6.0" -> "0.6.0") oder nil
function PresetLogic.newerPlugin(installed, tag)
	if PresetLogic.compareVersions(installed, tag) ~= -1 then return nil end
	return (tag:gsub('^%s*[vV]', ''):gsub('%s+$', ''))
end

--- Ist Paket a neuer als Paket b? Ohne lesbare Nummern: nein
function PresetLogic.newerPackage(a, b)
	return PresetLogic.compareVersions(a, b) == 1
end

--- Hinweis beim Start von Lightroom, nil wenn nichts zu tun ist oder dieser
--- Stand schon gemeldet wurde.
--- s: { nameMissing, name, pending, package, newer, seen }
--- Gibt { key, title, text, verb, action = 'install'|'window' } zurück.
function PresetLogic.startNotice(s)
	local presets = not s.nameMissing and (s.pending or 0) > 0
	if not (s.nameMissing or presets or s.newer) then return nil end
	local key = (s.nameMissing and 'name' or presets and (tostring(s.package) .. '/' .. tostring(s.name)) or '-')
		.. '|' .. (s.newer or '-')
	if key == s.seen then return nil end
	if s.nameMissing then
		return { key = key, action = 'window', verb = 'Einrichten', title = 'WNE Lightroom Plugin einrichten',
			text = 'Trag einmal deinen Namen ein und installiere die Presets.' }
	end
	local n = presets and (s.pending == 1 and '1 Preset fehlt oder ist veraltet' or s.pending .. ' Presets fehlen oder sind veraltet')
	if s.newer then
		return { key = key, action = 'window', verb = 'Fenster öffnen', title = 'Neue Version des WNE Lightroom Plugins',
			text = 'Version ' .. s.newer .. ' ist verfügbar.' .. (n and (' Außerdem: ' .. n .. '.') or '') }
	end
	return { key = key, action = 'install', verb = 'Jetzt aktualisieren', title = n,
		text = 'Das Paket ' .. tostring(s.package) .. ' wird in die Unterordner „WNE“ gelegt. Vorhandene WNE-Presets werden vorher gesichert, eigene Presets bleiben unberührt.' }
end

--- Download-Adresse der Plugin-Zip zu einem Release-Tag ("v0.7.0"), nach dem
--- Namensmuster von tools/zip-plugin.sh. Nur für saubere Versionsnummern,
--- damit nichts Fremdes in die Adresse oder die Shell gelangt.
PresetLogic.PLUGIN_REPO = 'weihnachtenneuerleben/wne-lightroom-plugin'
function PresetLogic.pluginZipUrl(tag)
	if type(tag) ~= 'string' then return nil end
	local v = tag:match('^[vV]?(%d+%.%d+%.%d+)$')
	if not v then return nil end
	return 'https://github.com/' .. PresetLogic.PLUGIN_REPO .. '/releases/download/' .. tag
		.. '/WNELightroomPlugin-' .. v .. '.zip'
end

--- Datumsstichwort: Aufnahmedatum als JJJJMMTT
--- year, month, day als Zahlen; nil wenn unvollständig oder unplausibel
function PresetLogic.dateKeyword(year, month, day)
	year, month, day = tonumber(year), tonumber(month), tonumber(day)
	if not (year and month and day) then return nil end
	if year < 1900 or year > 2999 or month < 1 or month > 12 or day < 1 or day > 31 then return nil end
	return string.format('%04d%02d%02d', year, month, day)
end

--- Zeilen einer ExifTool-Argumentdatei: Stichwort ergänzen, ohne es doppelt
--- einzutragen (erst entfernen, dann hinzufügen), in XMP und IPTC.
--- Nur Stichwörter aus Ziffern; der Pfad steht allein auf der letzten Zeile.
function PresetLogic.keywordArgs(keyword, path)
	if type(keyword) ~= 'string' or not keyword:match('^%d+$') then return nil end
	if type(path) ~= 'string' or path == '' or path:find('[\r\n]') then return nil end
	return {
		'-overwrite_original',
		'-P',
		'-m',
		-- Windows: Umlaute im Dateinamen
		'-charset',
		'filename=UTF8',
		'-XMP-dc:Subject-=' .. keyword,
		'-XMP-dc:Subject+=' .. keyword,
		'-IPTC:Keywords-=' .. keyword,
		'-IPTC:Keywords+=' .. keyword,
		path,
	}
end

--- Pfad für eine URL kodieren: "develop/WNE b&w.xmp" -> "develop/WNE%20b%26w.xmp"
function PresetLogic.urlPath(path)
	return (path:gsub('[^%w%-%._~/]', function(c) return string.format('%%%02X', c:byte()) end))
end

--- Paketordner und Anzeigenamen gleich? (Fenster zeigt feste Zeilen)
function PresetLogic.sameItems(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do
		if a[i].kind ~= b[i].kind or a[i].name ~= b[i].name then return false end
	end
	return true
end

return PresetLogic
