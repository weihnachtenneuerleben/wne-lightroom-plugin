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
local LrPathUtils = import 'LrPathUtils'
local LrPrefs = import 'LrPrefs'
local LrTasks = import 'LrTasks'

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

local function shellQuote(s) return "'" .. s:gsub("'", "'\\''") .. "'" end

function Panel.folder()
	return Files.join(Files.appData(), { 'Adobe', 'Lightroom', 'WNE Lightroom Plugin', 'Leiste' })
end

local NUMBER = { change = true, fresh = true, total = true, noStory = true }

--- Stand als Text für die Leiste
function Panel.encode(s)
	local lines = {}
	for _, k in ipairs { 'icon', 'head', 'sub', 'change', 'fresh', 'presetIcon', 'presetText', 'total', 'noStory', 'storyNote', 'export', 'busy', 'hidden' } do
		local v = s[k]
		if v == true then v = 1 elseif not v then v = NUMBER[k] and 0 or '' end
		lines[#lines + 1] = k .. '=' .. tostring(v):gsub('[\r\n]+', ' ')
	end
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

--- Befehlsdatei lesen: Kennung, Befehl, evtl. Angabe (Name der Story); nil, wenn keiner da oder halb geschrieben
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

	-- Regeln und Stand der Presets laden
	local function load()
		local pkg = Source.recent()
		local err
		cfg, err = IsoRules.parse(Source.isoRules(pkg))
		if not cfg then show('error', 'ISO-Regeln fehlen oder sind fehlerhaft', tostring(err)) end
		look = pkg and Look.parse(Files.readAll(Files.childPath(pkg.base, Look.FILE)))
		if pkg then
			local prefs = LrPrefs.prefsForPlugin()
			local out = Sync.run(false, PresetLogic.fileName(prefs.firstName, prefs.lastName), pkg)
			state.presetIcon, state.presetText = Report.presets(out, not PresetLogic.nameComplete(prefs.firstName, prefs.lastName))
		else
			state.presetIcon, state.presetText = 'error', 'Kein Preset-Paket'
		end
		publish()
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
		local text = Files.readAll(LrPathUtils.child(LrPathUtils.parent(folder), 'stories.txt'))
			or Files.readAll(LrPathUtils.child(_PLUGIN.path, 'stories.txt')) or ''
		if text == storyText then return end
		storyText = text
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
	local function window(module, after)
		state.hidden = true
		publish()
		require(module).open(function()
			state.hidden = false
			if after then after() end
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
	-- Story zuweisen und dieselben Fotos exportieren. Der Export läuft neben der
	-- Schleife, damit die Leiste weiter antwortet.
	function commands.export(name)
		local photos = selected()
		local story
		for _, s in ipairs(stories) do if s.name == name then story = s end end
		if not story or #photos == 0 or state.export ~= '' then return 'tags' end
		local settings, err = Export.settings()
		if not settings then
			-- im Fenster lassen sich Name und Presets gleich nachholen
			LrDialogs.showBezel(err == 'name' and 'Bitte zuerst deinen Namen eintragen' or err)
			return commands.presets()
		end
		if not Stories.ensure(catalog, photos, stories, story) then
			LrDialogs.showBezel('Nicht exportiert, Lightroom ist beschäftigt')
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
	function commands.presets() window('SyncWindow', function() reload = true end) end

	state.busy = false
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
			if (round - 1) % SWEEP == 0 then loadStories() end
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

function Panel.open()
	if not MAC_ENV or not LrFileUtils.exists(Panel.APP) then
		LrDialogs.message('Leiste', MAC_ENV and 'In dieser Version des Plugins ist die Leiste nicht enthalten.'
			or 'Die Leiste gibt es nur auf dem Mac.', 'info')
		return
	end
	if running then
		-- holt sie zurück, falls sie außerhalb des Bildschirms liegt oder beendet wurde
		state.hidden = false
		LrTasks.startAsyncTask(function()
			LrTasks.execute('/usr/bin/open -g ' .. shellQuote(Panel.APP) .. ' --args ' .. shellQuote(Panel.folder()))
		end)
		return
	end
	running = true
	state = { presetIcon = 'wait', presetText = 'Prüfe Presets …', hidden = false, export = '' }
	LrFunctionContext.postAsyncTaskWithContext('WNELightroomPluginPanel', function(context)
		context:addCleanupHandler(function() running = false end)
		LrDialogs.attachErrorDialogToFunctionContext(context)
		loop()
	end)
end

return Panel
