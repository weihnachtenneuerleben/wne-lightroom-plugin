-- Teil von test/exiftool_test.sh: ruft ExifTool.lua mit echtem Betriebssystem auf
local DIR = arg[1]
local SEP = package.config:sub(1, 1)
if SEP == '\\' then WIN_ENV = true else MAC_ENV = true end
local function child(a, b) return a .. SEP .. b end
local function read(p) local f = io.open(p, 'rb') if not f then return nil end local s = f:read('*a') f:close() return s end
local mods = {
	LrDate = { timeToUserFormat = function(_, f) return ({ ['%Y'] = '2026', ['%m'] = '12', ['%d'] = '10' })[f] end },
	LrPathUtils = { child = child, getStandardFilePath = function() return child(DIR, 'temp ordner') end },
	LrFileUtils = {
		exists = function(p) local f = io.open(p, 'rb') if not f then return false end f:close() return 'file' end,
		readFile = read,
		delete = os.remove,
	},
	-- wie in Lightroom: unter Windows über cmd.exe
	LrTasks = { execute = function(c) local r = os.execute(c) return (r == true or r == 0) and 0 or 1 end },
}
function import(name) return assert(mods[name], name) end
_PLUGIN = { path = child(child(DIR, 'Mein Plugin & mehr'), 'WNELightroomPlugin.lrplugin') }
package.path = 'WNELightroomPlugin.lrplugin/?.lua;' .. package.path

local ExifTool = require 'ExifTool'
assert(ExifTool.available(), 'ExifTool nicht gefunden')
-- Datum aus dem Foto; dateTimeOriginal fehlt, das nächste zählt
local photo = { getRawMetadata = function(_, k) return k == 'dateTimeDigitized' and 1 or nil end }
local ok, err = ExifTool.addDate(photo, child(DIR, 'Grüße & Küsse 100%.jpg'))
assert(ok, err)
-- ein Fehler muss auch als Fehler ankommen
assert(not ExifTool.addKeyword(child(DIR, 'fehlt.jpg'), '20261210'), 'fehlende Datei nicht bemerkt')
assert(not ExifTool.addDate({ getRawMetadata = function() end }, child(DIR, 'Grüße & Küsse 100%.jpg')), 'fehlendes Datum nicht bemerkt')
