--[[----------------------------------------------------------------------------
IsoRules.lua
Rauschreduzierung nach ISO.
Reine Funktionen ohne Lightroom-Abhängigkeit (testbar mit lua).

Regeln kommen als Datei iso-regeln.txt mit dem Preset-Paket. Eine Zeile je
Kamera und Art (Luminanz oder Farbe), Felder mit | getrennt:

  Kamera | Art | ISO von-bis | Wert von-bis | je +1 EV | je +10 Tiefen | höchstens | nur bei Standard
  Standard   | Luminanz | 1600-16000 | 0-30 | +10 | +10% | 50 | ja
  Nikon Z6_3 | Farbe    | 1600-6400  | 0-50 | +10 | +10  | 50 | nein
  Stichwort  | auto-iso-update

Kamera: "Standard", ein Hersteller (z. B. "Olympus") oder ein Modell
(z. B. "Nikon Z6_3"); Groß/klein egal. Für jede Art gilt die genaueste Zeile:
Modell vor Hersteller vor Standard. Ohne passende Zeile bleibt der Wert.
je +10 Tiefen: "+10%" erhöht um Prozent, "+10" um Punkte.
nur bei Standard: ja = nur ändern, solange der Wert noch auf dem
Lightroom-Standard steht (Luminanz 0, Farbe 25).
------------------------------------------------------------------------------]]

local IsoRules = {}

--- Arten mit Lightroom-Einstellung und Standardwert
IsoRules.ARTS = {
	{ name = 'Luminanz', key = 'luminanz', setting = 'LuminanceSmoothing', default = 0 },
	{ name = 'Farbe', key = 'farbe', setting = 'ColorNoiseReduction', default = 25 },
}
local ART = {}
for _, a in ipairs(IsoRules.ARTS) do ART[a.key] = a end

local function trim(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end

--- Kamera- und Herstellernamen vergleichbar machen
function IsoRules.norm(s)
	if type(s) ~= 'string' then return '' end
	return (trim(s):lower():gsub('%s+', ' '))
end

local function range(s, maxValue)
	local a, b = s:match('^(%d+)%s*%-%s*(%d+)$')
	a, b = tonumber(a), tonumber(b)
	if not a or a > maxValue or b > maxValue then return nil end
	return a, b
end

local function plain(s, maxValue)
	local n = tonumber(s:match('^%+?(%d+)$') or '')
	if not n or n > maxValue then return nil end
	return n
end

--- Text der Regeldatei lesen. Gibt { rules = {...}, keyword = '...' } zurück
--- oder nil und eine Fehlermeldung (mit Zeilennummer).
function IsoRules.parse(text)
	if type(text) ~= 'string' then return nil, 'iso-regeln.txt fehlt' end
	local out, n, seen = { rules = {}, keyword = nil }, 0, {}
	for line in (text .. '\n'):gmatch('([^\r\n]*)\r?\n') do
		n = n + 1
		local l = trim(line)
		if l ~= '' and l:sub(1, 1) ~= '#' then
			local f = {}
			for part in (l .. '|'):gmatch('([^|]*)|') do f[#f + 1] = trim(part) end
			local where = 'iso-regeln.txt Zeile ' .. n .. ': '
			if #f == 2 and IsoRules.norm(f[1]) == 'stichwort' then
				if not f[2]:match('^[%w%-_ ]+$') then return nil, where .. 'Stichwort nur aus Buchstaben, Ziffern, - und _' end
				out.keyword = f[2]
			elseif #f == 8 then
				local r = { name = f[1], key = IsoRules.norm(f[1]) }
				if r.key == '' then return nil, where .. 'Kamera fehlt' end
				local art = ART[IsoRules.norm(f[2])]
				if not art then return nil, where .. 'Art muss Luminanz oder Farbe sein' end
				r.art, r.default = art.key, art.default
				local id = r.key .. '|' .. r.art
				if seen[id] then return nil, where .. f[1] .. ' / ' .. art.name .. ' steht doppelt' end
				seen[id] = true
				r.isoLow, r.isoHigh = range(f[3], 1000000)
				if not r.isoLow or r.isoLow < 1 or r.isoLow >= r.isoHigh then return nil, where .. 'ISO von-bis ungültig (z. B. 1600-3200)' end
				r.low, r.high = range(f[4], 100)
				if not r.low then return nil, where .. 'Wert von-bis ungültig (0 bis 100, z. B. 0-40)' end
				r.perEv = plain(f[5], 100)
				if not r.perEv then return nil, where .. 'je +1 EV ungültig (z. B. +10)' end
				local num, pct = f[6]:match('^%+?(%d+)%s*(%%?)$')
				r.shadow = tonumber(num or '')
				if not r.shadow or r.shadow > 100 then return nil, where .. 'je +10 Tiefen ungültig (z. B. +10% oder +10)' end
				r.shadowPct = pct == '%'
				r.max = plain(f[7], 100)
				if not r.max then return nil, where .. 'höchstens ungültig (0 bis 100)' end
				local only = IsoRules.norm(f[8])
				if only ~= 'ja' and only ~= 'nein' then return nil, where .. 'nur bei Standard muss ja oder nein sein' end
				r.onlyDefault = only == 'ja'
				out.rules[#out.rules + 1] = r
			else
				return nil, where .. 'braucht 8 Felder (oder "Stichwort | …")'
			end
		end
	end
	if #out.rules == 0 then return nil, 'iso-regeln.txt enthält keine Regel' end
	return out
end

-- Hersteller, die unter einem anderen Namen weiterlaufen
local MAKE_ALIAS = { ['om digital solutions'] = 'olympus' }

--- passende Regel einer Art ('luminanz', 'farbe') für Hersteller und Modell,
--- und wie genau sie passt ('Modell', 'Hersteller', 'Standard'); nil wenn keine
function IsoRules.match(rules, make, model, art)
	local mk, md = IsoRules.norm(make), IsoRules.norm(model)
	local alias = MAKE_ALIAS[mk]
	local best, level, how
	for _, r in ipairs(rules) do
		if r.art == art then
			local l, h
			if md ~= '' and (r.key == md or r.key == mk .. ' ' .. md) then
				l, h = 3, 'Modell'
			elseif mk ~= '' and (r.key == mk or mk:sub(1, #r.key + 1) == r.key .. ' ' or r.key == alias) then
				l, h = 2, 'Hersteller'
			elseif r.key == 'standard' then
				l, h = 1, 'Standard'
			end
			if l and (not level or l > level) then best, level, how = r, l, h end
		end
	end
	return best, how
end

--- Zielwert nach Regel: ISO (unter dem Bereich der Lightroom-Standard,
--- darüber der Endwert, dazwischen logarithmisch), plus
--- Zuschlag je +1 EV angehobener Belichtung, dann je +10 angehobener Tiefen
--- (Prozent oder Punkte), höchstens max, ganzzahlig
function IsoRules.value(rule, iso, exposure, shadows)
	local v
	if iso < rule.isoLow then
		v = rule.default or 0
	elseif iso == rule.isoLow then
		v = rule.low
	elseif iso >= rule.isoHigh then
		v = rule.high
	else
		local t = (math.log(iso) - math.log(rule.isoLow)) / (math.log(rule.isoHigh) - math.log(rule.isoLow))
		v = rule.low + (rule.high - rule.low) * t
	end
	exposure, shadows = tonumber(exposure) or 0, tonumber(shadows) or 0
	if exposure > 0 then v = v + rule.perEv * exposure end
	if shadows > 0 then
		if rule.shadowPct then v = v * (1 + rule.shadow / 100 * shadows / 10)
		else v = v + rule.shadow * shadows / 10 end
	end
	if v > rule.max then v = rule.max end
	if v < 0 then v = 0 end
	return math.floor(v + 0.5)
end

function IsoRules.isRaw(fileFormat, path)
	if fileFormat ~= 'RAW' and fileFormat ~= 'DNG' then return false end
	if fileFormat == 'DNG' and type(path) == 'string' then
		local name = (path:match('([^/\\]+)$') or path):lower()
		if name:find('%-hdr') or name:find('%-pano') then return false end
	end
	return true
end

--- Was mit einem Foto passiert. p: { fileFormat, path, iso, make, model,
--- lum, color, exposure, shadows } (aktuelle Werte aus Lightroom).
--- Gibt { state = 'change'|'same'|'skip', reason, lum, color, used } zurück;
--- lum/color nil = nicht ändern; used[art] = { rule, how } je gefundener Regel.
function IsoRules.plan(rules, p)
	if not IsoRules.isRaw(p.fileFormat, p.path) then return { state = 'skip', reason = 'kein Raw' } end
	local iso = tonumber(p.iso)
	if not iso or iso <= 0 then return { state = 'skip', reason = 'keine ISO' } end
	local current = { luminanz = p.lum, farbe = p.color }
	local target, used = {}, {}
	for _, a in ipairs(IsoRules.ARTS) do
		local rule, how = IsoRules.match(rules, p.make, p.model, a.key)
		if rule then
			used[a.key] = { rule = rule, how = how }
			local now = tonumber(current[a.key]) or a.default
			local v = IsoRules.value(rule, iso, p.exposure, p.shadows)
			if v ~= now and not (rule.onlyDefault and now ~= a.default) then target[a.key] = v end
		end
	end
	if not next(used) then return { state = 'skip', reason = 'keine Regel' } end
	return {
		lum = target.luminanz, color = target.farbe, used = used,
		state = next(target) and 'change' or 'same',
	}
end

--- Sammlungen, die nach jedem Lauf nur dessen Fotos enthalten
IsoRules.COLLECTIONS = {
	changed = 'WNE · Rauschreduzierung angepasst',
	skipped = 'WNE · Rauschreduzierung übersprungen',
}

-- Gründe, aus denen ein Foto in "übersprungen" landet. "kein Raw" (JPEG,
-- Video, HDR-/Pano-DNG) wird absichtlich übersprungen und gehört nicht hinein.
IsoRules.SKIP_COLLECT = { ['keine ISO'] = true, ['keine Regel'] = true }

--- Einträge { plan = ... } auf die Sammlungen verteilen.
--- Gibt changed, skipped zurück (Listen der Einträge in der Reihenfolge der Eingabe).
function IsoRules.sortForCollections(list)
	local changed, skipped = {}, {}
	for _, e in ipairs(list) do
		local p = e.plan or {}
		if p.state == 'change' then
			changed[#changed + 1] = e
		elseif p.state == 'skip' and IsoRules.SKIP_COLLECT[p.reason] then
			skipped[#skipped + 1] = e
		end
	end
	return changed, skipped
end

return IsoRules
