--[[----------------------------------------------------------------------------
PluginInfo.lua
Eigener Bereich im Zusatzmodul-Manager: Icon, Kurzbeschreibung, Version,
Einstellungen (siehe Settings.lua),
Updates (prüfen, „Was ist neu“, installieren; siehe Update.lua).
------------------------------------------------------------------------------]]

local LrFileUtils = import 'LrFileUtils'
local LrHttp = import 'LrHttp'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'
local LrView = import 'LrView'

local PresetLogic = require 'PresetLogic'
local Settings = require 'Settings'
local Update = require 'Update'

local bind = LrView.bind

-- neueste Version abfragen; force: nicht den gemerkten Stand nehmen
local function checkForUpdate(props, force)
	props.WNE_tag = nil
	props.WNE_canInstall = false
	props.WNE_status = 'Suche nach Updates ...'
	LrTasks.startAsyncTask(function()
		local res = Update.check(force)
		props.WNE_tag = res.tag
		props.WNE_canInstall = res.newer ~= nil and Update.canInstallHere()
		props.WNE_status = Update.statusText(res)
	end)
end

local function installUpdate(props)
	local tag = props.WNE_tag
	LrTasks.startAsyncTask(function()
		props.WNE_canInstall = false
		props.WNE_status = 'Lade und installiere ...'
		if Update.install(tag) then
			props.WNE_status = 'Version ' .. tag:gsub('^[vV]', '') .. ' installiert – bitte Lightroom neu starten.'
		else
			checkForUpdate(props, false)
		end
	end)
end

local function updateSection(f, props)
	local hint
	if Update.isGitCheckout() then
		hint = 'Läuft aus einem git-Checkout – bitte mit git aktualisieren.'
	elseif not MAC_ENV then
		hint = 'Unter Windows: Zip über „Was ist neu“ laden und den Ordner WNELightroomPlugin.lrplugin ersetzen.'
	end
	local rows = {
		title = 'Updates',
		bind_to_object = props,
		spacing = f:control_spacing(),
		f:static_text { title = bind 'WNE_status', width_in_chars = 60 },
		f:row {
			spacing = f:control_spacing(),
			f:push_button { title = 'Erneut prüfen', action = function() checkForUpdate(props, true) end },
			f:push_button { title = 'Was ist neu', action = function() LrHttp.openUrlInBrowser(Update.page(props.WNE_tag)) end },
			f:push_button {
				title = 'Update installieren',
				enabled = bind 'WNE_canInstall',
				action = function() installUpdate(props) end,
			},
		},
	}
	if hint then rows[#rows + 1] = f:static_text { title = hint, font = '<system/small>' } end
	return rows
end

-- gespeichert wird beim Schließen (endDialog)
local function settingsSection(f, props)
	local rows = Settings.rows(f, props)
	rows.title = 'Einstellungen'
	return rows
end

local function sectionsForTopOfDialog(f, props)
	-- im Zusatzmodul-Manager immer frisch fragen
	checkForUpdate(props, true)
	local text = LrFileUtils.readFile(LrPathUtils.child(_PLUGIN.path, 'Info.lua'))
	local version = PresetLogic.versionOfInfo(text) or '?'
	return {
		{
			title = 'WNE Lightroom Plugin',
			f:row {
				spacing = f:control_spacing() * 2,
				f:picture { value = _PLUGIN:resourceId('icon.png') },
				f:column {
					spacing = f:label_spacing(),
					fill_horizontal = 1,
					f:static_text {
						title = 'Presets des Fototeams von „Weihnachten neu erleben“ installieren und abgleichen.',
						font = '<system/bold>',
					},
					f:static_text {
						title = 'Start: Datei > Plug-in-Extras > Presets synchronisieren...',
						font = '<system/small>',
					},
					f:static_text { title = 'Version ' .. version, font = '<system/small>' },
					f:row {
						spacing = f:control_spacing(),
						f:push_button {
							title = 'weihnachten-neu-erleben.de',
							action = function() LrHttp.openUrlInBrowser('https://weihnachten-neu-erleben.de/') end,
						},
						f:push_button {
							title = 'Presets auf GitHub',
							action = function() LrHttp.openUrlInBrowser('https://github.com/weihnachtenneuerleben/wne-lightroom-presets') end,
						},
						f:push_button {
							title = 'Anleitung',
							action = function() LrHttp.openUrlInBrowser('https://github.com/weihnachtenneuerleben/wne-lightroom-plugin#readme') end,
						},
					},
				},
			},
		},
		settingsSection(f, props),
		updateSection(f, props),
	}
end

return {
	sectionsForTopOfDialog = sectionsForTopOfDialog,
	endDialog = Settings.save,
}
