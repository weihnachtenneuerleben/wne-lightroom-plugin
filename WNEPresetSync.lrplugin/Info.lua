--[[----------------------------------------------------------------------------
WNE Preset Sync - Lightroom Classic plug-in
Holt die Presets des Fototeams von "Weihnachten neu erleben" von GitHub,
legt sie an die richtigen Stellen und zeigt den Stand.
https://github.com/weihnachtenneuerleben/wne-lightroom-preset-sync
Lizenz: MIT
------------------------------------------------------------------------------]]

return {
	LrSdkVersion = 10.0,
	LrSdkMinimumVersion = 6.0,

	LrToolkitIdentifier = 'com.github.weihnachtenneuerleben.wnepresetsync',
	LrPluginName = 'WNE Preset Sync',
	LrPluginInfoProvider = 'PluginInfo.lua',
	LrPluginInfoUrl = 'https://github.com/weihnachtenneuerleben/wne-lightroom-preset-sync',

	-- Prüfung beim Start von Lightroom (still, siehe Start.lua)
	LrInitPlugin = 'Init.lua',
	LrForceInitPlugin = true,

	-- Hauptfenster und Rauschreduzierung nach ISO
	LrLibraryMenuItems = {
		{ title = 'Presets synchronisieren...', file = 'MainDialog.lua' },
		{ title = 'Rauschreduzierung nach ISO...', file = 'IsoDialog.lua' },
		{ title = 'Leiste einblenden', file = 'PanelMenu.lua' },
	},
	LrExportMenuItems = {
		{ title = 'Presets synchronisieren...', file = 'MainDialog.lua' },
		{ title = 'Rauschreduzierung nach ISO...', file = 'IsoDialog.lua' },
		{ title = 'Leiste einblenden', file = 'PanelMenu.lua' },
	},

	-- Nachbearbeitungsaktion im Export-Dialog: Datumsstichwort
	LrExportFilterProvider = {
		{ title = 'WNE Datumsstichwort', file = 'DateKeywordFilter.lua', id = 'datumsstichwort' },
	},

	VERSION = { major = 0, minor = 12, revision = 3, build = 0 },
}
