--[[----------------------------------------------------------------------------
IsoWindow.lua
Fenster „Rauschreduzierung nach ISO“ (Aufruf: IsoDialog.lua, Panel.lua).
Setzt für die ausgewählten Raw-Fotos die Rauschreduzierung nach den
Team-Regeln (iso-regeln.txt aus dem Preset-Paket). Zeigt vorher, was sich
ändert; ein Rückgängig-Schritt.
------------------------------------------------------------------------------]]

local LrApplication = import 'LrApplication'
local LrColor = import 'LrColor'
local LrDialogs = import 'LrDialogs'
local LrFunctionContext = import 'LrFunctionContext'
local LrView = import 'LrView'

local IsoPhotos = require 'IsoPhotos'
local IsoRules = require 'IsoRules'
local Source = require 'Source'

local TITLE = 'Rauschreduzierung nach ISO'
local MAX_ROWS = 300
local GRAY = LrColor(0.55, 0.55, 0.55)

local function icon(name) return _PLUGIN:resourceId('status-' .. name .. '.png') end
local function plural(n, one, many) return n .. ' ' .. (n == 1 and one or many) end

-- Zahl mit Komma, ohne überflüssige Nullen (+0,7 / 0 / -35)
local function num(v)
	v = tonumber(v) or 0
	local s = string.format('%.2f', v):gsub('0+$', ''):gsub('%.$', '')
	if v > 0 then s = '+' .. s end
	return (s:gsub('%.', ','))
end

local function section(f, title, items)
	items.spacing = items.spacing or f:label_spacing()
	items.fill_horizontal = 1
	return f:column {
		spacing = f:label_spacing(),
		fill_horizontal = 1,
		f:static_text { title = title, font = { name = '<system/bold>', size = 13 } },
		f:group_box(items),
	}
end

-- Wert "alt → neu" oder "–", wenn er bleibt
local function change(old, new, default)
	if new == nil then return '–' end
	return (tonumber(old) or default) .. ' → ' .. new
end

-- Spalten der Änderungsliste: Titel, Breite in Pixeln, rechtsbündig.
-- Feste Breiten, weil LrView.share nicht in den Scrollbereich hineinreicht
-- (Kopf und Zeilen liefen sonst auseinander).
local COLUMNS = {
	{ 'Datei', 210 }, { 'ISO', 55, true }, { 'Belichtung', 80, true }, { 'Tiefen', 60, true },
	{ 'Luminanz', 85, true }, { 'Farbe', 85, true },
}
local COL_GAP = 12
local TABLE_WIDTH = 0
for _, col in ipairs(COLUMNS) do TABLE_WIDTH = TABLE_WIDTH + col[2] + COL_GAP end

local function tableRow(f, values, opts)
	local row = { spacing = COL_GAP }
	for i, col in ipairs(COLUMNS) do
		row[#row + 1] = f:static_text {
			title = values[i],
			width = col[2],
			alignment = col[3] and 'right' or 'left',
			font = opts.font,
			text_color = opts.color,
			truncation = 'middle',
		}
	end
	return f:row(row)
end

local function contents(f, list, cameras, c, cfg, origin)
	-- Kopf
	local headIcon, headText
	if c.change > 0 then
		headIcon, headText = 'warn', plural(c.change, 'Foto wird', 'Fotos werden') .. ' angepasst'
	elseif c.same > 0 then
		headIcon, headText = 'ok', (c.same == 1 and 'Das Foto passt' or 'Alle passenden Fotos stimmen') .. ' schon'
	else
		headIcon, headText = 'error', 'Keines der Fotos lässt sich anpassen'
	end
	local sub = { plural(c.total, 'Foto', 'Fotos') .. (c.noSelection and ' im Filmstreifen (nichts ausgewählt)' or ' ausgewählt') }
	if c.change > 0 and c.same > 0 then sub[#sub + 1] = c.same .. ' unverändert' end
	if c.skip > 0 then sub[#sub + 1] = c.skip .. ' übersprungen (' .. c.why .. ')' end

	local items = {
		spacing = f:control_spacing() * 2,
		f:row {
			spacing = f:control_spacing() * 2,
			f:picture { value = _PLUGIN:resourceId('icon.png') },
			f:column {
				spacing = f:label_spacing(),
				fill_horizontal = 1,
				f:static_text { title = 'Rauschreduzierung nach ISO', font = { name = '<system/bold>', size = 17 } },
				f:row {
					spacing = f:label_spacing(),
					f:picture { value = icon(headIcon) },
					f:static_text { title = headText, font = '<system/bold>', fill_horizontal = 1 },
				},
				f:static_text { title = table.concat(sub, '  ·  '), font = '<system/small>', text_color = GRAY, fill_horizontal = 1 },
			},
		},
	}

	-- Kameras mit ihren Regeln
	if #cameras > 0 then
		local box = {}
		for _, cam in ipairs(cameras) do
			box[#box + 1] = f:column {
				spacing = 0,
				f:row {
					spacing = f:label_spacing(),
					f:picture { value = icon(cam.change > 0 and 'warn' or 'ok') },
					f:static_text { title = cam.name, font = '<system/bold>', width = LrView.share 'camName' },
					f:static_text {
						title = plural(cam.count, 'Foto', 'Fotos') .. (cam.change > 0 and ('  ·  ' .. cam.change .. ' anpassen') or (cam.count == 1 and '  ·  passt' or '  ·  passen')),
						fill_horizontal = 1,
					},
				},
				f:static_text { title = cam.rules, font = '<system/small>', text_color = GRAY, fill_horizontal = 1 },
			}
		end
		items[#items + 1] = section(f, plural(#cameras, 'Kamera', 'Kameras'), box)
	end

	-- Änderungen je Foto als Tabelle
	if c.change > 0 then
		local rows = { spacing = f:label_spacing() }
		local shown = 0
		for _, e in ipairs(list) do
			if e.plan.state == 'change' then
				shown = shown + 1
				if shown > MAX_ROWS then break end
				local d = e.info
				rows[#rows + 1] = tableRow(f, {
					d.name, tostring(d.iso or '?'), num(d.exposure), num(d.shadows),
					change(d.lum, e.plan.lum, 0), change(d.color, e.plan.color, 25),
				}, {})
			end
		end
		if c.change > MAX_ROWS then
			rows[#rows + 1] = f:static_text { title = '… und ' .. (c.change - MAX_ROWS) .. ' weitere', text_color = GRAY }
		end
		local header = {}
		for i, col in ipairs(COLUMNS) do header[i] = col[1] end
		local tableBody = f:column(rows)
		local body = c.change > 10
			and f:scrolled_view { width = TABLE_WIDTH + 24, height = 230, horizontal_scroller = false, tableBody }
			or tableBody
		items[#items + 1] = section(f, 'Änderungen', {
			tableRow(f, header, { font = '<system/small/bold>', color = GRAY }),
			f:separator { fill_horizontal = 1 },
			body,
		})
	end

	-- Fuß
	local foot = { 'Regeln: ' .. origin }
	if cfg.keyword then foot[#foot + 1] = 'Stichwort „' .. cfg.keyword .. '“ für angepasste Fotos' end
	if c.change > 0 then foot[#foot + 1] = 'rückgängig mit Bearbeiten > Rückgängig' end
	items[#items + 1] = f:separator { fill_horizontal = 1 }
	items[#items + 1] = f:static_text { title = table.concat(foot, '  ·  '), font = '<system/small>', text_color = GRAY, fill_horizontal = 1 }
	return f:column(items)
end

local IsoWindow = {}

--- onClose: wird am Ende aufgerufen, auch nach Abbrechen (optional)
function IsoWindow.open(onClose)
	LrFunctionContext.postAsyncTaskWithContext(TITLE, function(context)
		if onClose then context:addCleanupHandler(function() onClose() end) end
		LrDialogs.attachErrorDialogToFunctionContext(context)
		local catalog = LrApplication.activeCatalog()
		-- ohne Auswahl liefert Lightroom alle Fotos im Filmstreifen; das Fenster sagt es dann
		local photos = catalog:getTargetPhotos()
		local noSelection = catalog:getTargetPhoto() == nil
		if #photos == 0 then
			LrDialogs.message(TITLE, 'Bitte zuerst Fotos auswählen.', 'info')
			return
		end

		local progress = LrDialogs.showModalProgressDialog {
			title = TITLE, caption = 'Regeln laden …', functionContext = context,
		}
		local text, origin = Source.isoRules(Source.recent())
		if not text then
			progress:done()
			LrDialogs.message(TITLE, 'Im Preset-Paket gibt es noch keine ISO-Regeln. Bitte im Fenster WNE Preset Sync die Presets aktualisieren und das Plugin auf den neuesten Stand bringen.', 'warning')
			return
		end
		local cfg, err = IsoRules.parse(text)
		if not cfg then
			progress:done()
			LrDialogs.message(TITLE, 'Die ISO-Regeln sind fehlerhaft (' .. origin .. '):\n' .. err, 'critical')
			return
		end
		progress:setCaption('Fotos prüfen …')
		local list, cameras, skipped = IsoPhotos.inspect(catalog, photos, cfg.rules,
			function() return progress:isCanceled() end,
			function(i, n) progress:setPortionComplete(i, n) end)
		progress:done()
		if not list then return end

		local c = IsoPhotos.count(list, skipped)
		c.noSelection = noSelection
		local f = LrView.osFactory()
		if c.change == 0 then
			LrDialogs.presentModalDialog {
				title = TITLE,
				contents = contents(f, list, cameras, c, cfg, origin),
				cancelVerb = '< exclude >',
				actionVerb = 'OK',
			}
			return
		end
		local result = LrDialogs.presentModalDialog {
			title = TITLE,
			contents = contents(f, list, cameras, c, cfg, origin),
			actionVerb = plural(c.change, 'Foto', 'Fotos') .. ' anpassen',
		}
		if result ~= 'ok' then return end
		local done = IsoPhotos.apply(catalog, list, cfg)
		if done == 0 then
			LrDialogs.message(TITLE, 'Es wurde nichts angepasst, weil Lightroom gerade mit etwas anderem beschäftigt ist. Bitte gleich noch einmal versuchen.', 'warning')
			return
		end
		LrDialogs.showBezel(plural(done, 'Foto', 'Fotos') .. ' angepasst')
	end)
end

return IsoWindow
