--[[----------------------------------------------------------------------------
Start.lua
Prüfung beim Start von Lightroom. Meldet sich nur, wenn etwas zu tun ist, und
zu demselben Stand nur einmal. Abschaltbar im Zusatzmodul-Manager.
------------------------------------------------------------------------------]]

local LrDialogs = import 'LrDialogs'
local LrPrefs = import 'LrPrefs'

local PresetLogic = require 'PresetLogic'
local Report = require 'Report'
local Source = require 'Source'
local Sync = require 'Sync'
local Update = require 'Update'

local Start = {}

Start.DELAY = 15 -- Sekunden nach dem Laden des Plugins

--- Prüfen ohne etwas zu ändern. Gibt den Hinweis (PresetLogic.startNotice)
--- und das Paket zurück, oder nil.
function Start.check()
	local prefs = LrPrefs.prefsForPlugin()
	if prefs.startCheck == false then return nil end
	local pkg = Source.recent()
	-- Rückfall-Pakete können älter sein als das Installierte: dann nichts melden
	if not pkg or pkg.note then return nil end
	local name = PresetLogic.fileName(prefs.firstName, prefs.lastName)
	local notice = PresetLogic.startNotice {
		nameMissing = not PresetLogic.nameComplete(prefs.firstName, prefs.lastName),
		name = name,
		pending = Report.pending(Sync.run(false, name, pkg)),
		package = pkg.version,
		newer = Update.check(false).newer,
		seen = prefs.startNotice,
	}
	return notice, pkg
end

-- Presets gleich installieren und das Ergebnis melden
local function install(pkg)
	local prefs = LrPrefs.prefsForPlugin()
	local out = Sync.run(true, PresetLogic.fileName(prefs.firstName, prefs.lastName), pkg)
	local icon, title, sub = Report.headline(out, true, false)
	local problems = Report.problems(out)
	if #problems > 0 then sub = table.concat(problems, '\n') end
	LrDialogs.message(title, sub, icon == 'ok' and 'info' or 'warning')
end

--- Hinweis zeigen und auf Wunsch ausführen (im Async-Task aufrufen)
function Start.show(notice, pkg)
	LrPrefs.prefsForPlugin().startNotice = notice.key
	if LrDialogs.confirm(notice.title, notice.text, notice.verb, 'Später') ~= 'ok' then return end
	if notice.action == 'install' then
		install(pkg)
	else
		require('SyncWindow').open()
	end
end

return Start
