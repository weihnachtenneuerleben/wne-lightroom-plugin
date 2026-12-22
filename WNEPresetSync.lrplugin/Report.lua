--[[----------------------------------------------------------------------------
Report.lua
Macht aus dem Ergebnis von Sync.run Symbole und Texte für das Fenster.
------------------------------------------------------------------------------]]

local PresetLogic = require 'PresetLogic'

local Report = {}

--- Anzahl Presets, die installiert oder aktualisiert würden
function Report.pending(out)
	local n = 0
	for _, r in ipairs(out.results) do
		if PresetLogic.PENDING[r.state] then n = n + 1 end
	end
	return n
end

-- Darstellung im Fenster: je Zustand ein Symbol und ein kurzer Text
local STATE = {
	current = { 'ok', 'aktuell' },
	installed = { 'ok', 'installiert' },
	updated = { 'ok', 'aktualisiert, alte Fassung gesichert' },
	install = { 'warn', 'fehlt, wird installiert' },
	update = { 'warn', 'veraltet, wird aktualisiert' },
	move = { 'warn', 'liegt an anderer Stelle, wird nach WNE verschoben (alte Datei gesichert)' },
	moved = { 'ok', 'nach WNE verschoben, alte Datei gesichert' },
	missing = { 'error', 'fehlt im Paket' },
	error = { 'error', 'Fehler' },
}

--- Zeile für ein Preset: Symbol (ok, warn, error, wait), Text, Zusatzzeile
function Report.row(r, nameMissing)
	if nameMissing and r.item.kind == 'export' then
		return 'wait', 'wartet auf deinen Namen', ''
	end
	local st = STATE[r.state] or { 'error', tostring(r.state) }
	local detail = (r.elsewhere and ('vorhanden: ' .. r.elsewhere)) or (r.error and tostring(r.error)) or ''
	return st[1], st[2], detail
end

--- Überschrift über allem: Symbol, Satz, Unterzeile
function Report.headline(out, applied, nameMissing)
	local errors = 0
	for _, r in ipairs(out.results) do
		if r.state == 'error' or r.state == 'missing' then errors = errors + 1 end
	end
	local n = Report.pending(out)
	if errors > 0 then
		return 'error', 'Es gab ein Problem', 'Details stehen bei den Presets.'
	elseif applied and out.changedDevelop then
		return 'ok', 'Fertig installiert', 'Bitte Lightroom neu starten, damit die Entwicklungs-Presets erscheinen.'
	elseif applied and out.changed then
		return 'ok', 'Fertig installiert', 'Die Export-Presets sind sofort da, kein Neustart nötig.'
	elseif nameMissing then
		return 'warn', 'Bitte deinen Namen eintragen', 'Er kommt in jeden exportierten Dateinamen.'
	elseif n > 0 then
		return 'warn', n == 1 and '1 Preset fehlt oder ist veraltet' or (n .. ' Presets fehlen oder sind veraltet'),
			'Mit „Installieren“ bringst du alles auf den Stand des Pakets.'
	end
	return 'ok', 'Alles aktuell', 'Dieser Rechner hat den Stand des Pakets ' .. out.packageVersion .. '.'
end

--- Zeilen "Name: Fehler" zu allen Presets, bei denen etwas schiefging
function Report.problems(out)
	local lines = {}
	for _, r in ipairs(out.results) do
		if r.state == 'error' or r.state == 'missing' then
			local _, text, detail = Report.row(r, false)
			lines[#lines + 1] = r.item.name .. ': ' .. text .. (detail ~= '' and (' – ' .. detail) or '')
		end
	end
	return lines
end

--- Stand aller Presets als Text, eine Zeile je Preset
function Report.details(out, nameMissing)
	local lines = {}
	for i, r in ipairs(out.results) do
		local _, text, detail = Report.row(r, nameMissing)
		lines[i] = r.item.name .. ': ' .. text .. (detail ~= '' and (' – ' .. detail) or '')
	end
	return table.concat(lines, '\n')
end

--- Sind alle Presets da und aktuell? Dann reicht im Fenster eine Zeile
function Report.allCurrent(out, nameMissing)
	if nameMissing then return false end
	for _, r in ipairs(out.results) do
		if r.state ~= 'current' then return false end
	end
	return true
end

--- Leiste: Symbol, Satz und Unterzeile zur Auswahl. c: Zahlen aus
--- IsoPhotos.count, nil ohne Auswahl
function Report.selection(c)
	if not c or c.total == 0 then return 'wait', 'Nichts ausgewählt', 'Fotos in Lightroom auswählen.' end
	local total = c.total == 1 and '1 Foto ausgewählt' or c.total .. ' Fotos ausgewählt'
	if c.total == 1 and c.skip == 1 then
		total = total .. ': ' .. c.why:gsub('^1 ', '')
	elseif c.skip > 0 then total = total .. ', ' .. c.skip .. ' übersprungen (' .. c.why .. ')' end
	if c.change > 0 then
		return 'warn', c.change == 1 and '1 Foto braucht Rauschreduzierung' or c.change .. ' Fotos brauchen Rauschreduzierung', total
	elseif c.same > 0 then
		return 'ok', 'Rauschreduzierung passt', total
	end
	return 'wait', 'Nichts anzupassen', total
end

--- Leiste: Symbol und Satz zum Stand der Presets
function Report.presets(out, nameMissing)
	if nameMissing then return 'warn', 'Presets: Name fehlt' end
	local n = Report.pending(out)
	if n > 0 then return 'warn', n == 1 and '1 Preset veraltet oder fehlt' or n .. ' Presets veraltet oder fehlen' end
	if #Report.problems(out) > 0 then return 'error', 'Presets: Problem' end
	return 'ok', 'Presets aktuell'
end

--- Woher das Paket kommt, für den Fuß des Fensters
function Report.source(pkg)
	if not pkg then return 'kein Paket' end
	local where = ({
		github = 'von GitHub',
		cache = 'zwischengespeichert',
		bundled = 'im Plugin mitgeliefert',
	})[pkg.source] or pkg.source
	local text = 'Paket ' .. tostring(pkg.version) .. ' ' .. where
	if pkg.note then text = text .. ' (' .. pkg.note .. ')' end
	return text
end

return Report
