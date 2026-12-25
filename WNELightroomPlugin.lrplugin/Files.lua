--[[----------------------------------------------------------------------------
Files.lua
Gemeinsame Datei-Helfer: Ordner von Adobe finden, Dateien lesen und schreiben.
------------------------------------------------------------------------------]]

local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'

local Files = {}

--- ~/Library/Application Support (Mac) bzw. %APPDATA% (Windows)
function Files.appData()
	local home = LrPathUtils.getStandardFilePath('home')
	if MAC_ENV then
		return LrPathUtils.child(LrPathUtils.child(home, 'Library'), 'Application Support')
	end
	local env = os.getenv('APPDATA')
	if env and env ~= '' then return env end
	return LrPathUtils.child(LrPathUtils.child(home, 'AppData'), 'Roaming')
end

--- Ordnerteile anhängen: join(base, { 'Adobe', 'Lightroom' })
function Files.join(base, parts)
	for _, p in ipairs(parts) do base = LrPathUtils.child(base, p) end
	return base
end

--- relativen Pfad mit "/" anhängen (Paketdateien), auch unter Windows richtig
function Files.childPath(base, rel)
	for part in rel:gmatch('[^/]+') do base = LrPathUtils.child(base, part) end
	return base
end

function Files.readAll(path)
	local f = io.open(path, 'rb')
	if not f then return nil end
	local s = f:read('*a')
	f:close()
	return s
end

function Files.writeAll(path, s)
	local f, err = io.open(path, 'wb')
	if not f then return false, err end
	-- z. B. volle Platte: ohne Prüfung gälte eine halbe Datei als geschrieben
	local ok, wErr = f:write(s)
	local closed, cErr = f:close()
	if not ok or not closed then return false, wErr or cErr or 'Schreiben fehlgeschlagen' end
	return true
end

--- Backup und Paket aus der Zeit als „Preset Sync“ übernehmen
function Files.adoptOldData()
	local base = Files.join(Files.appData(), { 'Adobe', 'Lightroom' })
	local old, new = LrPathUtils.child(base, 'WNE Preset Sync'), LrPathUtils.child(base, 'WNE Lightroom Plugin')
	if LrFileUtils.exists(old) and not LrFileUtils.exists(new) then LrFileUtils.move(old, new) end
end

return Files
