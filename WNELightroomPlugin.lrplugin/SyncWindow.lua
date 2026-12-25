--[[----------------------------------------------------------------------------
SyncWindow.lua
Fenster „Presets synchronisieren“ (Aufruf: MainDialog.lua, Start.lua).
Ist alles aktuell, reicht eine Zeile; die einzelnen Presets und das Namensfeld
erscheinen nur, wenn dort etwas zu tun ist.
------------------------------------------------------------------------------]]

local LrBinding = import 'LrBinding'
local LrColor = import 'LrColor'
local LrDialogs = import 'LrDialogs'
local LrFileUtils = import 'LrFileUtils'
local LrFunctionContext = import 'LrFunctionContext'
local LrHttp = import 'LrHttp'
local LrPathUtils = import 'LrPathUtils'
local LrPrefs = import 'LrPrefs'
local LrTasks = import 'LrTasks'
local LrView = import 'LrView'

local PresetLogic = require 'PresetLogic'
local Report = require 'Report'
local Source = require 'Source'
local Sync = require 'Sync'
local Update = require 'Update'
local ExifTool = require 'ExifTool'

local HOME = 'https://weihnachten-neu-erleben.de/'
local GRAY = LrColor(0.55, 0.55, 0.55)
local KIND = { develop = 'Entwicklungs-Presets', export = 'Export-Presets', filter = 'Filter-Presets' }

local function icon(name)
	return _PLUGIN:resourceId('status-' .. name .. '.png')
end

-- Version des Plugins aus Info.lua, z. B. "0.3.0"
local function pluginVersion()
	local text = LrFileUtils.readFile(LrPathUtils.child(_PLUGIN.path, 'Info.lua'))
	return PresetLogic.versionOfInfo(text) or '?'
end

local nameComplete = PresetLogic.nameComplete

local function notBusy()
	return LrView.bind { key = 'busy', transform = function(v) return not v end }
end

-- Installieren nur, wenn nichts läuft, beide Pflichtfelder gefüllt sind und es etwas zu tun gibt
local function canInstall()
	return LrView.bind {
		keys = { 'busy', 'firstName', 'lastName', 'pending' },
		operation = function(_, values)
			return not values.busy and (values.pending or 0) > 0
				and nameComplete(values.firstName, values.lastName)
		end,
	}
end

-- Überschrift über einem Kasten, wie bei Capture Time Sync
local function section(f, title, box)
	box.fill_horizontal = 1
	box.spacing = box.spacing or f:control_spacing()
	return f:column {
		spacing = f:label_spacing(),
		fill_horizontal = 1,
		f:static_text { title = title, font = { name = '<system/bold>', size = 13 } },
		f:group_box(box),
	}
end

-- Zeile mit Symbol, Name und Zustand. Die Zusatzzeile (Pfad, Fehler) kommt
-- nur hinein, wenn sie beim Öffnen etwas enthält: Lightroom behält den Platz
-- ausgeblendeter Elemente, das gab Lücken zwischen den Zeilen. Den Zusatz
-- zeigt außerdem immer der Tooltip über dem Zustand.
local function statusRow(f, key, label, withDetail)
	local row = f:row {
		spacing = f:label_spacing(),
		f:picture { value = LrView.bind(key .. 'Icon') },
		f:static_text { title = label, width = LrView.share 'labelCol' },
		f:static_text {
			title = LrView.bind(key .. 'Text'),
			tooltip = LrView.bind(key .. 'Detail'),
			fill_horizontal = 1,
		},
	}
	if not withDetail then return row end
	return f:column {
		spacing = 2,
		fill_horizontal = 1,
		row,
		f:static_text {
			title = LrView.bind(key .. 'Detail'),
			font = '<system/small>',
			text_color = GRAY,
			fill_horizontal = 1,
		},
	}
end

local SyncWindow = {}

--- onClose: wird nach dem Schließen aufgerufen (optional)
function SyncWindow.open(onClose)
	LrFunctionContext.postAsyncTaskWithContext('WNELightroomPlugin', function(context)
		LrDialogs.attachErrorDialogToFunctionContext(context)
		local props = LrBinding.makePropertyTable(context)

		-- Paket holen (GitHub, sonst zwischengespeichert, sonst mitgeliefert)
		local progress = LrDialogs.showModalProgressDialog {
			title = 'WNE Lightroom Plugin',
			caption = 'Hole die aktuellen Presets von GitHub ...',
			functionContext = context,
		}
		local pkg, why = Source.load()
		-- neue Plugin-Version? Schon jetzt, weil Lightroom ausgeblendete Zeilen
		-- trotzdem anzeigt bzw. ihren Platz behält: die Hinweiszeile kommt nur
		-- ins Fenster, wenn es ein Update gibt (meist aus dem 6-Stunden-Speicher)
		local plugin = Update.check(false)
		progress:done()
		if not pkg then
			LrDialogs.message('WNE Lightroom Plugin', 'Kein Preset-Paket gefunden: ' .. tostring(why), 'critical')
			return
		end
		local items = pkg.items

		-- Name für den Dateinamen: einmal eingeben, das Plugin merkt ihn sich
		local prefs = LrPrefs.prefsForPlugin()
		props.firstName = prefs.firstName or ''
		props.lastName = prefs.lastName or ''

		local function currentName()
			return PresetLogic.fileName(props.firstName, props.lastName)
		end

		local function nameMissing()
			return not nameComplete(props.firstName, props.lastName)
		end

		-- Ergebnis von Sync.run ins Fenster übertragen
		local last
		local function show(out, applied)
			last = out
			local missing = nameMissing()
			local hi, ht, hs = Report.headline(out, applied, missing)
			props.headIcon, props.headText, props.headSub = icon(hi), ht, hs
			for i, r in ipairs(out.results) do
				local ic, text, detail = Report.row(r, missing)
				props['p' .. i .. 'Icon'] = icon(ic)
				props['p' .. i .. 'Text'] = text
				props['p' .. i .. 'Detail'] = detail
			end
			props.sourceText = Report.source(pkg)
			props.pending = applied and 0 or Report.pending(out)
		end

		local function updatePlugin()
			if Update.canInstallHere() then
				LrTasks.startAsyncTask(function()
					if Update.install(plugin.tag) then
						props.pluginUpdate = 'Version ' .. plugin.newer .. ' installiert – bitte Lightroom neu starten.'
						props.pluginInstalled = true
					end
				end)
			else
				LrHttp.openUrlInBrowser(Update.page(plugin.tag))
			end
		end

		-- reload: Paket neu von GitHub holen (Schaltfläche „Erneut prüfen“)
		local function check(reload)
			props.busy = true
			if reload then
				-- das Fenster hat seine Zeilen schon; ein neu gefundenes Update meldet ein Dialog
				local fresh = Update.check(true)
				if fresh.newer and not plugin.newer then
					props.busy = false
					LrDialogs.message('Neue Plugin-Version ' .. fresh.newer .. ' verfügbar',
						'Fenster schließen und neu öffnen, dann „Update installieren“. Oder im Zusatzmodul-Manager unter „Updates“.', 'info')
					props.busy = true
				end
				local fresh = Source.load()
				if fresh and PresetLogic.sameItems(fresh.items, items) then
					pkg = fresh
				elseif fresh then
					props.busy = false
					LrDialogs.message('WNE Lightroom Plugin', 'Das Paket auf GitHub enthält jetzt andere Presets. Bitte das Fenster schließen und neu öffnen.', 'info')
					return
				end
			end
			show(Sync.run(false, currentName(), pkg), false)
			props.busy = false
		end

		local function install()
			if nameMissing() then
				LrDialogs.message('WNE Lightroom Plugin', 'Vorname und Nachname sind Pflichtfelder. Der Name steht in jedem exportierten Dateinamen.', 'warning')
				return
			end
			prefs.firstName = props.firstName
			prefs.lastName = props.lastName
			check()
			if props.pending == 0 then
				LrDialogs.message('WNE Lightroom Plugin', 'Alles ist aktuell, es gibt nichts zu installieren.', 'info')
				return
			end
			local answer = LrDialogs.confirm('WNE-Presets installieren?',
				string.format('%d Preset(s) werden in die Unterordner „WNE“ gelegt. Vorhandene WNE-Presets mit anderem Inhalt und WNE-Presets an anderer Stelle (z. B. vom Vorjahr) werden vorher gesichert, damit nichts doppelt erscheint. Eigene Presets bleiben unberührt.', props.pending),
				'Installieren', 'Abbrechen')
			if answer ~= 'ok' then return end
			props.busy = true
			local out = Sync.run(true, currentName(), pkg)
			show(out, true)
			props.busy = false
			-- Fehler ausführlich melden; nicht jede Zeile hat Platz für den Zusatz
			local lines = Report.problems(out)
			if #lines > 0 then
				LrDialogs.message('Nicht alles wurde installiert', table.concat(lines, '\n'), 'warning')
			end
		end

		props.pending = 0
		props.pluginUpdate = plugin.newer and ('Neue Plugin-Version ' .. plugin.newer .. ' verfügbar (installiert: ' .. plugin.installed .. ')') or ''
		props.pluginInstalled = false
		props.sourceText = Report.source(pkg)
		-- erste Prüfung vor dem Aufbau (nur lokale Dateien, schnell), damit
		-- feststeht, welche Zeilen eine Zusatzzeile brauchen
		local first = Sync.run(false, currentName(), pkg)
		show(first, false)
		props.busy = false

		-- Name geändert: kurz warten, bis fertig getippt ist, dann neu prüfen
		local typing = 0
		local function nameChanged()
			typing = typing + 1
			local mine = typing
			LrTasks.startAsyncTask(function()
				LrTasks.sleep(0.7)
				if mine == typing and not props.busy then check() end
			end)
		end
		props:addObserver('firstName', nameChanged)
		props:addObserver('lastName', nameChanged)

		local f = LrView.osFactory()

		-- was beim Öffnen gilt, entscheidet über den Aufbau (Lightroom behält den
		-- Platz ausgeblendeter Elemente, deshalb kein Auf- und Zuklappen)
		local compact = Report.allCurrent(first, nameMissing())
		local askName = nameMissing()

		-- Presets nach Art gruppiert, in der Reihenfolge des Pakets
		local presetBox = { spacing = f:label_spacing() }
		local lastKind
		for i, item in ipairs(items) do
			if item.kind ~= lastKind then
				if lastKind then presetBox[#presetBox + 1] = f:spacer { height = 6 } end
				presetBox[#presetBox + 1] = f:static_text {
					title = KIND[item.kind] or item.kind,
					font = '<system/small/bold>',
					text_color = GRAY,
				}
				lastKind = item.kind
			end
			presetBox[#presetBox + 1] = statusRow(f, 'p' .. i, item.name, props['p' .. i .. 'Detail'] ~= '')
		end

		local layout = {
			bind_to_object = props,
			spacing = f:control_spacing(),
			fill_horizontal = 1,
			width = 640,

			-- Kopf: Icon, Titel, Ergebnis auf einen Blick
			f:row {
				spacing = f:control_spacing() * 2,
				f:picture { value = _PLUGIN:resourceId('icon.png') },
				f:column {
					spacing = f:label_spacing(),
					fill_horizontal = 1,
					f:static_text { title = 'WNE Lightroom Plugin', font = { name = '<system/bold>', size = 17 } },
					f:row {
						spacing = f:label_spacing(),
						f:picture { value = LrView.bind 'headIcon' },
						f:static_text { title = LrView.bind 'headText', font = '<system/bold>', fill_horizontal = 1 },
					},
					f:static_text { title = LrView.bind 'headSub', font = '<system/small>', text_color = GRAY, fill_horizontal = 1 },
				},
			},

			-- Aktionen: Hauptaktion rechts
			f:row {
				fill_horizontal = 1,
				f:push_button {
					title = 'Erneut prüfen',
					enabled = notBusy(),
					action = function() LrTasks.startAsyncTask(function() check(true) end) end,
				},
				f:push_button {
					title = 'Details',
					action = function() LrDialogs.message('Stand der Presets', Report.details(last, nameMissing()), 'info') end,
				},
				f:spacer { fill_horizontal = 1 },
				f:push_button {
					title = 'Installieren / aktualisieren',
					enabled = canInstall(),
					action = function() LrTasks.startAsyncTask(install) end,
				},
			},
			f:separator { fill_horizontal = 1 },

			-- Fuß: Link zum Verein, Paket und Version
			f:row {
				fill_horizontal = 1,
				f:push_button {
					title = 'weihnachten-neu-erleben.de',
					size = 'small',
					action = function() LrHttp.openUrlInBrowser(HOME) end,
				},
				f:spacer { fill_horizontal = 1 },
				f:static_text {
					title = LrView.bind {
						key = 'sourceText',
						transform = function(v) return tostring(v) .. '   ·   Plugin ' .. pluginVersion() end,
					},
					font = '<system/small>',
					text_color = GRAY,
				},
			},
		}

		-- nur bei Bedarf, zwischen Kopf und Aktionen
		local extra = {}
		if askName then
			extra[#extra + 1] = section(f, 'Dein Name', {
				f:row {
					spacing = f:label_spacing(),
					f:static_text { title = 'Vorname*' },
					f:edit_field { value = LrView.bind 'firstName', width_in_chars = 14, immediate = true },
					f:spacer { width = 10 },
					f:static_text { title = 'Nachname*' },
					f:edit_field { value = LrView.bind 'lastName', width_in_chars = 14, immediate = true },
				},
				f:static_text {
					title = LrView.bind {
						keys = { 'firstName', 'lastName' },
						operation = function(_, values)
							if not nameComplete(values.firstName, values.lastName) then
								return '* Pflichtfelder. Der Name kommt in jeden exportierten Dateinamen.'
							end
							return 'Dateiname beim Export: 20271210-193015-'
								.. PresetLogic.fileName(values.firstName, values.lastName) .. '-IMG_0001.jpg'
						end,
					},
					font = '<system/small>',
					text_color = GRAY,
					fill_horizontal = 1,
				},
			})
		else
			extra[#extra + 1] = f:static_text {
				title = 'Name in den Export-Dateien: ' .. currentName() .. '  ·  ändern im Zusatzmodul-Manager',
				font = '<system/small>',
				text_color = GRAY,
				fill_horizontal = 1,
			}
		end
		if not compact then extra[#extra + 1] = section(f, 'Presets', presetBox) end
		if not ExifTool.available() then
			extra[#extra + 1] = f:row {
				spacing = f:label_spacing(),
				f:picture { value = icon('error') },
				f:static_text { title = 'Datumsstichwort nicht verfügbar, bitte das Plugin neu installieren', fill_horizontal = 1 },
			}
		end
		for i, view in ipairs(extra) do table.insert(layout, 1 + i, view) end

		-- Hinweis auf neue Plugin-Version, nur wenn es eine gibt (unter dem Kopf)
		if plugin.newer then
			table.insert(layout, 2,
				f:row {
					spacing = f:label_spacing(),
					fill_horizontal = 1,
					f:picture { value = icon('warn') },
					f:column {
						spacing = 2,
						fill_horizontal = 1,
						f:static_text { title = LrView.bind 'pluginUpdate', font = '<system/bold>', fill_horizontal = 1 },
						f:static_text {
							title = Update.canInstallHere()
								and 'Ein Klick lädt und installiert sie. Danach Lightroom neu starten.'
								or 'Zip laden, entpacken, den alten Ordner WNELightroomPlugin.lrplugin damit ersetzen und Lightroom neu starten.',
							font = '<system/small>',
							text_color = GRAY,
							fill_horizontal = 1,
						},
					},
					f:push_button {
						title = Update.canInstallHere() and 'Update installieren' or 'Herunterladen',
						enabled = LrView.bind { keys = { 'busy', 'pluginInstalled' }, operation = function(_, v) return not v.busy and not v.pluginInstalled end },
						action = updatePlugin,
					},
				}
			)
		end
		local contents = f:column(layout)

		LrDialogs.presentModalDialog {
			title = 'WNE Lightroom Plugin',
			contents = contents,
			actionVerb = 'Schließen',
			cancelVerb = '< exclude >',
		}
		-- auch ohne Installieren merken, z. B. wenn die Presets schon stimmen
		if not nameMissing() then
			prefs.firstName = props.firstName
			prefs.lastName = props.lastName
		end
		if onClose then onClose() end
	end)
end

return SyncWindow
