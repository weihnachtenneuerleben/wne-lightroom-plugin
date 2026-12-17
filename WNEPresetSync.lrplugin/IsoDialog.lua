--[[----------------------------------------------------------------------------
IsoDialog.lua
Datei > Plug-in-Extras > Rauschreduzierung nach ISO...
Setzt für die ausgewählten Raw-Fotos die Rauschreduzierung nach den
Team-Regeln (iso-regeln.txt aus dem Preset-Paket). Zeigt vorher, was sich
ändert; ein Rückgängig-Schritt.
Danach liegen die angepassten Fotos in der Sammlung „WNE · Rauschreduzierung
angepasst“ (wird geöffnet), Fotos ohne ISO oder ohne Regel in „WNE ·
Rauschreduzierung übersprungen“. Beide zeigen nur den letzten Lauf.
------------------------------------------------------------------------------]]

local LrApplication = import 'LrApplication'
local LrColor = import 'LrColor'
local LrDialogs = import 'LrDialogs'
local LrFunctionContext = import 'LrFunctionContext'
local LrView = import 'LrView'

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

-- Kameraname ohne doppelten Hersteller: "NIKON Z6_3" statt "Nikon / NIKON Z6_3"
local function cameraName(make, model)
	make, model = make or '', model or ''
	local first = IsoRules.norm(make):match('^(%S+)') or ''
	if model ~= '' and first ~= '' and IsoRules.norm(model):sub(1, #first) == first then return model end
	if make == '' then return model ~= '' and model or 'Unbekannte Kamera' end
	return make .. ' ' .. model
end

-- welche Regeln greifen, z. B. Luminanz: Nikon Z6_3 (Modell) · Farbe: unverändert
local function rulesText(used)
	local parts = {}
	for _, a in ipairs(IsoRules.ARTS) do
		local u = used[a.key]
		parts[#parts + 1] = a.name .. ': ' .. (u and (u.rule.name .. (u.how == 'Standard' and '' or ' (' .. u.how .. ')')) or 'unverändert')
	end
	return table.concat(parts, '  ·  ')
end

-- Fotos prüfen; gibt Liste { photo, plan } und Kamera-Übersicht zurück
local function inspect(catalog, photos, rules, progress)
	local raw = catalog:batchGetRawMetadata(photos, { 'isoSpeedRating', 'fileFormat', 'path' })
	local fmt = catalog:batchGetFormattedMetadata(photos, { 'cameraMake', 'cameraModel' })
	local list, cameras, order, skipped = {}, {}, {}, {}
	for i, photo in ipairs(photos) do
		if progress:isCanceled() then return nil end
		local r, f = raw[photo] or {}, fmt[photo] or {}
		local ds = photo:getDevelopSettings() or {}
		local info = {
			fileFormat = r.fileFormat, path = r.path, iso = r.isoSpeedRating,
			make = f.cameraMake, model = f.cameraModel,
			lum = ds.LuminanceSmoothing, color = ds.ColorNoiseReduction,
			exposure = ds.Exposure2012, shadows = ds.Shadows2012,
		}
		info.name = type(r.path) == 'string' and (r.path:match('([^/\\]+)$') or r.path) or '?'
		if photo:getRawMetadata('isVirtualCopy') then
			info.name = info.name .. ' (' .. (photo:getFormattedMetadata('copyName') or 'Kopie') .. ')'
		end
		local p = IsoRules.plan(rules, info)
		list[#list + 1] = { photo = photo, plan = p, info = info }
		if p.state == 'skip' then
			skipped[p.reason] = (skipped[p.reason] or 0) + 1
		else
			local key = cameraName(f.cameraMake, f.cameraModel)
			local c = cameras[key]
			if not c then
				c = { name = key, rules = rulesText(p.used), count = 0, change = 0 }
				cameras[key] = c
				order[#order + 1] = c
			end
			c.count = c.count + 1
			if p.state == 'change' then c.change = c.change + 1 end
		end
		progress:setPortionComplete(i, #photos)
	end
	table.sort(order, function(a, b) return a.count > b.count end)
	return list, order, skipped
end

-- Zahlen fürs Fenster
local function count(list, skipped)
	local c = { change = 0, same = 0, skip = 0, total = #list }
	for _, e in ipairs(list) do c[e.plan.state] = c[e.plan.state] + 1 end
	local why = {}
	for reason, n in pairs(skipped) do why[#why + 1] = n .. ' ' .. reason end
	table.sort(why)
	c.why = table.concat(why, ', ')
	return c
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
	local sub = { plural(c.total, 'Foto', 'Fotos') .. ' ausgewählt' }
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
	if c.change > 0 then
		foot[#foot + 1] = 'danach in der Sammlung „' .. IsoRules.COLLECTIONS.changed .. '“'
		foot[#foot + 1] = 'rückgängig mit Bearbeiten > Rückgängig'
	end
	items[#items + 1] = f:separator { fill_horizontal = 1 }
	items[#items + 1] = f:static_text { title = table.concat(foot, '  ·  '), font = '<system/small>', text_color = GRAY, fill_horizontal = 1 }
	return f:column(items)
end

local function photosOf(entries)
	local photos = {}
	for i, e in ipairs(entries) do photos[i] = e.photo end
	return photos
end

-- Sammlung leeren und mit den Fotos dieses Laufs füllen (nur in withWriteAccessDo)
local function fillCollection(catalog, name, photos)
	local col = catalog:createCollection(name, nil, true)
	if not col then return nil end
	col:removeAllPhotos()
	if #photos > 0 then col:addPhotos(photos) end
	return col
end

-- Fotos anpassen und beide Sammlungen neu füllen, alles in einem
-- Rückgängig-Schritt. Gibt Anzahl angepasster Fotos und die Sammlungen zurück.
local function apply(catalog, cfg, changed, skipped)
	local n, cols = 0, {}
	catalog:withWriteAccessDo(TITLE, function()
		local keyword = #changed > 0 and cfg.keyword and catalog:createKeyword(cfg.keyword, {}, false, nil, true)
		for _, e in ipairs(changed) do
			local settings = {}
			if e.plan.lum then settings.LuminanceSmoothing = e.plan.lum end
			if e.plan.color then settings.ColorNoiseReduction = e.plan.color end
			e.photo:applyDevelopSettings(settings, TITLE)
			if keyword then e.photo:addKeyword(keyword) end
			n = n + 1
		end
		cols.changed = fillCollection(catalog, IsoRules.COLLECTIONS.changed, photosOf(changed))
		cols.skipped = fillCollection(catalog, IsoRules.COLLECTIONS.skipped, photosOf(skipped))
	end, { timeout = 300 })
	return n, cols
end

-- Sammlung in der Bibliothek öffnen; ohne Erfolg bleibt die Ansicht, wie sie ist
local function openCollection(catalog, col)
	if col then pcall(catalog.setActiveSources, catalog, { col }) end
end

LrFunctionContext.postAsyncTaskWithContext(TITLE, function(context)
	LrDialogs.attachErrorDialogToFunctionContext(context)
	local catalog = LrApplication.activeCatalog()
	local photos = catalog:getTargetPhotos()
	if #photos == 0 then
		LrDialogs.message(TITLE, 'Bitte zuerst Fotos auswählen.', 'info')
		return
	end

	local progress = LrDialogs.showModalProgressDialog {
		title = TITLE, caption = 'Regeln laden …', functionContext = context,
	}
	local text, origin = Source.isoRules(Source.load())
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
	local list, cameras, skipped = inspect(catalog, photos, cfg.rules, progress)
	progress:done()
	if not list then return end

	local c = count(list, skipped)
	local changed, toCollect = IsoRules.sortForCollections(list)
	local f = LrView.osFactory()
	if c.change == 0 then
		local result = LrDialogs.presentModalDialog {
			title = TITLE,
			contents = contents(f, list, cameras, c, cfg, origin),
			cancelVerb = '< exclude >',
			actionVerb = 'OK',
			otherVerb = #toCollect > 0 and 'Übersprungene zeigen' or nil,
		}
		if result == 'other' then
			local _, cols = apply(catalog, cfg, {}, toCollect)
			openCollection(catalog, cols.skipped)
		end
		return
	end
	local result = LrDialogs.presentModalDialog {
		title = TITLE,
		contents = contents(f, list, cameras, c, cfg, origin),
		actionVerb = plural(c.change, 'Foto', 'Fotos') .. ' anpassen',
	}
	if result ~= 'ok' then return end
	local done, cols = apply(catalog, cfg, changed, toCollect)
	openCollection(catalog, cols.changed)
	local msg = plural(done, 'Foto', 'Fotos') .. ' angepasst'
	if #toCollect > 0 then msg = msg .. ', ' .. #toCollect .. ' in „übersprungen“' end
	LrDialogs.showBezel(msg)
end)
