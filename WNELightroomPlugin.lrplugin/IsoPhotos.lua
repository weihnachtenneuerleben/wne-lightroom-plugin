--[[----------------------------------------------------------------------------
IsoPhotos.lua
Rauschreduzierung nach ISO: Fotos aus dem Katalog prüfen und anpassen.
Genutzt vom Fenster (IsoDialog.lua) und von der Leiste (Panel.lua).
------------------------------------------------------------------------------]]

local LrTasks = import 'LrTasks'

local IsoRules = require 'IsoRules'
local Look = require 'Look'

local IsoPhotos = {}

local TITLE = 'Rauschreduzierung nach ISO'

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

--- Fotos prüfen (im Async-Task). Gibt Liste { photo, plan, info } und
--- Kamera-Übersicht zurück; nil, wenn canceled() wahr wird.
--- step(i, n) meldet den Fortschritt. Mit look (Look.parse) steht in e.fresh,
--- ob das Foto unbearbeitet ist und das Preset bekommen kann.
function IsoPhotos.inspect(catalog, photos, rules, canceled, step, look)
	local raw = catalog:batchGetRawMetadata(photos, { 'isoSpeedRating', 'fileFormat', 'path' })
	local fmt = catalog:batchGetFormattedMetadata(photos, { 'cameraMake', 'cameraModel' })
	local list, cameras, order = {}, {}, {}
	for i, photo in ipairs(photos) do
		if canceled and canceled() then return nil end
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
		list[#list + 1] = { photo = photo, plan = p, info = info, fresh = look and Look.plan(look, rules, info, ds) ~= nil }
		if p.state ~= 'skip' then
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
		if step then step(i, #photos) end
		-- Lightroom bedienbar halten
		if i % 25 == 0 then LrTasks.yield() end
	end
	table.sort(order, function(a, b) return a.count > b.count end)
	return list, order
end

--- Zahlen fürs Fenster: { change, same, skip, fresh, total, why }
function IsoPhotos.count(list)
	local c = { change = 0, same = 0, skip = 0, fresh = 0, total = #list }
	local skipped = {}
	for _, e in ipairs(list) do
		c[e.plan.state] = c[e.plan.state] + 1
		if e.fresh then c.fresh = c.fresh + 1 end
		if e.plan.state == 'skip' then skipped[e.plan.reason] = (skipped[e.plan.reason] or 0) + 1 end
	end
	local why = {}
	for reason, n in pairs(skipped) do why[#why + 1] = n .. ' ' .. reason end
	table.sort(why)
	c.why = table.concat(why, ', ')
	return c
end

--- Geprüfte Fotos anpassen, ein Rückgängig-Schritt. Gibt die Anzahl zurück.
function IsoPhotos.apply(catalog, list, cfg)
	local n = 0
	catalog:withWriteAccessDo(TITLE, function()
		local keyword = cfg.keyword and catalog:createKeyword(cfg.keyword, {}, false, nil, true)
		for _, e in ipairs(list) do
			if e.plan.state == 'change' then
				local settings = {}
				if e.plan.lum then settings.LuminanceSmoothing = e.plan.lum end
				if e.plan.color then settings.ColorNoiseReduction = e.plan.color end
				e.photo:applyDevelopSettings(settings, TITLE)
				if keyword then e.photo:addKeyword(keyword) end
				n = n + 1
			end
		end
	end, { timeout = 300 })
	return n
end

--- Preset und Rauschreduzierung zusammen auf die unbearbeiteten Fotos anwenden,
--- ein Rückgängig-Schritt. list: frisch geprüft, mit look. Gibt die Anzahl zurück.
function IsoPhotos.applyLook(catalog, list, cfg, look)
	local n = 0
	catalog:withWriteAccessDo('WNE ' .. Look.NAME .. ' + Rauschreduzierung', function()
		local keyword = cfg.keyword and catalog:createKeyword(cfg.keyword, {}, false, nil, true)
		for _, e in ipairs(list) do
			if e.fresh then
				local settings, noise = Look.plan(look, cfg.rules, e.info, {})
				e.photo:applyDevelopSettings(settings, 'WNE ' .. Look.NAME .. ' + Rauschreduzierung')
				if keyword and noise then e.photo:addKeyword(keyword) end
				n = n + 1
			end
		end
	end, { timeout = 300 })
	return n
end

return IsoPhotos
