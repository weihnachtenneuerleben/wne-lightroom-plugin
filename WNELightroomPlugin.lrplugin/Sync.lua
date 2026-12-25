--[[----------------------------------------------------------------------------
Sync.lua
Prüft und installiert die Presets eines Pakets (siehe Source.lua).
Überschreibt nur Dateien im Unterordner WNE; eigene Presets bleiben unberührt.
------------------------------------------------------------------------------]]

local LrDate = import 'LrDate'
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'

local Files = require 'Files'
local PresetLogic = require 'PresetLogic'

local Sync = {}

local join, readAll, writeAll = Files.join, Files.readAll, Files.writeAll
Sync.appData = Files.appData

--- Kennung -> Liste der Pfade für alle vorhandenen Presets einer Art
local function indexExisting(kind, base)
	local index = {}
	local ext = PresetLogic.EXTENSION[kind]
	for _, parts in ipairs(PresetLogic.SCAN[kind]) do
		local root = join(base, parts)
		if LrFileUtils.exists(root) == 'directory' then
			for file in LrFileUtils.recursiveFiles(root) do
				if LrPathUtils.extension(file):lower() == ext then
					local id = PresetLogic.presetId(kind, readAll(file))
					if id then
						index[id] = index[id] or {}
						table.insert(index[id], file)
					end
				end
			end
		end
	end
	return index
end

--- Ziel im Backup: gleicher Pfad wie unter appData, damit sich gleich
--- benannte Dateien aus verschiedenen Ordnern nicht überschreiben
local function backupPath(base, backupDir, path)
	local target = join(backupDir, PresetLogic.backupParts(base, path))
	LrFileUtils.createAllDirectories(LrPathUtils.parent(target))
	return target
end

local function copyToBackup(base, backupDir, path, content)
	local target = backupPath(base, backupDir, path)
	local ok, err = writeAll(target, content)
	if not ok then return false, 'Sicherung fehlgeschlagen: ' .. tostring(err) end
	return true
end

local function moveToBackup(base, backupDir, path)
	local target = backupPath(base, backupDir, path)
	if LrFileUtils.exists(target) then return false, 'Sicherung existiert schon: ' .. target end
	pcall(LrFileUtils.move, path, target)
	if LrFileUtils.exists(path) or not LrFileUtils.exists(target) then
		return false, 'Konnte nicht ins Backup verschieben: ' .. path
	end
	return true
end

--- apply = false: nur prüfen. name: Name für den Dateinamen (Export-Presets).
--- pkg: Paket aus Source.load(). Gibt eine Liste von Ergebnissen zurück.
function Sync.run(apply, name, pkg)
	local base = Sync.appData()
	local indexes, results = {}, {}
	local stamp = LrDate.timeToUserFormat(LrDate.currentTime(), '%Y%m%d-%H%M%S')
	local backupDir = LrPathUtils.child(join(base, PresetLogic.BACKUP), stamp)
	local changed, changedDevelop = false, false

	for _, item in ipairs(pkg.items) do
		local r = { item = item }
		local src = Files.childPath(pkg.base, item.file)
		local content = readAll(src)
		if content and item.kind == 'export' then content = PresetLogic.personalize(content, name) end
		if not content then
			r.state = 'missing'
		else
			local targetDir = join(base, PresetLogic.TARGET[item.kind])
			local dst = LrPathUtils.child(targetDir, LrPathUtils.leafName(item.file))
			r.path = dst
			indexes[item.kind] = indexes[item.kind] or indexExisting(item.kind, base)
			local id = PresetLogic.presetId(item.kind, content)
			local others = {}
			for _, p in ipairs(id and indexes[item.kind][id] or {}) do
				if not PresetLogic.samePath(p, dst) then others[#others + 1] = p end
			end
			r.others = others
			if #others > 0 then r.elsewhere = table.concat(others, ', ') end
			local existing = readAll(dst)
			r.state = PresetLogic.decide(content, existing, others)

			if apply and PresetLogic.PENDING[r.state] then
				local was = r.state
				local ok, err = true, nil
				LrFileUtils.createAllDirectories(targetDir)
				-- Kopien an anderer Stelle zuerst ins Backup verschieben; klappt das
				-- nicht, wird nichts geschrieben, damit kein Doppel entsteht
				for _, p in ipairs(others) do
					ok, err = moveToBackup(base, backupDir, p)
					if not ok then break end
				end
				if ok and existing and existing ~= content then
					ok, err = copyToBackup(base, backupDir, dst, existing)
				end
				if ok then ok, err = writeAll(dst, content) end
				if ok then
					r.state = ({ install = 'installed', update = 'updated', move = 'moved' })[was]
					changed = true
					if item.kind == 'develop' then changedDevelop = true end
				else
					r.state = 'error'
					r.error = err
				end
			end
		end
		results[#results + 1] = r
	end

	return {
		results = results,
		changed = changed,
		changedDevelop = changedDevelop,
		packageVersion = pkg.version,
		backupDir = backupDir,
	}
end

return Sync
