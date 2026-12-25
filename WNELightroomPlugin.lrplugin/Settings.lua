--[[----------------------------------------------------------------------------
Settings.lua
Einstellungen: Name und was beim Start von Lightroom passiert. Dieselben Felder
im Zusatzmodul-Manager (PluginInfo.lua) und als kleines Fenster, wo es die
Leiste nicht gibt. Die Leiste hat dafür eine eigene Ansicht.
------------------------------------------------------------------------------]]

local LrBinding = import 'LrBinding'
local LrDialogs = import 'LrDialogs'
local LrFunctionContext = import 'LrFunctionContext'
local LrPrefs = import 'LrPrefs'
local LrView = import 'LrView'

local Panel = require 'Panel'
local PresetLogic = require 'PresetLogic'

local bind = LrView.bind
local Settings = {}

--- Felder; gespeichert wird erst mit Settings.save
function Settings.rows(f, props)
	local prefs = LrPrefs.prefsForPlugin()
	props.WNE_firstName = prefs.firstName or ''
	props.WNE_lastName = prefs.lastName or ''
	props.WNE_startCheck = prefs.startCheck ~= false
	props.WNE_panelAtStart = prefs.panelAtStart == true
	local rows = {
		bind_to_object = props,
		spacing = f:control_spacing(),
		f:row {
			spacing = f:label_spacing(),
			f:static_text { title = 'Vorname' },
			f:edit_field { value = bind 'WNE_firstName', width_in_chars = 14, immediate = true },
			f:spacer { width = 10 },
			f:static_text { title = 'Nachname' },
			f:edit_field { value = bind 'WNE_lastName', width_in_chars = 14, immediate = true },
		},
		f:static_text {
			title = 'Der Name kommt in jeden exportierten Dateinamen. Nach einer Änderung einmal Presets synchronisieren.',
			font = '<system/small>',
		},
		f:checkbox { title = 'Beim Start von Lightroom auf neue Presets und Plugin-Versionen prüfen', value = bind 'WNE_startCheck' },
	}
	if Panel.available() then
		rows[#rows + 1] = f:checkbox { title = 'Leiste beim Start von Lightroom einblenden', value = bind 'WNE_panelAtStart' }
	end
	return rows
end

function Settings.save(props)
	-- Bereich nie aufgebaut: nichts zu speichern
	if props.WNE_startCheck == nil then return end
	local prefs = LrPrefs.prefsForPlugin()
	prefs.startCheck = props.WNE_startCheck
	prefs.panelAtStart = props.WNE_panelAtStart
	-- halbe Namen nicht übernehmen, der bisherige bleibt
	if PresetLogic.nameComplete(props.WNE_firstName, props.WNE_lastName) then
		prefs.firstName = props.WNE_firstName
		prefs.lastName = props.WNE_lastName
	end
end

--- Datei > Plug-in-Extras > Einstellungen...: in der Leiste, sonst als Fenster
function Settings.open()
	if Panel.available() then return Panel.open(true) end
	LrFunctionContext.postAsyncTaskWithContext('WNELightroomPluginSettings', function(context)
		LrDialogs.attachErrorDialogToFunctionContext(context)
		local props = LrBinding.makePropertyTable(context)
		local answer = LrDialogs.presentModalDialog {
			title = 'WNE Lightroom Plugin: Einstellungen',
			contents = LrView.osFactory():column(Settings.rows(LrView.osFactory(), props)),
			actionVerb = 'Sichern',
		}
		if answer == 'ok' then Settings.save(props) end
	end)
end

return Settings
