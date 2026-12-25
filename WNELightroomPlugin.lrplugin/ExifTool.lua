--[[----------------------------------------------------------------------------
ExifTool.lua
Mitgelieferte ExifTool (Ordner exiftool/, Phil Harvey, exiftool.org) aufrufen:
auf dem Mac mit dem Perl von macOS, unter Windows mit dem mitgelieferten
(Ordner perl-windows/, siehe tools/update-perl-windows.sh).
Vorbild: Capture Time Sync (github.com/t0bn1k/lightroom-capture-time-sync, MIT).
------------------------------------------------------------------------------]]

local LrDate = import 'LrDate'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'

local PresetLogic = require 'PresetLogic'

local ExifTool = {}

local function inPlugin(folder, name)
	return LrPathUtils.child(LrPathUtils.child(_PLUGIN.path, folder), name)
end
local function perl()
	return MAC_ENV and '/usr/bin/perl' or inPlugin('perl-windows', 'perl.exe')
end
local function script() return inPlugin('exiftool', 'exiftool') end

local function shellQuote(s)
	-- Windows: Anführungszeichen kommen in Pfaden nicht vor
	if not MAC_ENV then return '"' .. s .. '"' end
	return "'" .. s:gsub("'", "'\\''") .. "'"
end

function ExifTool.available()
	return LrFileUtils.exists(perl()) == 'file' and LrFileUtils.exists(script()) == 'file'
end

function ExifTool.version()
	local v = LrFileUtils.readFile(LrPathUtils.child(LrPathUtils.child(_PLUGIN.path, 'exiftool'), 'VERSION'))
	return v and v:match('[%d%.]+') or '?'
end

-- ExifTool mit einer Argumentdatei ausführen (keine Pfade in der Shell);
-- gibt ok und die Ausgabe zurück. Im Async-Task aufrufen.
local function run(lines)
	local temp = LrPathUtils.getStandardFilePath('temp')
	local base = LrPathUtils.child(temp, 'WNELightroomPlugin-exiftool-' .. tostring(math.random(1, 1e9)))
	local argFile, outFile = base .. '.args', base .. '.out'
	local fh = io.open(argFile, 'wb')
	if not fh then return false, 'Argumentdatei nicht anlegbar' end
	fh:write(table.concat(lines, '\n'), '\n')
	fh:close()
	local cmd = shellQuote(perl())
	if not MAC_ENV then cmd = cmd .. ' ' .. shellQuote('-I' .. inPlugin('perl-windows', 'lib')) end
	cmd = cmd .. ' ' .. shellQuote(script()) .. ' -@ ' .. shellQuote(argFile) .. ' > ' .. shellQuote(outFile) .. ' 2>&1'
	-- cmd.exe entfernt das erste und letzte Anführungszeichen der Zeile
	if not MAC_ENV then cmd = '"' .. cmd .. '"' end
	local status = LrTasks.execute(cmd)
	local output = ''
	local oh = io.open(outFile, 'r')
	if oh then output = oh:read('*a') or ''; oh:close() end
	LrFileUtils.delete(argFile)
	LrFileUtils.delete(outFile)
	return status == 0, output
end

--- Stichwort in eine Datei schreiben (ergänzend, ohne Doppel)
function ExifTool.addKeyword(path, keyword)
	if not ExifTool.available() then return false, 'ExifTool fehlt im Plugin' end
	local lines = PresetLogic.keywordArgs(keyword, path)
	if not lines then return false, 'ungültiges Stichwort oder ungültiger Pfad' end
	local ok, output = run(lines)
	if not ok then return false, (output:gsub('%s+$', '')):sub(1, 200) end
	return true
end

--- Aufnahmedatum des Fotos als Stichwort JJJJMMTT in die exportierte Datei schreiben
function ExifTool.addDate(photo, path)
	local t = photo:getRawMetadata('dateTimeOriginal')
		or photo:getRawMetadata('dateTimeDigitized')
		or photo:getRawMetadata('dateTime')
	local keyword = t and PresetLogic.dateKeyword(LrDate.timeToUserFormat(t, '%Y'), LrDate.timeToUserFormat(t, '%m'), LrDate.timeToUserFormat(t, '%d'))
	if not keyword then return false, 'kein Aufnahmedatum' end
	return ExifTool.addKeyword(path, keyword)
end

return ExifTool
