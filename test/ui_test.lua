-- Läuft die Fenster und die Prüfung beim Start gegen ein nachgebautes Lightroom:
-- lua test/ui_test.lua [windows] (aus dem Repo-Ordner). Ersetzt keinen Test in Lightroom.
local PLUGIN = 'WNELightroomPlugin.lrplugin'
package.path = PLUGIN .. '/?.lua;' .. package.path
local n = 0
local function eq(a, b, what)
	n = n + 1
	if a ~= b then error(what .. ': erwartet ' .. tostring(b) .. ', bekommen ' .. tostring(a), 2) end
end
local function q(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local function sh(cmd)
	local p = io.popen(cmd)
	local s = p:read('*a')
	p:close()
	return s
end
local function read(p) local f = io.open(p, 'rb') if not f then return nil end local s = f:read('*a') f:close() return s end
local HOME = sh('mktemp -d'):gsub('%s+$', '')

-- Zustand des nachgebauten Lightroom
local now, online, requests, prefs = 1000000, true, 0, {}
local dialogs, answer, window, onWindow = {}, 'ok', nil, nil
local onSleep, opened, launch = nil, 0, 0
local PKG, PLUGIN_TAG = '2030.1.1', 'v0.0.1'
local target, targets, applied = nil, {}, 0
local browsed
local exported, revealed, failing, midExport = nil, 0, nil, nil

local WIN = arg[1] == 'windows'
if WIN then WIN_ENV = true else MAC_ENV = true end
-- Ordner von Adobe: Application Support bzw. %APPDATA%
local ADOBE = HOME .. (WIN and '/AppData/Roaming/Adobe' or '/Library/Application Support/Adobe')
local getenv = os.getenv
os.getenv = function(k) if k == 'APPDATA' then return WIN and HOME .. '/AppData/Roaming' or nil end return getenv(k) end
_PLUGIN = { path = PLUGIN, resourceId = function(_, x) return x end }

local function props()
	local data = {}
	return setmetatable({}, {
		__index = function(_, k) if k == 'addObserver' then return function() end end return data[k] end,
		__newindex = function(_, k, v) data[k] = v end,
	})
end
local factory = setmetatable({}, { __index = function(_, kind)
	if kind:match('_spacing$') then return function() return 4 end end
	return function(_, t) t.kind = kind return t end
end })
local mods = {
	LrColor = function() return {} end,
	LrBinding = { makePropertyTable = props },
	LrDate = { currentTime = function() return now end, timeToUserFormat = function() return '20300101-120000' end },
	LrPrefs = { prefsForPlugin = function() return prefs end },
	LrTasks = {
		startAsyncTask = function(fn) fn() end, sleep = function() if onSleep then onSleep() end end, pcall = pcall, yield = function() end,
		execute = function(c)
			if c:find('^/usr/bin/open ') then opened = opened + 1 return launch end
			local r = os.execute(c) return (r == true or r == 0) and 0 or 1
		end,
	},
	LrFunctionContext = { postAsyncTaskWithContext = function(_, fn)
		local done = {}
		fn({ addCleanupHandler = function(_, h) table.insert(done, 1, h) end })
		for _, h in ipairs(done) do h(true) end
	end },
	LrPathUtils = {
		child = function(a, b) return a .. '/' .. b end,
		parent = function(p) return p:match('^(.*)/[^/]+$') or '.' end,
		leafName = function(p) return p:match('([^/]+)$') end,
		extension = function(p) return p:match('%.([^./]+)$') or '' end,
		getStandardFilePath = function() return HOME end,
	},
	LrFileUtils = {
		exists = function(p)
			local s = sh('if [ -d ' .. q(p) .. ' ]; then echo d; elif [ -e ' .. q(p) .. ' ]; then echo f; fi')
			return s:match('d') and 'directory' or s:match('f') and 'file' or false
		end,
		readFile = read,
		createAllDirectories = function(p) os.execute('mkdir -p ' .. q(p)) end,
		move = function(a, b) os.rename(a, b) end,
		delete = function(p) os.execute('rm -rf ' .. q(p)) end,
		recursiveFiles = function(p) return sh('find ' .. q(p) .. ' -type f'):gmatch('[^\n]+') end,
	},
	LrShell = { revealInShell = function() revealed = revealed + 1 end },
	LrProgressScope = function() return { isCanceled = function() return false end, done = function() end } end,
	LrExportSession = function(a)
		exported = a
		return {
			countRenditions = function() return #a.photosToExport end,
			renditions = function()
				local i = 0
				return function()
					i = i + 1
					local p = a.photosToExport[i]
					if not p then return nil end
					if midExport then midExport(i) end
					return i, { photo = p, waitForRender = function()
						if failing == i then return false, 'Datei fehlt' end
						return true, '/x/' .. i .. '.jpg'
					end }
				end
			end,
		}
	end,
	LrHttp = {
		openUrlInBrowser = function(u) browsed = u end,
		get = function(url)
			requests = requests + 1
			if not online then return nil end
			if url:find('api.github.com', 1, true) then
				local tag = url:find('lightroom-plugin', 1, true) and PLUGIN_TAG or PKG
				return '{"tag_name":"' .. tag .. '"}', { status = 200 }
			end
			local file = url:match('/' .. PKG:gsub('%.', '%%.') .. '/(.*)$'):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)
			local body = read(PLUGIN .. '/presets/' .. file)
			return body or '', { status = body and 200 or 404 }
		end,
	},
	LrView = { osFactory = function() return factory end, share = function(s) return s end,
		bind = function(b) return { bound = b } end },
	LrDialogs = {
		attachErrorDialogToFunctionContext = function() end,
		showBezel = function(t) dialogs[#dialogs + 1] = t end,
		showModalProgressDialog = function() return { done = function() end, isCanceled = function() return false end,
			setCaption = function() end, setPortionComplete = function() end } end,
		message = function(t, s) dialogs[#dialogs + 1] = t .. ' ' .. tostring(s) end,
		confirm = function(t, s, ok) dialogs[#dialogs + 1] = t .. ' ' .. s .. ' [' .. ok .. ']' return answer end,
		presentModalDialog = function(t) window = t.contents if onWindow then onWindow(t.contents) end return 'ok' end,
	},
	LrApplication = { activeCatalog = function() return {
		getTargetPhoto = function() return target end,
		getTargetPhotos = function() return targets end,
		batchGetRawMetadata = function(_, list) local o = {} for _, p in ipairs(list) do o[p] = p.raw end return o end,
		batchGetFormattedMetadata = function(_, list) local o = {} for _, p in ipairs(list) do
			o[p] = { cameraMake = p.fmt.cameraMake, cameraModel = p.fmt.cameraModel, keywordTags = table.concat(p.words or {}, ', ') }
		end return o end,
		createKeyword = function(_, name) return { name = name, getName = function() return name end } end,
		withWriteAccessDo = function(_, _, fn) fn() end,
	} end },
}
function import(name) return assert(mods[name], 'nicht nachgebaut: ' .. name) end

-- alle Texte eines Fensters
local function texts(v, out)
	out = out or {}
	if type(v) == 'table' then
		if type(v.title) == 'string' then out[#out + 1] = v.title end
		for _, c in ipairs(v) do texts(c, out) end
	end
	return out
end
local function has(view, part) return table.concat(texts(view), '\n'):find(part, 1, true) ~= nil end
local function said(part) return table.concat(dialogs, '\n'):find(part, 1, true) ~= nil end
local function start() dialogs, window = {}, nil dofile(PLUGIN .. '/Init.lua') end
local function open() dialogs, window = {}, nil dofile(PLUGIN .. '/MainDialog.lua') end
local WNE = ADOBE .. '/CameraRaw/Settings/WNE/WNE farbe.xmp'
local SOCIAL = ADOBE .. '/Lightroom/Export Presets/WNE/WNE Social Media.lrtemplate'

local ok, err = pcall(function()
	-- Umbenennung: vorhandenes Backup zieht einmal um
	os.execute('mkdir -p ' .. q(ADOBE .. '/Lightroom/WNE Preset Sync/Backup/alt'))
	-- Start ohne Internet: still, kein Rückfall auf ältere Pakete
	online = false
	start()
	eq(#dialogs, 0, 'offline still')
	eq(sh('ls ' .. q(ADOBE .. '/Lightroom')):find('Preset Sync', 1, true), nil, 'alter Ordner weg')
	eq(sh('ls ' .. q(ADOBE .. '/Lightroom/WNE Lightroom Plugin/Backup')):find('alt', 1, true) ~= nil, true, 'Backup übernommen')
	online = true

	-- erster Start: einrichten, Fenster mit Namensfeld
	start()
	eq(said('[Einrichten]'), true, 'erster Start')
	eq(has(window, 'Vorname*'), true, 'Namensfeld beim ersten Mal')
	eq(has(window, 'WNE Lightroom Plugin'), true, 'Kopf')
	eq(read(WNE), nil, 'noch nichts installiert')
	start()
	eq(#dialogs, 0, 'derselbe Hinweis nur einmal')

	-- Name im Fenster eingetragen: wird auch ohne Installieren gemerkt
	onWindow = function(c) c.bind_to_object.firstName, c.bind_to_object.lastName = 'Erika', 'Mustermann' end
	open()
	onWindow = nil
	eq(prefs.lastName, 'Mustermann', 'Name gemerkt')

	-- Später: nichts passiert; der Hinweis kommt nicht wieder
	answer = 'cancel'
	start()
	eq(said('[Jetzt aktualisieren]'), true, 'Presets fehlen')
	eq(read(WNE), nil, 'Später installiert nichts')
	start()
	eq(#dialogs, 0, 'nach Später still')

	-- Jetzt aktualisieren installiert direkt, mit Namen im Export-Preset
	answer, prefs.startNotice = 'ok', nil
	start()
	eq(said('Fertig installiert'), true, 'installiert')
	eq(read(WNE) ~= nil, true, 'Entwicklungs-Preset da')
	eq(read(SOCIAL):find('"ErikaMustermann"', 1, true) ~= nil, true, 'Name eingesetzt')
	start()
	eq(#dialogs, 0, 'alles aktuell: still')

	-- Fenster: alles aktuell, also ohne Presetliste und Namensfeld
	open()
	eq(has(window, 'Vorname*'), false, 'kein Namensfeld mehr')
	eq(has(window, 'ErikaMustermann'), true, 'Name als Zeile')
	eq(has(window, 'Entwicklungs-Presets'), false, 'keine Presetliste')
	eq(has(window, '(folgt)'), false, 'keine Platzhalter')

	-- veraltet: Liste wieder da, alte Datei wird gesichert
	local f = io.open(WNE, 'ab') f:write('<!-- alt -->') f:close()
	open()
	eq(has(window, 'Entwicklungs-Presets'), true, 'Presetliste bei Bedarf')
	prefs.startNotice = nil
	start()
	eq(read(WNE):find('alt -->', 1, true), nil, 'aktualisiert')
	eq(sh('grep -rl "alt -->" ' .. q(ADOBE .. '/Lightroom/WNE Lightroom Plugin/Backup')) ~= '', true, 'Backup')

	-- abgeschaltet
	prefs.startCheck, prefs.startNotice = false, nil
	os.remove(WNE)
	start()
	eq(#dialogs, 0, 'abgeschaltet')
	prefs.startCheck = nil

	-- neue Plugin-Version
	now, PLUGIN_TAG = now + 7 * 3600, 'v99.0.0'
	start()
	eq(said('Version 99.0.0'), true, 'Plugin-Version gemeldet')
	eq(has(window, 'Herunterladen'), true, 'Update im Fenster (git-Checkout: von Hand)')

	-- Source: gemerkt ohne Abfrage; offline gewinnt das neuere Paket
	local Source = require 'Source'
	requests = 0
	eq(Source.recent().version, PKG, 'gemerktes Paket')
	eq(requests, 0, 'keine Abfrage innerhalb von 6 Stunden')
	online = false
	eq(Source.load().version, PKG, 'offline: Zwischenspeicher neuer')
	local root = ADOBE .. '/Lightroom/WNE Lightroom Plugin/Paket/'
	os.rename(root .. PKG, root .. '2020.1.1')
	f = io.open(root .. 'aktuell.txt', 'wb') f:write('2020.1.1') f:close()
	eq(Source.load().source, 'bundled', 'offline: mitgeliefertes Paket neuer')
	online = true

	-- Zusatzmodul-Manager: Name und Prüfung beim Start
	local info = dofile(PLUGIN .. '/PluginInfo.lua')
	local p = props()
	info.endDialog(p)
	eq(prefs.lastName, 'Mustermann', 'ohne Aufbau nichts gespeichert')
	eq(#info.sectionsForTopOfDialog(factory, p), 3, 'drei Bereiche')
	p.WNE_lastName, p.WNE_startCheck = '', false
	info.endDialog(p)
	eq(prefs.lastName, 'Mustermann', 'halber Name wird nicht übernommen')
	eq(prefs.startCheck, false, 'Prüfung abgeschaltet')
	p.WNE_lastName = 'Beispiel'
	info.endDialog(p)
	eq(prefs.lastName, 'Beispiel', 'neuer Name')
	-- ohne Leiste: Einstellungen als Fenster
	local Panel = require 'Panel'
	local app = Panel.APP
	Panel.APP, window = HOME .. '/fehlt.app', nil
	onWindow = function(c) c.bind_to_object.WNE_lastName = 'Fenster' end
	dofile(PLUGIN .. '/SettingsMenu.lua')
	onWindow = nil
	eq(has(window, 'Leiste beim Start'), false, 'Einstellungen: ohne Leiste kein Schalter dafür')
	eq(prefs.lastName, 'Fenster', 'Einstellungen: im Fenster gesichert')
	prefs.lastName, Panel.APP = 'Beispiel', app

	-- Rauschreduzierung: Auswahl oder ganzer Filmstreifen
	local photo = { raw = { isoSpeedRating = 6400, fileFormat = 'RAW', path = '/a/b.CR2' }, fmt = { cameraMake = 'Canon', cameraModel = 'Canon X' } }
	function photo:getDevelopSettings() return { LuminanceSmoothing = 0 } end
	function photo:getRawMetadata() return false end
	function photo:applyDevelopSettings(s) applied = s.LuminanceSmoothing end
	function photo:addKeyword() end
	targets = { photo }
	dialogs = {}
	dofile(PLUGIN .. '/IsoDialog.lua')
	eq(has(window, 'nichts ausgewählt'), true, 'Filmstreifen benannt')
	eq(applied, 18, 'Wert gesetzt')
	target = photo
	dofile(PLUGIN .. '/IsoDialog.lua')
	eq(has(window, '1 Foto ausgewählt'), true, 'Auswahl benannt')

	-- Datumsstichwort: auf beiden Systemen verfügbar
	eq(require('ExifTool').available(), true, 'ExifTool da')

	if WIN then
		-- Mac-Teile melden sich ab, statt etwas zu starten
		dialogs = {}
		dofile(PLUGIN .. '/PanelMenu.lua')
		eq(said('nur auf dem Mac'), true, 'Leiste: Hinweis unter Windows')
		eq(opened, 0, 'Leiste: nichts gestartet')
		local Update = require 'Update'
		Update.isGitCheckout = function() return false end
		eq(not Update.canInstallHere(), true, 'Update von Hand')
		return
	end

	-- Leiste: hier spielt der Test das Mac-Programm und klickt über befehl.txt
	local lum, broken = 0, false
	photo.localIdentifier = 1
	function photo:getDevelopSettings() return { LuminanceSmoothing = lum } end
	function photo:applyDevelopSettings(s)
		if broken then error('kaputt') end
		lum = s.LuminanceSmoothing
	end
	local Panel = require 'Panel'
	local folder = Panel.folder()
	local function write(name, text) local h = io.open(folder .. '/' .. name, 'wb') h:write(text) h:close() end
	local clicks = 0
	local function click(name) clicks = clicks + 1 write('befehl.txt', 'ID-' .. clicks .. '\n' .. name .. '\nEND\n') end
	local function shown() return read(folder .. '/stand.txt') end
	local function shows(part) return shown():find(part, 1, true) ~= nil end
	-- Schritte nacheinander, dazwischen je drei Runden der Schleife
	local function play(steps, file)
		local rounds, beat = 0, 0
		onSleep = function()
			beat, rounds = beat + 1, rounds + 1
			write('leiste.txt', tostring(beat))
			if rounds % 3 == 0 then
				local step = table.remove(steps, 1)
				if step then step() else click('close') end
			end
		end
		dofile(PLUGIN .. '/' .. (file or 'PanelMenu.lua'))
		onSleep = nil
	end

	dialogs = {}
	Panel.APP = HOME .. '/fehlt.app'
	dofile(PLUGIN .. '/PanelMenu.lua')
	eq(said('nicht enthalten'), true, 'ohne Programm: Hinweis')
	Panel.APP = HOME
	sh('mkdir -p ' .. q(folder))
	click('apply') -- Rest vom letzten Mal
	local before
	play {
		function()
			eq(lum, 0, 'alter Klick löst nichts aus')
			eq(shows('head=1 Foto braucht Rauschreduzierung\n'), true, 'Leiste: Auswahl beim Öffnen')
			eq(shows('change=1\n'), true, 'Leiste: Anzahl')
			eq(shown():match('END\n$') ~= nil, true, 'Leiste: Ende markiert')
			eq(shows('presetText=Preset') or shown():find('presetText=%d Preset') ~= nil, true, 'Leiste: Presets')
			before = opened
			dofile(PLUGIN .. '/PanelMenu.lua')
			eq(opened, before + 1, 'zweiter Aufruf holt die Leiste zurück')
			target = nil
		end,
		function()
			eq(shows('head=Nichts ausgewählt\n'), true, 'Leiste: Auswahl aufgehoben')
			eq(shows('change=0\n'), true, 'Leiste: Knopf aus')
			click('apply')
		end,
		function()
			eq(lum, 0, 'ohne Auswahl nichts angepasst')
			window = nil
			click('preview')
		end,
		function()
			eq(window, nil, 'ohne Auswahl keine Vorschau')
			target = photo
		end,
		function() write('befehl.txt', 'ID-x\napp') end,
		function()
			eq(lum, 0, 'halb geschriebener Befehl')
			click('apply')
		end,
		function()
			eq(lum, 18, 'Leiste passt an')
			eq(shows('head=Rauschreduzierung passt\n'), true, 'Leiste danach aktuell')
			eq(shows('busy=\n'), true, 'Leiste wieder frei')
			lum = 0 -- in Lightroom geändert, ohne die Auswahl zu wechseln
		end,
		function() end, function() end, function() end, function() end,
		function()
			eq(shows('change=1\n'), true, 'Leiste merkt Änderungen am selben Foto')
			onWindow = function() eq(shows('hidden=1\n'), true, 'Leiste weicht dem Fenster') end
			click('preview')
		end,
		function()
			onWindow = nil
			eq(lum, 18, 'über die Vorschau angepasst')
			eq(shows('hidden=\n'), true, 'Leiste wieder da')
			eq(shows('change=0\n'), true, 'Leiste nach der Vorschau aktuell')
			lum, broken, dialogs = 0, true, {}
			click('apply')
		end,
		function()
			eq(said('kaputt'), true, 'Fehler wird gemeldet')
			eq(shows('busy=\n'), true, 'nach Fehler wieder frei')
			broken = false
		end,
	}
	-- viele Fotos: Rückgängig ohne neue Auswahl, dabei nie ständig alles prüfen
	local many, reads = {}, 0
	for i = 1, 257 do
		local p = { raw = photo.raw, fmt = photo.fmt, localIdentifier = 100 + i, lum = i <= 100 and 18 or 0 }
		function p:getDevelopSettings() reads = reads + 1 return { LuminanceSmoothing = self.lum } end
		function p:getRawMetadata() return false end
		function p:applyDevelopSettings(s) self.lum = s.LuminanceSmoothing end
		function p:addKeyword() end
		many[i] = p
	end
	local function set(from, to, value) for i = from, to do many[i].lum = value end end
	local function rest() end
	targets, target = many, many[1]
	play {
		rest,
		function()
			eq(shows('change=157\n'), true, 'viele Fotos: Anzahl')
			click('apply')
		end,
		rest,
		function()
			eq(shows('change=0\n'), true, 'viele Fotos: angepasst')
			set(101, 257, 0) -- Cmd+Z
			reads = 0
		end,
		rest, rest,
		function()
			eq(shows('change=157\n'), true, 'viele Fotos: Rückgängig bemerkt')
			set(101, 257, 18) -- Wiederholen
		end,
		rest, rest,
		function()
			eq(shows('change=0\n'), true, 'viele Fotos: Wiederholen bemerkt')
			many[1].lum = 0 -- aktives Foto von Hand
		end,
		rest,
		function()
			eq(shows('change=1\n'), true, 'viele Fotos: aktives Foto bemerkt')
			reads = 0
		end,
		rest, rest, rest, rest,
		function()
			eq(reads < 257, true, 'in Ruhe wird nicht alles neu gelesen: ' .. reads)
			set(10, 90, 0) -- anderes Werkzeug, nicht das aktive Foto
		end,
		rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest,
		rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest, rest,
		function() eq(shows('change=82\n'), true, 'viele Fotos: übrige Änderungen reihum bemerkt') end,
	}
	-- ein Klick für farbe und Rauschreduzierung: nur Unbearbeitete, dann Rückgängig
	local writes = 0
	for i, p in ipairs(many) do
		p.lum = 0
		p.dev = i <= 7 and { Exposure2012 = 1 } or {}
		function p:getDevelopSettings()
			local o = { LuminanceSmoothing = self.lum }
			for k, v in pairs(self.dev) do o[k] = v end
			return o
		end
		function p:applyDevelopSettings(s) writes = writes + 1 self.dev, self.lum = s, s.LuminanceSmoothing or self.lum end
	end
	play {
		rest,
		function()
			eq(shows('fresh=250\n'), true, 'farbe: unbearbeitete gezählt')
			click('look')
		end,
		rest,
		function()
			eq(writes, 250, 'farbe: ein Schreibvorgang je Foto')
			eq(many[1].dev.Exposure2012, 1, 'farbe: bearbeitetes Foto bleibt')
			eq(many[9].dev.Exposure2012, 0.84, 'farbe: Belichtung')
			eq(many[9].lum > 18, true, 'farbe: Rauschreduzierung mit Zuschlag')
			eq(shows('fresh=0\n'), true, 'farbe: danach nichts mehr offen')
			eq(shows('change=7\n'), true, 'farbe: Rauschreduzierung passt bei den neuen')
			for i = 8, 257 do many[i].dev, many[i].lum = {}, 0 end -- Cmd+Z
		end,
		rest, rest,
		function() eq(shows('fresh=250\n'), true, 'farbe: Rückgängig bemerkt') end,
	}
	-- Stories: zuweisen, mehrere je Foto, entfernen, Rückgängig
	local wrote = 0
	for _, p in ipairs(many) do
		p.words = { 'Privat' }
		function p:addKeyword(k) wrote = wrote + 1 self.words[#self.words + 1] = k.name end
		function p:removeKeyword(k)
			for i, w in ipairs(self.words) do if w == k.name then table.remove(self.words, i) break end end
		end
		function p:getRawMetadata(key)
			if key ~= 'keywords' then return false end
			local o = {}
			for i, w in ipairs(self.words) do o[i] = { name = w, getName = function() return w end } end
			return o
		end
	end
	local function words(i) return table.concat(many[i].words, '+') end
	local function assign(name) clicks = clicks + 1 write('befehl.txt', 'ID-' .. clicks .. '\nstory\n' .. name .. '\nEND\n') end
	play {
		rest,
		function()
			eq(shows('story=0|Chorprobe\n'), true, 'Story: Liste angezeigt')
			eq(shows('noStory=257\n'), true, 'Story: ohne Story gezählt')
			eq(shows('group=Bühne\nstory=0|Chorprobe\n'), true, 'Story: Bereich davor')
			eq(shows('examples=1\n'), true, 'Story: mitgelieferte Liste als Beispiel gekennzeichnet')
			assign('Chorprobe')
		end,
		function()
			eq(words(257), 'Privat+B-01 Chorprobe+Bühne+Musik', 'Story: Stichwörter gesetzt')
			eq(shows('story=257|Chorprobe\n'), true, 'Story: alle zugewiesen')
			eq(shows('noStory=0\n'), true, 'Story: keine übrig')
			assign('Abschlusskonzert')
		end,
		function()
			eq(words(1), 'Privat+B-01 Chorprobe+Bühne+Musik+B-02 Abschlusskonzert', 'Story: zweite dazu, Musik nicht doppelt')
			assign('Chorprobe')
		end,
		function()
			eq(words(1), 'Privat+Bühne+Musik+B-02 Abschlusskonzert', 'Story: entfernt, was andere brauchen bleibt')
			eq(shows('story=0|Chorprobe\n'), true, 'Story: Anzeige danach')
			for _, p in ipairs(many) do p.words = { 'Privat' } end -- Cmd+Z
		end,
		rest, rest,
		function()
			eq(shows('noStory=257\n'), true, 'Story: Rückgängig bemerkt')
			wrote = 0
			-- eigene Liste geht vor und wirkt ohne Neustart
			write('../stories.txt', 'Eigene | Eigene Story\n')
			assign('Gibt es nicht')
		end,
		function()
			eq(wrote, 0, 'Story: unbekannter Name ändert nichts')
			target = nil
		end,
		rest, rest, rest, rest,
		function()
			eq(shows('story=0|Eigene\n') and not shows('Chorprobe'), true, 'Story: eigene Liste')
			eq(shows('examples=\n'), true, 'Story: eigene Liste ist kein Beispiel')
			eq(shows('total=0\n'), true, 'Story: ohne Auswahl gesperrt')
			assign('Eigene')
		end,
		function() eq(wrote, 0, 'Story: ohne Auswahl nichts geändert') end,
	}
	-- Auswahl exportieren, wenn jedes Foto eine Story hat
	targets = {}
	for i = 1, 8 do targets[i] = many[i] many[i].words = { 'Eigene Story' } many[i].getFormattedMetadata = function() return 'DSC' .. i end end
	target, many[8].words = many[1], { 'Privat' }
	local dated, during = 0, nil
	local ExifTool = require 'ExifTool'
	local addDate = ExifTool.addDate
	ExifTool.addDate = function() dated = dated + 1 return true end
	local function set(what) clicks = clicks + 1 write('befehl.txt', 'ID-' .. clicks .. '\nset\n' .. what .. '\nEND\n') end
	midExport = function(i) if i == 3 then during = i end end
	revealed, dialogs, failing, exported = 0, {}, nil, nil
	play {
		rest,
		function() click('export') end,
		function()
			eq(exported, nil, 'Export: ein Foto ohne Story, also keiner')
			eq(said('1 Foto ohne Story'), true, 'Export: Grund genannt')
			many[8].words = { 'Privat', 'Eigene Story' }
			click('export')
		end,
		function()
			eq(#exported.photosToExport, 8, 'Export: ganze Auswahl')
			eq(during, 3, 'Export: läuft durch')
			eq(words(8), 'Privat+Eigene Story', 'Export: Stichwörter bleiben')
			eq(exported.exportSettings.LR_tokenCustomString, 'ErikaMustermann', 'Export: Name aus dem Preset')
			eq(dated, 8, 'Export: Datumsstichwort je Datei')
			eq(revealed, 1, 'Export: Ordner einmal gezeigt')
			eq(said('8 Fotos exportiert'), true, 'Export: gemeldet')
			eq(shows('export=\n'), true, 'Export: danach wieder frei')
			exported, failing = nil, 2
			click('export')
		end,
		function()
			eq(#exported.photosToExport, 8, 'Export: noch einmal')
			eq(said('DSC2: Datei fehlt') and said('7 Fotos exportiert, 1 Problem'), true, 'Export: Fehler genannt')
			exported, failing = nil, nil
			local text = read(SOCIAL)
			local h = io.open(SOCIAL, 'wb') h:write((text:gsub('ErikaMustermann', 'VornameNachname'))) h:close()
			click('export')
		end,
		function()
			eq(exported, nil, 'Export: ohne Namen kein Export')
			eq(said('zuerst deinen Namen'), true, 'Export: Name verlangt')
			-- anderes Preset wählen, auch ein eigenes ohne Namen
			eq(shows('exportPreset=WNE/WNE Social Media\n') and shows('preset=WNE/WNE raw\n'), true, 'Export: Auswahl angezeigt')
			local folder = ADOBE .. '/Lightroom/Export Presets/User Presets'
			os.execute('mkdir -p ' .. q(folder))
			local text = read(SOCIAL):gsub('VornameNachname', '')
			local h = io.open(folder .. '/Mein Web.lrtemplate', 'wb') h:write(text) h:close()
			h = io.open(folder .. '/Per Mail.lrtemplate', 'wb') h:write((text:gsub('com.adobe.ag.export.file', 'com.adobe.ag.export.email'))) h:close()
			set('exportPreset=User Presets/Mein Web')
		end,
		function()
			eq(prefs.exportPreset, 'User Presets/Mein Web', 'Export: Wahl gemerkt')
			eq(shows('exportPreset=User Presets/Mein Web\n') and shows('preset=User Presets/Mein Web\n'), true, 'Export: Wahl angezeigt')
			eq(shows('Per Mail'), false, 'Export: Mail-Preset nicht wählbar')
			set('exportPreset=User Presets/Per Mail')
		end,
		function()
			eq(prefs.exportPreset, 'User Presets/Mein Web', 'Export: nur Wählbares übernommen')
			click('export')
		end,
		function()
			eq(exported ~= nil and #exported.photosToExport, 8, 'Export: mit eigenem Preset')
			exported = nil
			os.remove(ADOBE .. '/Lightroom/Export Presets/User Presets/Mein Web.lrtemplate')
			click('export')
		end,
		function()
			eq(exported, nil, 'Export: kein stiller Ersatz für ein gelöschtes Preset')
			eq(said('Mein Web ist nicht installiert'), true, 'Export: Grund genannt')
			prefs.exportPreset = nil
		end,
	}
	-- Presets und Name in der Leiste, ohne Fenster
	local function install(names) clicks = clicks + 1 write('befehl.txt', 'ID-' .. clicks .. '\ninstall\n' .. names .. '\nEND\n') end
	local own
	window, requests, online, dialogs = nil, 0, true, {}
	prefs.firstName, prefs.lastName, prefs.pluginTag, PLUGIN_TAG = 'Erika', 'Mustermann', nil, 'v0.0.1'
	play {
		rest,
		function()
			eq(not shows('pending=0\n') and shows('firstName=Erika\n'), true, 'Presets: Stand und Name angezeigt')
			eq(shows('fileName=ErikaMustermann\n'), true, 'Presets: Name im Dateinamen')
			install('Erika\t ')
		end,
		function()
			eq(prefs.lastName, 'Mustermann', 'Presets: halber Name wird nicht gemerkt')
			eq(not shows('pending=0\n') and said('Vor- und Nachnamen'), true, 'Presets: und nichts installiert')
			own = requests
			install(' Jörg \t Muster-Mann ')
		end,
		function()
			eq(prefs.firstName .. '|' .. prefs.lastName, 'Jörg|Muster-Mann', 'Presets: Name gemerkt')
			eq(read(SOCIAL):find('"JoergMuster-Mann"', 1, true) ~= nil, true, 'Presets: neuer Name eingesetzt')
			eq(shows('pending=0\n') and shows('presetHead=Fertig installiert\n'), true, 'Presets: gemeldet')
			eq(shows('presetText=Bitte Lightroom neu starten\n'), true, 'Presets: Neustart steht auch unten')
			eq(requests, own, 'Presets: Installieren fragt nicht erneut bei GitHub')
			PLUGIN_TAG = 'v99.0.0'
			click('refresh')
		end,
		function()
			eq(requests > own, true, 'Presets: Neu prüfen fragt GitHub')
			eq(shows('pluginNote=Plugin 99.0.0 verfügbar\n') and shows('pluginAction=Herunterladen\n'), true, 'Presets: neue Plugin-Version')
			eq(shows('presetHead=Bitte Lightroom neu starten\n') and shows('pending=0\n'), true, 'Presets: Neustart bleibt stehen')
			click('update')
		end,
		function()
			eq(browsed ~= nil and browsed:find('v99.0.0', 1, true) ~= nil, true, 'Presets: Update im Entwicklerordner nur im Browser')
			eq(window, nil, 'Presets: kein Fenster')
			PLUGIN_TAG = 'v0.0.1'
			click('refresh')
		end,
		function()
			eq(shows('pluginNote=\n'), true, 'Presets: Hinweis wieder weg')
			eq(shows('startCheck=\n') and shows('panelAtStart=\n') and shows('page=\n'), true, 'Einstellungen: Schalter angezeigt')
			clicks = clicks + 1 write('befehl.txt', 'ID-' .. clicks .. '\nset\nstartCheck=1\nEND\n')
		end,
		function()
			eq(prefs.startCheck, true, 'Einstellungen: Schalter gemerkt')
			clicks = clicks + 1 write('befehl.txt', 'ID-' .. clicks .. '\nset\nlastName=1\nEND\n')
		end,
		function()
			eq(prefs.lastName, 'Muster-Mann', 'Einstellungen: nur bekannte Schalter')
			dofile(PLUGIN .. '/SettingsMenu.lua')
		end,
		function()
			eq(shows('page=1\n'), true, 'Einstellungen: Menü wechselt in der Leiste')
			prefs.lastName = 'Beispiel' -- im Zusatzmodul-Manager geändert
		end,
		rest, rest, rest, rest, rest,
		function() eq(shows('fileName=JoergBeispiel\n') and not shows('pending=0\n'), true, 'Einstellungen: Name von außen bemerkt') end,
	}
	eq(window, nil, 'Einstellungen: kein Fenster')
	-- Leiste beim Start von Lightroom, nur auf Wunsch
	before, prefs.startCheck, prefs.panelAtStart = opened, false, false
	start()
	eq(opened, before, 'Start: ohne Wunsch keine Leiste')
	prefs.panelAtStart = true
	-- der Katalog antwortet erst beim dritten Versuch
	local app, tries = mods.LrApplication, 0
	local catalog = app.activeCatalog
	app.activeCatalog = function()
		tries = tries + 1
		if tries < 3 then error('noch nicht bereit') end
		return catalog()
	end
	play({ rest }, 'Init.lua')
	app.activeCatalog = catalog
	eq(opened, before + 1, 'Start: Leiste eingeblendet')
	eq(tries >= 3, true, 'Start: auf den Katalog gewartet')
	prefs.panelAtStart = false
	ExifTool.addDate, midExport = addDate, nil
	targets, target = { photo }, photo
	-- nach dem Schließen wieder zu öffnen; ohne Lebenszeichen endet die Schleife
	before = opened
	local rounds = 0
	onSleep = function() rounds = rounds + 1 if rounds > 1000 then error('Schleife endet nicht') end end
	dofile(PLUGIN .. '/PanelMenu.lua')
	eq(opened, before + 1, 'wieder zu öffnen')
	-- eine neuere Schleife übernimmt
	rounds = 0
	onSleep = function() rounds = rounds + 1 write('besitzer.txt', 'neu') end
	dofile(PLUGIN .. '/PanelMenu.lua')
	eq(rounds, 1, 'alte Schleife tritt ab')
	onSleep, launch, dialogs = nil, 1, {}
	dofile(PLUGIN .. '/PanelMenu.lua')
	eq(said('ließ sich nicht starten'), true, 'Startfehler gemeldet')
	launch = 0
end)
os.execute('rm -rf ' .. q(HOME))
if not ok then error(err, 0) end
print('OK, ' .. n .. ' Tests')
