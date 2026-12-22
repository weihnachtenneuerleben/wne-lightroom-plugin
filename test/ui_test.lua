-- Läuft die Fenster und die Prüfung beim Start gegen ein nachgebautes Lightroom:
-- lua test/ui_test.lua (aus dem Repo-Ordner). Ersetzt keinen Test in Lightroom.
local PLUGIN = 'WNEPresetSync.lrplugin'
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
local onPanel, fronted = nil, 0
local PKG, PLUGIN_TAG = '2030.1.1', 'v0.0.1'
local target, targets, applied = nil, {}, 0

MAC_ENV = true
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
		startAsyncTask = function(fn) fn() end, sleep = function() end, pcall = pcall, yield = function() end,
		execute = function(c) local r = os.execute(c) return (r == true or r == 0) and 0 or 1 end,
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
	LrHttp = {
		openUrlInBrowser = function() end,
		get = function(url)
			requests = requests + 1
			if not online then return nil end
			if url:find('api.github.com', 1, true) then
				local tag = url:find('preset-sync', 1, true) and PLUGIN_TAG or PKG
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
		presentFloatingDialog = function(_, t)
			t.onShow({ toFront = function() fronted = fronted + 1 end, close = function() end })
			onPanel(t)
			t.windowWillClose()
		end,
		presentModalDialog = function(t) window = t.contents if onWindow then onWindow(t.contents) end return 'ok' end,
	},
	LrApplication = { activeCatalog = function() return {
		getTargetPhoto = function() return target end,
		getTargetPhotos = function() return targets end,
		batchGetRawMetadata = function(_, list) local o = {} for _, p in ipairs(list) do o[p] = p.raw end return o end,
		batchGetFormattedMetadata = function(_, list) local o = {} for _, p in ipairs(list) do o[p] = p.fmt end return o end,
		createKeyword = function() return {} end,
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
local WNE = HOME .. '/Library/Application Support/Adobe/CameraRaw/Settings/WNE/WNE farbe.xmp'
local SOCIAL = HOME .. '/Library/Application Support/Adobe/Lightroom/Export Presets/WNE/WNE Social Media.lrtemplate'

local ok, err = pcall(function()
	-- Start ohne Internet: still, kein Rückfall auf ältere Pakete
	online = false
	start()
	eq(#dialogs, 0, 'offline still')
	online = true

	-- erster Start: einrichten, Fenster mit Namensfeld
	start()
	eq(said('[Einrichten]'), true, 'erster Start')
	eq(has(window, 'Vorname*'), true, 'Namensfeld beim ersten Mal')
	eq(has(window, 'WNE Preset Sync'), true, 'Kopf')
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
	eq(sh('grep -rl "alt -->" ' .. q(HOME .. '/Library/Application Support/Adobe/Lightroom/WNE Preset Sync/Backup')) ~= '', true, 'Backup')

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
	local root = HOME .. '/Library/Application Support/Adobe/Lightroom/WNE Preset Sync/Paket/'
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

	-- Leiste: folgt der Auswahl, passt an, fasst ohne Auswahl nichts an
	local function button(v, title)
		if type(v) ~= 'table' then return nil end
		if v.kind == 'push_button' and v.title == title then return v end
		for _, c in ipairs(v) do local b = button(c, title) if b then return b end end
	end
	local lum = 0
	function photo:getDevelopSettings() return { LuminanceSmoothing = lum } end
	function photo:applyDevelopSettings(s) lum = s.LuminanceSmoothing end
	local shown = 0
	onPanel = function(t)
		shown = shown + 1
		local d = t.contents.bind_to_object
		eq(d.isoText, '1 Foto braucht Rauschreduzierung', 'Leiste: Auswahl beim Öffnen')
		eq(d.presetText:find('Preset', 1, true) ~= nil, true, 'Leiste: Presets')
		dofile(PLUGIN .. '/PanelMenu.lua')
		eq(fronted, 1, 'zweiter Aufruf holt die Leiste nach vorn')
		target = nil
		t.selectionChangeObserver()
		eq(d.isoText, 'Nichts ausgewählt', 'Leiste: Auswahl aufgehoben')
		eq(d.change, 0, 'Leiste: Knopf aus')
		button(t.contents, 'Anpassen').action()
		eq(lum, 0, 'ohne Auswahl nichts angepasst')
		target = photo
		t.selectionChangeObserver()
		button(t.contents, 'Anpassen').action()
		eq(lum, 18, 'Leiste passt an')
		eq(d.isoText, 'Rauschreduzierung passt', 'Leiste danach aktuell')
		eq(d.busy, false, 'Leiste wieder frei')
		-- von außen verändert, dann Vorschau: danach stimmt die Anzeige wieder
		lum = 0
		t.selectionChangeObserver()
		eq(d.change, 1, 'Leiste: wieder offen')
		button(t.contents, 'Vorschau …').action()
		eq(d.change, 0, 'Leiste nach der Vorschau aktuell')
	end
	dofile(PLUGIN .. '/PanelMenu.lua')
	onPanel = function() shown = shown + 1 end
	dofile(PLUGIN .. '/PanelMenu.lua')
	eq(shown, 2, 'nach dem Schließen wieder zu öffnen')
end)
os.execute('rm -rf ' .. q(HOME))
if not ok then error(err, 0) end
print('OK, ' .. n .. ' Tests')
