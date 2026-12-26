--[[----------------------------------------------------------------------------
Export.lua
Fotos mit einem installierten Export-Preset exportieren, ohne den Export-Dialog.
Welches, steht in den Einstellungen; sonst WNE Social Media. Das Preset bleibt die einzige Quelle für Größe, Ordner und
Dateinamen. Das Datumsstichwort schreibt der Export selbst: ob Lightroom die
Nachbearbeitungsaktion des Presets hier ausführt, ist nicht dokumentiert.
------------------------------------------------------------------------------]]

local LrDialogs = import 'LrDialogs'
local LrExportSession = import 'LrExportSession'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrProgressScope = import 'LrProgressScope'
local LrShell = import 'LrShell'

local ExifTool = require 'ExifTool'
local Files = require 'Files'
local PresetLogic = require 'PresetLogic'

-- Kennung eines Presets: Ordner/Name
local Export = { DEFAULT = 'WNE/WNE Social Media' }

local function root() return LrPathUtils.parent(Files.join(Files.appData(), PresetLogic.TARGET.export)) end
local function read(id)
	local text = Files.readAll(Files.childPath(root(), id .. '.lrtemplate'))
	if not text then return nil, 'Das Export-Preset ' .. Export.name(id) .. ' ist nicht installiert' end
	return PresetLogic.exportSettings(text, id:sub(1, 4) ~= 'WNE/')
end

function Export.name(id) return id:match('([^/]+)$') end

--- Kennungen aller Presets, die ohne Dialog gehen, WNE zuerst
function Export.list()
	local out, base = {}, root()
	if not LrFileUtils.exists(base) then return out end
	for file in LrFileUtils.recursiveFiles(base) do
		local id = file:sub(#base + 2):gsub('\\', '/'):match('^([^/]+/[^/]+)%.lrtemplate$')
		if id then
			local ok, err = read(id)
			if ok or err == 'name' then out[#out + 1] = id end
		end
	end
	table.sort(out, function(a, b)
		local x, y = a:sub(1, 4) == 'WNE/', b:sub(1, 4) == 'WNE/'
		if x ~= y then return x end
		return a:lower() < b:lower()
	end)
	return out
end

--- Einstellungen aus dem installierten Preset, oder nil und Grund
--- ('name': der eigene Name fehlt noch)
function Export.settings(id)
	local settings, err = read(id)
	if settings then settings.name = Export.name(id) end
	return settings, err
end

--- Exportieren; im Async-Task aufrufen. report(i, n) meldet den Fortschritt.
function Export.run(context, photos, settings, report)
	local session = LrExportSession { photosToExport = photos, exportSettings = settings.values }
	local total = session:countRenditions()
	local scope = LrProgressScope { title = settings.name .. ' exportieren', functionContext = context }
	local done, last, problems = 0, nil, {}
	report(0, total)
	for i, rendition in session:renditions { progressScope = scope, stopIfCanceled = true } do
		local ok, path = rendition:waitForRender()
		if ok and not rendition.wasSkipped then
			done, last = done + 1, path
			if settings.date then
				local dated, err = ExifTool.addDate(rendition.photo, path)
				if not dated then problems[#problems + 1] = LrPathUtils.leafName(path) .. ': ohne Datumsstichwort, ' .. tostring(err) end
			end
		elseif not ok and not scope:isCanceled() then
			problems[#problems + 1] = tostring(rendition.photo:getFormattedMetadata('fileName')) .. ': ' .. tostring(path or 'nicht exportiert')
		end
		report(i, total)
	end
	local canceled = scope:isCanceled()
	scope:done()
	if last and settings.reveal then LrShell.revealInShell(last) end
	local text = done == 0 and 'Nichts exportiert' or done == 1 and '1 Foto exportiert' or done .. ' Fotos exportiert'
	if #problems > 0 then
		local shown = {}
		for i = 1, math.min(#problems, 10) do shown[i] = problems[i] end
		if #problems > 10 then shown[#shown + 1] = '… und ' .. (#problems - 10) .. ' weitere' end
		LrDialogs.message(text .. ', ' .. #problems .. (#problems == 1 and ' Problem' or ' Probleme'), table.concat(shown, '\n'), 'warning')
	else
		LrDialogs.showBezel(canceled and 'Export abgebrochen, ' .. text or text)
	end
	return done
end

return Export
