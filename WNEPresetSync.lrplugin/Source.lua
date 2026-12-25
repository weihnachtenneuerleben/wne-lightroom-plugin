--[[----------------------------------------------------------------------------
Source.lua
Woher das Preset-Paket kommt, in dieser Reihenfolge:
1. neuestes Release von github.com/weihnachtenneuerleben/wne-lightroom-presets
   (wird einmal heruntergeladen und zwischengespeichert)
2. ohne GitHub das neuere von beiden: zuletzt heruntergeladenes Paket oder
   das im Plugin mitgelieferte (Ordner presets/)
------------------------------------------------------------------------------]]

local LrDate = import 'LrDate'
local LrFileUtils = import 'LrFileUtils'
local LrHttp = import 'LrHttp'
local LrPathUtils = import 'LrPathUtils'
local LrPrefs = import 'LrPrefs'
local LrTasks = import 'LrTasks'

local Files = require 'Files'
local PresetLogic = require 'PresetLogic'

local Source = {}

Source.REPO = 'weihnachtenneuerleben/wne-lightroom-presets'
Source.PAGE = 'https://github.com/' .. Source.REPO
Source.API = 'https://api.github.com/repos/' .. Source.REPO .. '/releases/latest'
Source.RAW = 'https://raw.githubusercontent.com/' .. Source.REPO .. '/'

-- das Plugin selbst, für den Hinweis auf neue Versionen
Source.PLUGIN_REPO = PresetLogic.PLUGIN_REPO
Source.PLUGIN_API = 'https://api.github.com/repos/' .. Source.PLUGIN_REPO .. '/releases/latest'

Source.ISO_RULES = 'iso-regeln.txt'

-- so lange gilt eine Abfrage für Source.recent (Abfragegrenze: siehe Update.lua)
Source.CHECK_SECONDS = 6 * 3600

local HEADERS = {
	{ field = 'User-Agent', value = 'WNE-Preset-Sync-Lightroom-Plugin' },
	{ field = 'Accept', value = 'application/vnd.github+json' },
}

local function cacheRoot()
	return Files.join(Files.appData(), PresetLogic.CACHE)
end

-- Inhalt einer Adresse oder nil und Grund
local function get(url)
	local ok, body, headers = LrTasks.pcall(LrHttp.get, url, HEADERS, 15)
	if not ok or not body then return nil, 'keine Verbindung zu GitHub', nil end
	local status = headers and headers.status
	if status ~= 200 then return nil, 'GitHub antwortet mit ' .. tostring(status), status end
	return body
end

-- Paket aus einem Ordner mit manifest.txt
local function loadDir(dir, version, source)
	local items, err = PresetLogic.parseManifest(Files.readAll(LrPathUtils.child(dir, 'manifest.txt')))
	if not items then return nil, err end
	return { base = dir, version = version, source = source, items = items }
end

local function trim(s) return s and (s:gsub('^%s+', ''):gsub('%s+$', '')) end

-- neuestes Release laden (oder schon geladen wiederverwenden)
local function fromGitHub()
	local body, err, status = get(Source.API)
	if status == 404 then return nil, 'noch kein Release veröffentlicht' end
	if not body then return nil, err end
	local tag = PresetLogic.releaseTag(body)
	if not tag then return nil, 'Release ohne gültigen Namen' end

	local root = cacheRoot()
	local dir = LrPathUtils.child(root, tag)
	local mark = LrPathUtils.child(dir, '.vollstaendig')
	local current = LrPathUtils.child(root, 'aktuell.txt')
	if LrFileUtils.exists(mark) then
		if trim(Files.readAll(current)) ~= tag then Files.writeAll(current, tag) end
		return loadDir(dir, tag, 'github')
	end

	-- herunterladen; erst ganz am Ende als vollständig markieren
	local base = Source.RAW .. PresetLogic.urlPath(tag) .. '/'
	local manifest, mErr = get(base .. 'manifest.txt')
	if not manifest then return nil, mErr end
	local items, pErr = PresetLogic.parseManifest(manifest)
	if not items then return nil, pErr end
	LrFileUtils.createAllDirectories(dir)
	for _, item in ipairs(items) do
		local content, dErr = get(base .. PresetLogic.urlPath(item.file))
		if not content then return nil, dErr .. ' (' .. item.file .. ')' end
		local path = Files.childPath(dir, item.file)
		LrFileUtils.createAllDirectories(LrPathUtils.parent(path))
		local ok, wErr = Files.writeAll(path, content)
		if not ok then return nil, tostring(wErr) end
	end
	-- Regeln für die Rauschreduzierung nach ISO (ab Paket 2026.12.4, sonst 404)
	local rules, rErr, rStatus = get(base .. Source.ISO_RULES)
	if rules then
		local ok, wErr = Files.writeAll(LrPathUtils.child(dir, Source.ISO_RULES), rules)
		if not ok then return nil, tostring(wErr) end
	elseif rStatus ~= 404 then
		return nil, rErr .. ' (' .. Source.ISO_RULES .. ')'
	end
	local ok, wErr = Files.writeAll(LrPathUtils.child(dir, 'manifest.txt'), manifest)
	if not ok then return nil, tostring(wErr) end
	Files.writeAll(mark, tag)
	Files.writeAll(current, tag)
	return loadDir(dir, tag, 'github')
end

local function fromCache()
	local root = cacheRoot()
	local tag = trim(Files.readAll(LrPathUtils.child(root, 'aktuell.txt')))
	if not tag or tag == '' then return nil end
	local dir = LrPathUtils.child(root, tag)
	if not LrFileUtils.exists(LrPathUtils.child(dir, '.vollstaendig')) then return nil end
	return loadDir(dir, tag, 'cache')
end

local function bundled()
	local dir = LrPathUtils.child(_PLUGIN.path, 'presets')
	local version = trim(Files.readAll(LrPathUtils.child(dir, 'VERSION'))) or '?'
	return loadDir(dir, version, 'bundled')
end

--- Paket bestimmen. Gibt { base, version, source, items, note } zurück;
--- note sagt, warum nicht das neueste von GitHub genommen wurde.
function Source.load()
	local pkg, why = fromGitHub()
	if pkg then
		LrPrefs.prefsForPlugin().packageCheckedAt = LrDate.currentTime()
		return pkg
	end
	local cached, own = fromCache(), bundled()
	local fallback = cached or own
	-- nach einem Plugin-Update kann das mitgelieferte Paket das neuere sein
	if cached and own and PresetLogic.newerPackage(own.version, cached.version) then fallback = own end
	if fallback then fallback.note = why end
	return fallback, why
end

--- Wie Source.load, aber ohne Abfrage, wenn GitHub in den letzten Stunden
--- schon geantwortet hat. Für die Rauschreduzierung und die Prüfung beim Start.
function Source.recent()
	local at = LrPrefs.prefsForPlugin().packageCheckedAt
	local age = at and LrDate.currentTime() - at
	if age and age >= 0 and age < Source.CHECK_SECONDS then
		local pkg = fromCache()
		if pkg then return pkg end
	end
	return Source.load()
end

--- Text der ISO-Regeln aus dem Paket, sonst die im Plugin mitgelieferten.
--- Gibt Text und Herkunft ("Paket 2026.12.4") zurück, oder nil.
function Source.isoRules(pkg)
	if pkg then
		local text = Files.readAll(LrPathUtils.child(pkg.base, Source.ISO_RULES))
		if text then return text, 'Paket ' .. tostring(pkg.version) end
	end
	local dir = LrPathUtils.child(_PLUGIN.path, 'presets')
	local text = Files.readAll(LrPathUtils.child(dir, Source.ISO_RULES))
	if text then
		return text, 'im Plugin mitgeliefert (' .. (trim(Files.readAll(LrPathUtils.child(dir, 'VERSION'))) or '?') .. ')'
	end
	return nil
end

--- Tag des neuesten Plugin-Releases ("v0.7.0") oder nil und Grund
function Source.pluginTag()
	local body, err, status = get(Source.PLUGIN_API)
	if status == 404 then return nil, 'Noch keine Plugin-Version veröffentlicht' end
	if not body then return nil, err end
	local tag = PresetLogic.releaseTag(body)
	if not tag then return nil, 'Antwort von GitHub unlesbar' end
	return tag
end

return Source
