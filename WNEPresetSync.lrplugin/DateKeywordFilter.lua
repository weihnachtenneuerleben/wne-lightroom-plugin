--[[----------------------------------------------------------------------------
DateKeywordFilter.lua
Nachbearbeitungsaktion "WNE Datumsstichwort": schreibt das Aufnahmedatum als
Stichwort JJJJMMTT (z. B. 20261210) in jede exportierte Datei. Genutzt im
Preset WNE Social Media.
Fehlt bei einer Datei das Stichwort, bleibt die Datei trotzdem exportiert;
am Ende meldet ein Dialog, welche betroffen sind.
------------------------------------------------------------------------------]]

local LrDate = import 'LrDate'
local LrDialogs = import 'LrDialogs'
local LrPathUtils = import 'LrPathUtils'

local ExifTool = require 'ExifTool'
local PresetLogic = require 'PresetLogic'

local Filter = {}

function Filter.sectionForFilterInDialog(f, _)
	local text
	if ExifTool.available() then
		text = 'Schreibt das Aufnahmedatum als Stichwort (JJJJMMTT, z. B. 20261210) in jede exportierte Datei. ExifTool ' .. ExifTool.version() .. '.'
	else
		text = 'Nicht verfügbar: die mitgelieferte ExifTool fehlt im Plugin. Bitte das Plugin neu installieren.'
	end
	return {
		title = 'WNE Datumsstichwort',
		f:static_text { title = text, fill_horizontal = 1, width_in_chars = 60, height_in_lines = 2 },
	}
end

-- Aufnahmedatum eines Fotos als JJJJMMTT oder nil
local function keywordFor(photo)
	local t = photo:getRawMetadata('dateTimeOriginal')
		or photo:getRawMetadata('dateTimeDigitized')
		or photo:getRawMetadata('dateTime')
	if not t then return nil end
	return PresetLogic.dateKeyword(LrDate.timeToUserFormat(t, '%Y'), LrDate.timeToUserFormat(t, '%m'), LrDate.timeToUserFormat(t, '%d'))
end

function Filter.postProcessRenderedPhotos(_, filterContext)
	local problems = {}
	for sourceRendition, _ in filterContext:renditions() do
		local ok, pathOrMessage = sourceRendition:waitForRender()
		if ok then
			local name = LrPathUtils.leafName(pathOrMessage)
			local keyword = keywordFor(sourceRendition.photo)
			if not keyword then
				problems[#problems + 1] = name .. ': kein Aufnahmedatum'
			else
				local done, err = ExifTool.addKeyword(pathOrMessage, keyword)
				if not done then problems[#problems + 1] = name .. ': ' .. tostring(err) end
			end
		end
	end
	if #problems > 0 then
		local shown = {}
		for i = 1, math.min(#problems, 10) do shown[i] = problems[i] end
		if #problems > 10 then shown[#shown + 1] = '… und ' .. (#problems - 10) .. ' weitere' end
		LrDialogs.message('Datumsstichwort fehlt bei ' .. #problems .. ' Datei(en)',
			'Die Dateien sind exportiert, aber ohne Datumsstichwort.\n\n' .. table.concat(shown, '\n'), 'warning')
	end
end

return Filter
