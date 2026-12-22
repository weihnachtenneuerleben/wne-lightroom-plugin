--[[----------------------------------------------------------------------------
Panel.lua
Schwebende Leiste (Prototyp): bleibt offen, während man in Lightroom arbeitet.
Zeigt, wie viele der ausgewählten Fotos Rauschreduzierung brauchen, passt sie
auf Knopfdruck an und zeigt den Stand der Presets.
Anders als das Fenster fasst sie nie den ganzen Filmstreifen an: ohne Auswahl
ist nichts zu tun.
------------------------------------------------------------------------------]]

local LrApplication = import 'LrApplication'
local LrBinding = import 'LrBinding'
local LrColor = import 'LrColor'
local LrDialogs = import 'LrDialogs'
local LrFunctionContext = import 'LrFunctionContext'
local LrPrefs = import 'LrPrefs'
local LrTasks = import 'LrTasks'
local LrView = import 'LrView'

local IsoPhotos = require 'IsoPhotos'
local IsoRules = require 'IsoRules'
local PresetLogic = require 'PresetLogic'
local Report = require 'Report'
local Source = require 'Source'
local Sync = require 'Sync'

local Panel = {}

local GRAY = LrColor(0.55, 0.55, 0.55)
local WIDTH = 320
local MARGIN = 14 -- schwebende Fenster haben von sich aus keinen Rand
local WAIT = 0.3 -- Sekunden Ruhe nach dem letzten Auswahlwechsel

local window -- offenes Fenster ({ toFront, close }), sonst nil

local function icon(name) return _PLUGIN:resourceId('status-' .. name .. '.png') end

function Panel.open()
	if window then
		window.toFront()
		return
	end
	LrFunctionContext.postAsyncTaskWithContext('WNEPresetSyncPanel', function(context)
		LrDialogs.attachErrorDialogToFunctionContext(context)
		context:addCleanupHandler(function() window = nil end)
		local catalog = LrApplication.activeCatalog()
		local props = LrBinding.makePropertyTable(context)
		local closed, cfg, turn = false, nil, 0

		local function showSelection(ic, head, sub, count)
			props.isoIcon, props.isoText, props.isoSub = icon(ic), head, sub
			props.change = count or 0
		end

		-- ausgewählte Fotos; ohne Auswahl leer statt ganzer Filmstreifen
		local function selected()
			return catalog:getTargetPhoto() and catalog:getTargetPhotos() or {}
		end

		-- Auswahl prüfen; bricht ab, sobald eine neuere Prüfung läuft
		local function refresh(wait)
			turn = turn + 1
			local mine = turn
			local function outdated() return closed or mine ~= turn end
			LrTasks.startAsyncTask(function()
				if wait then LrTasks.sleep(WAIT) end
				if outdated() or not cfg then return end
				local photos = selected()
				if #photos > 100 then showSelection('wait', 'Prüfe ' .. #photos .. ' Fotos …', '') end
				local list, _, skipped = IsoPhotos.inspect(catalog, photos, cfg.rules, outdated)
				if not list or outdated() then return end
				local c = IsoPhotos.count(list, skipped)
				local ic, head, sub = Report.selection(c)
				showSelection(ic, head, sub, c.change)
			end)
		end

		-- Regeln und Stand der Presets laden (im Async-Task)
		local function load()
			local pkg = Source.recent()
			local text = Source.isoRules(pkg)
			local err
			cfg, err = IsoRules.parse(text)
			if not cfg then showSelection('error', 'ISO-Regeln fehlen oder sind fehlerhaft', tostring(err)) end
			if pkg then
				local prefs = LrPrefs.prefsForPlugin()
				local out = Sync.run(false, PresetLogic.fileName(prefs.firstName, prefs.lastName), pkg)
				local ic, line = Report.presets(out, not PresetLogic.nameComplete(prefs.firstName, prefs.lastName))
				props.presetIcon, props.presetText = icon(ic), line
			else
				props.presetIcon, props.presetText = icon('error'), 'Kein Preset-Paket'
			end
		end

		-- frisch prüfen (Belichtung und Tiefen können sich geändert haben), dann anpassen
		local function apply()
			LrFunctionContext.postAsyncTaskWithContext('WNEPresetSyncPanelApply', function(ctx)
				LrDialogs.attachErrorDialogToFunctionContext(ctx)
				if props.busy or not cfg then return end
				props.busy = true
				ctx:addCleanupHandler(function() props.busy = false end)
				local list, _, skipped = IsoPhotos.inspect(catalog, selected(), cfg.rules, function() return closed end)
				if not list then return end
				if IsoPhotos.count(list, skipped).change > 0 then
					local n = IsoPhotos.apply(catalog, list, cfg)
					LrDialogs.showBezel(n == 0 and 'Nichts angepasst, Lightroom ist beschäftigt'
						or n == 1 and '1 Foto angepasst' or n .. ' Fotos angepasst')
				end
				refresh()
			end)
		end

		props.busy = false
		showSelection('wait', 'Lade Regeln …', '')
		props.presetIcon, props.presetText = icon('wait'), 'Prüfe Presets …'

		local f = LrView.osFactory()
		local contents = f:column {
			bind_to_object = props,
			margin = MARGIN,
			spacing = f:control_spacing(),
			f:row {
				spacing = f:label_spacing(),
				width = WIDTH,
				f:picture { value = LrView.bind 'isoIcon' },
				f:static_text { title = LrView.bind 'isoText', font = '<system/bold>', fill_horizontal = 1 },
			},
			f:static_text {
				title = LrView.bind 'isoSub', tooltip = LrView.bind 'isoSub',
				font = '<system/small>', text_color = GRAY,
				width = WIDTH, truncation = 'tail',
			},
			f:row {
				fill_horizontal = 1,
				f:push_button {
					title = 'Vorschau …',
					tooltip = 'Zeigt vorher je Foto, was sich ändert',
					enabled = LrView.bind { keys = { 'busy', 'change' }, operation = function(_, v) return not v.busy and (v.change or 0) > 0 end },
					action = function() require('IsoWindow').open(function() refresh() end) end,
				},
				f:spacer { fill_horizontal = 1 },
				f:push_button {
					title = 'Anpassen',
					tooltip = 'Passt die ausgewählten Fotos an, rückgängig in einem Schritt',
					enabled = LrView.bind { keys = { 'busy', 'change' }, operation = function(_, v) return not v.busy and (v.change or 0) > 0 end },
					action = apply,
				},
			},
			f:separator { fill_horizontal = 1 },
			f:row {
				spacing = f:label_spacing(),
				fill_horizontal = 1,
				f:picture { value = LrView.bind 'presetIcon' },
				f:static_text { title = LrView.bind 'presetText', fill_horizontal = 1 },
				f:push_button {
					title = 'Presets …',
					size = 'small',
					action = function()
						require('SyncWindow').open(function()
							if closed then return end
							load()
							refresh()
						end)
					end,
				},
			},
		}

		LrTasks.startAsyncTask(function()
			load()
			refresh()
		end)

		-- blockTask hält context und damit props am Leben, solange die Leiste offen ist
		LrDialogs.presentFloatingDialog(_PLUGIN, {
			title = 'WNE',
			contents = contents,
			blockTask = true,
			-- neuer Name bei geändertem Aufbau: Lightroom merkt sich auch die Größe
			save_frame = 'WNEPresetSyncPanel2',
			onShow = function(w) window = w end,
			windowWillClose = function() closed = true window = nil end,
			selectionChangeObserver = function() refresh(true) end,
			sourceChangeObserver = function() refresh(true) end,
		})
	end)
end

return Panel
