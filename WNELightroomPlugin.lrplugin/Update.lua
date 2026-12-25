--[[----------------------------------------------------------------------------
Update.lua
Neue Plugin-Version finden und installieren. Genutzt vom Zusatzmodul-Manager
(PluginInfo.lua) und vom Hinweis im Fenster (MainDialog.lua).

Installieren (nur macOS): Zip des Releases laden, entpacken, Version prüfen und
den Inhalt des Plugin-Ordners ersetzen (curl, ditto, rsync). Ein Plugin, das aus
einem git-Checkout läuft, wird nie überschrieben. Unter Windows bleibt es beim
Herunterladen von Hand.
Vorbild: Capture Time Sync (github.com/t0bn1k/lightroom-capture-time-sync, MIT).
------------------------------------------------------------------------------]]

local LrDate = import 'LrDate'
local LrDialogs = import 'LrDialogs'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrPrefs = import 'LrPrefs'
local LrTasks = import 'LrTasks'

local PresetLogic = require 'PresetLogic'
local Source = require 'Source'

local Update = {}

-- so lange gilt eine Abfrage (GitHub erlaubt ohne Anmeldung 60 Abfragen je
-- Stunde und Internetanschluss, beim Event teilen sich alle das WLAN)
Update.CHECK_SECONDS = 6 * 3600

function Update.installed()
	local text = LrFileUtils.readFile(LrPathUtils.child(_PLUGIN.path, 'Info.lua'))
	return PresetLogic.versionOfInfo(text) or '?'
end

-- Plugin-Ordner in einem git-Checkout gehört einem Entwickler
function Update.isGitCheckout()
	return LrFileUtils.exists(LrPathUtils.child(LrPathUtils.parent(_PLUGIN.path), '.git')) ~= false
end

--- Kann das Plugin sich hier selbst ersetzen?
function Update.canInstallHere()
	return MAC_ENV and not Update.isGitCheckout()
end

--- Release-Seite zu einem Tag, sonst die Liste der Releases
function Update.page(tag)
	if tag then return 'https://github.com/' .. PresetLogic.PLUGIN_REPO .. '/releases/tag/' .. tag end
	return 'https://github.com/' .. PresetLogic.PLUGIN_REPO .. '/releases'
end

--- Neueste Version abfragen (im Async-Task aufrufen). Das Ergebnis wird
--- gemerkt; force fragt sofort neu. Gibt { tag, installed, newer, error } zurück.
function Update.check(force)
	local prefs = LrPrefs.prefsForPlugin()
	local now = LrDate.currentTime()
	local tag, err = prefs.pluginTag, nil
	if force or not tag or not prefs.pluginCheckedAt or now - prefs.pluginCheckedAt > Update.CHECK_SECONDS then
		local fresh
		fresh, err = Source.pluginTag()
		if fresh then
			tag = fresh
			prefs.pluginTag = fresh
			prefs.pluginCheckedAt = now
		end
	end
	local installed = Update.installed()
	return { tag = tag, installed = installed, newer = PresetLogic.newerPlugin(installed, tag), error = err }
end

--- Text zum Ergebnis von Update.check
function Update.statusText(res)
	if res.newer then
		return 'Version ' .. res.newer .. ' ist verfügbar (installiert: ' .. res.installed .. ').'
	elseif res.error and not res.tag then
		return res.error .. '. Später erneut prüfen.'
	end
	return '✓  Aktuell (Version ' .. res.installed .. ').'
end

local function shellQuote(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

--- Version zum Tag laden und installieren (im Async-Task aufrufen).
--- Fragt vorher nach. Gibt true zurück, wenn installiert wurde.
function Update.install(tag)
	local version = tag and tag:gsub('^[vV]', '')
	local zipUrl = PresetLogic.pluginZipUrl(tag)
	if not zipUrl or not Update.canInstallHere() then return false end

	local answer = LrDialogs.confirm('Version ' .. version .. ' installieren?',
		'Der Plugin-Ordner wird durch die neue Version ersetzt. Danach Lightroom neu starten. Deine Presets und dein Name bleiben erhalten.',
		'Update installieren', 'Abbrechen')
	if answer ~= 'ok' then return false end

	local tmp = LrPathUtils.child(LrPathUtils.getStandardFilePath('temp'), 'WNELightroomPlugin-update')
	LrFileUtils.delete(tmp)
	LrFileUtils.createAllDirectories(tmp)
	local zip = LrPathUtils.child(tmp, 'update.zip')
	local unpacked = LrPathUtils.child(tmp, 'unpacked')

	local function fail(text)
		LrFileUtils.delete(tmp)
		LrDialogs.message('Das Update konnte nicht installiert werden.', text, 'warning')
		return false
	end

	if LrTasks.execute('/usr/bin/curl -fsSL -o ' .. shellQuote(zip) .. ' ' .. shellQuote(zipUrl)) ~= 0 then
		return fail('Download fehlgeschlagen. Bitte Internetverbindung prüfen.')
	end
	if LrTasks.execute('/usr/bin/ditto -x -k ' .. shellQuote(zip) .. ' ' .. shellQuote(unpacked)) ~= 0 then
		return fail('Der Download ließ sich nicht entpacken.')
	end
	-- die Zip enthält den Ordner WNELightroomPlugin.lrplugin in genau der angekündigten Version
	local newFolder = LrPathUtils.child(unpacked, 'WNELightroomPlugin.lrplugin')
	local newVersion = PresetLogic.versionOfInfo(LrFileUtils.readFile(LrPathUtils.child(newFolder, 'Info.lua')) or '')
	if newVersion ~= version then
		return fail('Der Download enthält nicht die erwartete Version.')
	end
	if LrTasks.execute('/usr/bin/rsync -a --delete ' .. shellQuote(newFolder .. '/') .. ' ' .. shellQuote(_PLUGIN.path .. '/')) ~= 0 then
		return fail('Der Plugin-Ordner konnte nicht ersetzt werden.')
	end
	LrFileUtils.delete(tmp)
	LrDialogs.message('Version ' .. version .. ' installiert', 'Bitte Lightroom neu starten.', 'info')
	return true
end

return Update
