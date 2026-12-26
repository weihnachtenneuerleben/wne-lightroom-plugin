--[[----------------------------------------------------------------------------
Panel.lua
Schwebende Leiste (Prototyp, nur Mac). Fenster von Lightroom-Plugins bleiben
nicht vorne; deshalb zeichnet ein kleines mitgeliefertes Programm die Leiste
(WNE Leiste.app, Quelltext in panel/). Hier läuft die Gegenseite: Auswahl
beobachten, Stand schreiben, Befehle ausführen. Austausch über kleine
Textdateien, siehe panel/Bridge.swift.
Anders als das Fenster fasst die Leiste nie den ganzen Filmstreifen an: ohne
Auswahl ist nichts zu tun.
------------------------------------------------------------------------------]]

local LrApplication = import 'LrApplication'
local LrDate = import 'LrDate'
local LrDialogs = import 'LrDialogs'
local LrFileUtils = import 'LrFileUtils'
local LrFunctionContext = import 'LrFunctionContext'
local LrHttp = import 'LrHttp'
local LrPathUtils = import 'LrPathUtils'
local LrPrefs = import 'LrPrefs'
local LrTasks = import 'LrTasks'

local ExifTool = require 'ExifTool'
local Export = require 'Export'
local Files = require 'Files'
local IsoPhotos = require 'IsoPhotos'
local IsoRules = require 'IsoRules'
local Look = require 'Look'
local PresetLogic = require 'PresetLogic'
local Report = require 'Report'
local Source = require 'Source'
local Stories = require 'Stories'
local Sync = require 'Sync'
local Update = require 'Update'

local Panel = {
	APP = LrPathUtils.child(_PLUGIN.path, 'WNE Leiste.app'),
}

local TICK = 0.25 -- Sekunden zwischen zwei Blicken auf Auswahl und Befehle
local BEAT = 8 -- Runden: so oft wird der Stand auch unverändert geschrieben
local GONE = 160 -- Runden ohne Lebenszeichen, dann ist die Leiste weg (rund 40 s)
local GLANCE = 4 -- Runden: Stichprobe der Auswahl erneut ansehen (rückgängig gemacht?)
local SWEEP = 12 -- Runden: nächsten Teil der Auswahl erneut ansehen
local PART = 30 -- Fotos je Teil

local running = false
local state -- was die Leiste zeigt; bleibt über das Einblenden hinaus gemerkt
local restart -- warum Lightroom neu starten soll; gilt bis dahin, auch wenn die Leiste zu war
local pages = 0 -- zählt, wie oft die Einstellungen aufgerufen wurden

local function shellQuote(s) return "'" .. s:gsub("'", "'\\''") .. "'" end

function Panel.folder()
	return Files.join(Files.appData(), { 'Adobe', 'Lightroom', 'WNE Lightroom Plugin', 'Leiste' })
end

local NUMBER = { change = true, fresh = true, total = true, noStory = true, pending = true }

--- Stand als Text für die Leiste
function Panel.encode(s)
	local lines = {}
	for _, k in ipairs { 'icon', 'head', 'sub', 'change', 'fresh', 'presetIcon', 'presetText', 'total', 'noStory', 'storyNote', 'examples', 'export',
		'presetHead', 'presetSub', 'presetNote', 'pending', 'nameMissing', 'firstName', 'lastName', 'fileName', 'source', 'version', 'pluginNote', 'pluginAction', 'startCheck', 'panelAtStart', 'exportPreset', 'page',
		'busy', 'hidden' } do
		local v = s[k]
		if v == true then v = 1 elseif not v then v = NUMBER[k] and 0 or '' end
		lines[#lines + 1] = k .. '=' .. tostring(v):gsub('[\r\n]+', ' ')
	end
	for _, id in ipairs(s.exportPresets or {}) do lines[#lines + 1] = 'preset=' .. id end
	-- je Story: Anzahl der ausgewählten Fotos, Name
	local group = ''
	for _, story in ipairs(s.stories or {}) do
		if story.group ~= group then
			group = story.group
			lines[#lines + 1] = 'group=' .. group
		end
		lines[#lines + 1] = 'story=' .. story.count .. '|' .. story.name
	end
	lines[#lines + 1] = 'END'
	return table.concat(lines, '\n') .. '\n'
end

--- Befehlsdatei lesen: Kennung, Befehl, evtl. Angabe (Story oder Name); nil, wenn keiner da oder halb geschrieben
function Panel.decode(text)
	if not text then return nil end
	local id, name = text:match('^([%w%-]+)\n(%a+)\nEND\n$')
	if id then return id, name end
	return text:match('^([%w%-]+)\n(%a+)\n([^\n]+)\nEND\n$')
end

local function loop()
	local catalog = LrApplication.activeCatalog()
	local folder = Panel.folder()
	LrFileUtils.createAllDirectories(folder)
	local function path(name) return LrPathUtils.child(folder, name) end
	-- Reste vom letzten Mal: ein alter Klick darf nichts mehr auslösen
	LrFileUtils.delete(path('befehl.txt'))
	LrFileUtils.delete(path('leiste.txt'))
	-- nach "Neu laden" läuft die alte Schleife evtl. noch: nur die neueste zählt
	local owner = tostring(LrDate.currentTime()) .. '-' .. tostring({}):gsub('%W', '')
	Files.writeAll(path('besitzer.txt'), owner)

	local look -- Einstellungen von „farbe“; nil, wenn das Preset nicht lesbar ist
	local cfg, round, written, writtenAt = nil, 0, nil, 0
	local function publish()
		local text = Panel.encode(state)
		if text ~= written or round - writtenAt >= BEAT then
			if Files.writeAll(path('stand.txt'), text) then written, writtenAt = text, round end
		end
	end
	local function show(icon, head, sub, change, fresh)
		state.icon, state.head, state.sub = icon, head, sub
		state.change, state.fresh = change or 0, fresh or 0
		publish()
	end

	-- Presets: Stand für die Zeile unten und die eigene Ansicht der Leiste
	local pkg, plugin
	local prefs = LrPrefs.prefsForPlugin()
	local function exportPreset() return prefs.exportPreset or Export.DEFAULT end
	local function fileName() return PresetLogic.fileName(prefs.firstName, prefs.lastName) end
	-- Name und Schalter, auch ohne Paket
	local function showSettings()
		state.nameMissing = not PresetLogic.nameComplete(prefs.firstName, prefs.lastName)
		state.firstName, state.lastName, state.fileName = prefs.firstName, prefs.lastName, fileName()
		state.startCheck, state.panelAtStart = prefs.startCheck ~= false, prefs.panelAtStart == true
		state.exportPreset, state.exportPresets = exportPreset(), Export.list()
	end
	-- der Hinweis bleibt stehen, bis Lightroom neu gestartet ist
	local function showRestart(installed)
		if not restart or state.presetIcon ~= 'ok' then return end
		state.presetIcon, state.presetText = 'warn', 'Bitte Lightroom neu starten'
		-- gleich nach dem Installieren sagt das schon die Meldung dazu
		if not installed then state.presetHead, state.presetSub = 'Bitte Lightroom neu starten', restart end
	end
	local function showPresets(out, applied)
		local missing = not PresetLogic.nameComplete(prefs.firstName, prefs.lastName)
		state.presetIcon, state.presetText = Report.presets(out, missing)
		local _, head, sub = Report.headline(out, applied, missing)
		local problems = Report.problems(out)
		if not ExifTool.available() then problems[#problems + 1] = 'Datumsstichwort nicht verfügbar, bitte das Plugin neu installieren' end
		state.presetHead, state.presetSub, state.presetNote = head, sub, table.concat(problems, ' · ')
		state.pending, state.source = Report.pending(out), Report.source(pkg)
		if applied and out.changedDevelop then restart = 'Dann erscheinen die neuen Entwicklungs-Presets.' end
		showSettings()
		showRestart(applied)
		publish()
	end
	local function showPlugin(res)
		plugin = res
		state.pluginNote = res.newer and 'Plugin ' .. res.newer .. ' verfügbar' or ''
		state.pluginAction = res.newer and (Update.canInstallHere() and 'Installieren' or 'Herunterladen') or ''
		state.version = res.installed
		publish()
	end

	-- Regeln und Stand der Presets laden; now: sofort bei GitHub nachsehen
	local function load(now)
		pkg = now and Source.load() or Source.recent()
		local err
		cfg, err = IsoRules.parse(Source.isoRules(pkg))
		if not cfg then show('error', 'ISO-Regeln fehlen oder sind fehlerhaft', tostring(err)) end
		look = pkg and Look.parse(Files.readAll(Files.childPath(pkg.base, Look.FILE)))
		if pkg then
			showPresets(Sync.run(false, fileName(), pkg), false)
		else
			state.presetIcon, state.presetText = 'error', 'Kein Preset-Paket'
			state.presetHead, state.presetSub, state.pending = 'Kein Preset-Paket', 'Bitte Internetverbindung prüfen.', 0
			showSettings()
			publish()
		end
		showPlugin(Update.check(now == true))
	end

	-- ausgewählte Fotos; ohne Auswahl leer statt ganzer Filmstreifen
	local function selected()
		return catalog:getTargetPhoto() and catalog:getTargetPhotos() or {}
	end
	local function signature(photos)
		local ids = {}
		for i, p in ipairs(photos) do ids[i] = tostring(p.localIdentifier) end
		return table.concat(ids, ',')
	end

	local list = {} -- zuletzt gesehener Stand der Auswahl, in deren Reihenfolge
	local samples = {} -- Stellen in list, an denen zuletzt ein Knopf gewirkt hat
	local nextPart = 1

	-- hat einer der Knöpfe gewirkt, oder wurde er rückgängig gemacht?
	local function stepped(a, b)
		return a.info.lum ~= b.info.lum or a.info.color ~= b.info.color or a.fresh ~= b.fresh
	end
	local function changed(a, b)
		return stepped(a, b) or a.info.exposure ~= b.info.exposure or a.info.shadows ~= b.info.shadows
	end
	local function showCount()
		local c = IsoPhotos.count(list)
		local icon, head, sub = Report.selection(c)
		show(icon, head, sub, c.change, c.fresh)
	end

	-- Prüfen; false, wenn abgebrochen, weil geklickt oder anders ausgewählt wurde
	local function check(photos)
		if not cfg then return true end
		if #photos > 100 then show('wait', 'Prüfe ' .. #photos .. ' Fotos …', '') end
		local first, calls = catalog:getTargetPhoto(), 0
		local new = IsoPhotos.inspect(catalog, photos, cfg.rules, function()
			calls = calls + 1
			return calls % 25 == 0 and (catalog:getTargetPhoto() ~= first or Files.readAll(path('befehl.txt')) ~= nil)
		end, nil, look)
		if not new then return false end
		-- Wo zuletzt etwas angepasst wurde (Knöpfe, Vorschau), würde
		-- auch Rückgängig etwas ändern: zwei dieser Fotos im Blick behalten
		local known, hits = {}, {}
		for _, e in ipairs(list) do known[e.photo.localIdentifier] = e end
		for i, e in ipairs(new) do
			local old = known[e.photo.localIdentifier]
			if old and stepped(old, e) then hits[#hits + 1] = i end
		end
		if #hits > 0 then
			samples = { hits[1], hits[#hits] }
		elseif #new ~= #list then
			samples = {}
		end
		list, nextPart = new, 1
		showCount()
		return true
	end

	-- Einige Fotos der unveränderten Auswahl erneut ansehen und die Anzeige
	-- nachführen. Gibt zurück, ob sich etwas geändert hat.
	local function recheck(places)
		local photos = {}
		for i, at in ipairs(places) do photos[i] = list[at].photo end
		if not cfg or #photos == 0 then return false end
		local any = false
		for i, e in ipairs(IsoPhotos.inspect(catalog, photos, cfg.rules, nil, nil, look)) do
			local at = places[i]
			if changed(list[at], e) then any = true end
			list[at] = e
		end
		if any then showCount() end
		return any
	end

	-- Dieselbe Auswahl, evtl. in Lightroom bearbeitet oder rückgängig gemacht.
	-- Alles auf einmal zu prüfen wäre bei vielen Fotos zu teuer: das aktive Foto
	-- und zwei zuletzt angepasste oft, der Rest reihum. Gibt true zurück, wenn
	-- eine vollständige Prüfung nötig ist.
	local function glance()
		local target = catalog:getTargetPhoto()
		local id = target and target.localIdentifier
		local places = {}
		for _, at in ipairs(samples) do
			if list[at] and list[at].photo.localIdentifier ~= id then places[#places + 1] = at end
		end
		if recheck(places) then return true end
		for at, e in ipairs(list) do
			if e.photo.localIdentifier == id then
				recheck { at }
				break
			end
		end
		return false
	end
	local function sweep()
		local places = {}
		for at = nextPart, math.min(#list, nextPart + PART - 1) do places[#places + 1] = at end
		nextPart = nextPart + PART
		if nextPart > #list then nextPart = 1 end
		return recheck(places)
	end

	-- Stories: Stichwörter der Auswahl merken, getrennt von der Entwicklung
	local stories, storyText = {}, nil
	local tagged, tags, tagSamples, nextTag = {}, {}, {}, 1
	local function showStories()
		local counts, none = Stories.count(stories, tags)
		state.stories, state.total, state.noStory = {}, #tagged, none
		for i, s in ipairs(stories) do state.stories[i] = { name = s.name, group = s.group, count = counts[i] } end
		publish()
	end
	-- Liste neu lesen, wenn sich die Datei geändert hat
	local function loadStories()
		local own = Files.readAll(LrPathUtils.child(LrPathUtils.parent(folder), 'stories.txt'))
		local text = own or Files.readAll(LrPathUtils.child(_PLUGIN.path, 'stories.txt')) or ''
		if text == storyText and state.examples == not own then return end
		storyText, state.examples = text, not own
		local list, err = Stories.parse(text)
		stories, state.storyNote = list or {}, err or ''
		showStories()
	end
	local function readTags(photos)
		local new, known, hits = Stories.read(catalog, photos), {}, {}
		for i, p in ipairs(tagged) do known[p.localIdentifier] = tags[i] end
		for i, p in ipairs(photos) do
			local old = known[p.localIdentifier]
			if old and old ~= new[i] then hits[#hits + 1] = i end
		end
		-- wie bei samples: hier würde auch Rückgängig etwas ändern
		if #hits > 0 then tagSamples = { hits[1], hits[#hits] } elseif #photos ~= #tagged then tagSamples = {} end
		tagged, tags, nextTag = photos, new, 1
		showStories()
	end
	-- einige Fotos erneut ansehen; true, wenn sich Stichwörter geändert haben
	local function tagsChanged(places)
		local photos = {}
		for i, at in ipairs(places) do photos[i] = tagged[at] end
		if #photos == 0 then return false end
		for i, t in ipairs(Stories.read(catalog, photos)) do
			if t ~= tags[places[i]] then return true end
		end
		return false
	end
	local function glanceTags()
		local places = {}
		for _, at in ipairs(tagSamples) do if tagged[at] then places[#places + 1] = at end end
		return tagsChanged(places)
	end
	local function sweepTags()
		local places = {}
		for at = nextTag, math.min(#tagged, nextTag + PART - 1) do places[#places + 1] = at end
		nextTag = nextTag + PART
		if nextTag > #tagged then nextTag = 1 end
		return tagsChanged(places)
	end

	local dirty, tagsDirty = true, true
	-- Fenster des Plugins öffnen; solange ist die Leiste ausgeblendet
	local function window(module)
		state.hidden = true
		publish()
		require(module).open(function()
			state.hidden = false
			dirty = true
		end)
	end

	local reload = true
	local commands = {}
	-- frisch prüfen (Belichtung und Tiefen können sich geändert haben), dann anpassen
	function commands.apply()
		if not cfg then return end
		local fresh = IsoPhotos.inspect(catalog, selected(), cfg.rules)
		if fresh and IsoPhotos.count(fresh).change > 0 then
			local n = IsoPhotos.apply(catalog, fresh, cfg)
			LrDialogs.showBezel(n == 0 and 'Nichts angepasst, Lightroom ist beschäftigt'
				or n == 1 and '1 Foto angepasst' or n .. ' Fotos angepasst')
		end
	end
	-- farbe und Rauschreduzierung auf alle noch unbearbeiteten Fotos der Auswahl
	function commands.look()
		if not cfg or not look then return end
		local fresh = IsoPhotos.inspect(catalog, selected(), cfg.rules, nil, nil, look)
		if fresh and IsoPhotos.count(fresh).fresh > 0 then
			local n = IsoPhotos.applyLook(catalog, fresh, cfg, look)
			LrDialogs.showBezel(n == 0 and 'Nichts angepasst, Lightroom ist beschäftigt'
				or n == 1 and '1 Foto bearbeitet' or n .. ' Fotos bearbeitet')
		end
	end
	-- Story für die Auswahl an- oder ausschalten. Die Entwicklung bleibt gleich,
	-- deshalb danach nur die Stichwörter neu lesen.
	function commands.story(name)
		local photos = selected()
		for _, s in ipairs(stories) do
			if s.name == name and #photos > 0 then
				local what, n = Stories.toggle(catalog, photos, stories, s)
				LrDialogs.showBezel(n == 0 and 'Nichts geändert, Lightroom ist beschäftigt'
					or (n == 1 and '1 Foto' or n .. ' Fotos') .. (what == 'add' and ': ' .. name or ' nicht mehr bei ' .. name))
			end
		end
		return 'tags'
	end
	-- Auswahl exportieren, sobald jedes Foto eine Story hat. Der Export läuft
	-- neben der Schleife, damit die Leiste weiter antwortet.
	function commands.export()
		local photos = selected()
		if #photos == 0 or #stories == 0 or state.export ~= '' then return 'tags' end
		local _, none = Stories.count(stories, Stories.read(catalog, photos))
		if none > 0 then
			LrDialogs.showBezel('Nicht exportiert, ' .. (none == 1 and '1 Foto' or none .. ' Fotos') .. ' ohne Story')
			return 'tags'
		end
		local settings, err = Export.settings(exportPreset())
		if not settings then
			LrDialogs.showBezel(err == 'name' and 'Bitte zuerst deinen Namen eintragen' or err)
			return 'tags'
		end
		state.export = 'Export startet …'
		LrFunctionContext.postAsyncTaskWithContext('WNELightroomPluginExport', function(context)
			context:addCleanupHandler(function() state.export = '' end)
			LrDialogs.attachErrorDialogToFunctionContext(context)
			Export.run(context, photos, settings, function(i, n) state.export = 'Exportiert ' .. i .. ' von ' .. n end)
		end)
		return 'tags'
	end
	function commands.preview()
		-- ohne Auswahl nähme das Fenster den ganzen Filmstreifen
		if catalog:getTargetPhoto() then window('IsoWindow') end
	end
	-- Name merken und alles installieren, was fehlt oder veraltet ist.
	-- Angabe: Vorname, Tabulator, Nachname
	function commands.install(names)
		local first, last = tostring(names or ''):match('^%s*(.-)%s*\t%s*(.-)%s*$')
		if not pkg or not PresetLogic.nameComplete(first, last) then
			LrDialogs.showBezel(pkg and 'Bitte Vor- und Nachnamen eintragen' or 'Kein Preset-Paket')
			return 'tags'
		end
		prefs.firstName, prefs.lastName = first, last
		showPresets(Sync.run(true, fileName(), pkg), true)
		return 'tags'
	end
	function commands.refresh() load(true) end
	function commands.update()
		if not plugin or not plugin.newer then return 'tags' end
		if not Update.canInstallHere() then
			LrHttp.openUrlInBrowser(Update.page(plugin.tag))
			return 'tags'
		end
		-- Lightroom fragt nach; solange ist die Leiste ausgeblendet
		state.hidden = true
		publish()
		local ok, done = LrTasks.pcall(Update.install, plugin.tag)
		state.hidden = false
		if not ok then error(done, 0) end
		if done then
			state.pluginNote, state.pluginAction = '', ''
			restart = 'Dann läuft die neue Plugin-Version.'
			showRestart()
		end
		return 'tags'
	end
	-- Schalter der Einstellungen, z. B. "startCheck=0", oder "exportPreset=WNE/WNE raw"
	function commands.set(what)
		local id = tostring(what or ''):match('^exportPreset=(.+)$')
		for _, known in ipairs(id and Export.list() or {}) do
			if known == id then prefs.exportPreset = id end
		end
		local key, value = tostring(what or ''):match('^(%a+)=([01])$')
		if key == 'startCheck' or key == 'panelAtStart' then prefs[key] = value == '1' end
		showSettings()
		return 'tags'
	end

	state.busy = false
	showSettings()
	show('wait', 'Lade Regeln …', '')
	local status = LrTasks.execute('/usr/bin/open -g ' .. shellQuote(Panel.APP) .. ' --args ' .. shellQuote(folder))
	if status ~= 0 then
		LrDialogs.message('Leiste', 'Die Leiste ließ sich nicht starten. Falls macOS sie blockiert: Systemeinstellungen > Datenschutz & Sicherheit > Dennoch öffnen.', 'warning')
		return
	end

	local lastSig, seenSig, alive, aliveAt, lastId = nil, nil, nil, 0, nil
	local glancedAt, sweptAt, tagSig = 0, 0, nil
	while true do
		round = round + 1
		if Files.readAll(path('besitzer.txt')) ~= owner then return end
		local beat = Files.readAll(path('leiste.txt'))
		if beat ~= alive then alive, aliveAt = beat, round end
		if round - aliveAt > GONE then return end

		local id, name, argument = Panel.decode(Files.readAll(path('befehl.txt')))
		if id and id ~= lastId then
			lastId = id
			LrFileUtils.delete(path('befehl.txt'))
			if name == 'close' then return end
			if commands[name] then
				state.busy = true
				publish()
				local ok, err = LrTasks.pcall(commands[name], argument)
				state.busy = false
				if not ok then LrDialogs.message('Leiste', tostring(err), 'critical') end
				tagsDirty = true
				if err ~= 'tags' then dirty = true end
			end
		end

		local pause = TICK
		if not state.hidden then
			if reload then
				reload = false
				load()
			end
			if (round - 1) % SWEEP == 0 then
				loadStories()
				-- in Lightroom angelegt oder gelöscht
				state.exportPresets = Export.list()
			end
			-- im Zusatzmodul-Manager geändert: Name steckt in den Export-Presets
			if round % SWEEP == 0 and fileName() ~= state.fileName then reload = true end
			local t = LrDate.currentTime()
			local photos = selected()
			local sig = signature(photos)
			-- erst prüfen, wenn die Auswahl eine Runde lang gleich bleibt
			local settled = sig == seenSig or #photos <= 1
			seenSig = sig
			-- vor der Entwicklung: geht schneller, die Stories stehen gleich da
			if settled and (tagsDirty or sig ~= tagSig) then
				readTags(photos)
				tagSig, tagsDirty = sig, false
			elseif settled then
				if round % GLANCE == 0 then tagsDirty = glanceTags() end
				if not tagsDirty and round % SWEEP == 0 then tagsDirty = sweepTags() end
			end
			if settled and not dirty and sig == lastSig then
				if round - glancedAt >= GLANCE then
					glancedAt = round
					dirty = glance()
				end
				if not dirty and round - sweptAt >= SWEEP then
					-- hat sich etwas geändert, gleich beim nächsten Teil weitersehen
					if not sweep() then sweptAt = round end
				end
			end
			if settled and (dirty or sig ~= lastSig) then
				if check(photos) then lastSig, dirty, glancedAt, sweptAt = sig, false, round, round end
			end
			-- bei sehr vielen Fotos seltener nachsehen, damit Lightroom flüssig bleibt
			pause = math.max(TICK, math.min(3, (LrDate.currentTime() - t) * 4))
		end
		publish()
		LrTasks.sleep(pause)
	end
end

function Panel.available()
	return MAC_ENV and LrFileUtils.exists(Panel.APP) and true or false
end

--- settings: gleich die Einstellungen zeigen
function Panel.open(settings)
	if not Panel.available() then
		LrDialogs.message('Leiste', MAC_ENV and 'In dieser Version des Plugins ist die Leiste nicht enthalten.'
			or 'Die Leiste gibt es nur auf dem Mac.', 'info')
		return
	end
	if running then
		-- holt sie zurück, falls sie außerhalb des Bildschirms liegt oder beendet wurde
		state.hidden = false
		if settings then pages = pages + 1 end
		state.page = settings and pages or ''
		LrTasks.startAsyncTask(function()
			LrTasks.execute('/usr/bin/open -g ' .. shellQuote(Panel.APP) .. ' --args ' .. shellQuote(Panel.folder()))
		end)
		return
	end
	running = true
	if settings then pages = pages + 1 end
	state = { page = settings and pages or '', presetIcon = 'wait', presetText = 'Prüfe Presets …', hidden = false, export = '' }
	LrFunctionContext.postAsyncTaskWithContext('WNELightroomPluginPanel', function(context)
		context:addCleanupHandler(function() running = false end)
		LrDialogs.attachErrorDialogToFunctionContext(context)
		loop()
	end)
end

return Panel
