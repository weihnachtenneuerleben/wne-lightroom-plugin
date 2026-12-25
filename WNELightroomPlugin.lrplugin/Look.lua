--[[----------------------------------------------------------------------------
Look.lua
Entwicklungs-Preset (.xmp) aus dem Paket lesen und zusammen mit der
Rauschreduzierung anwenden. Die Werte kommen direkt aus der Datei, deshalb
wirkt ein neues Preset sofort, ohne Neustart von Lightroom.
Reine Logik ohne Lightroom, siehe test/logic_test.lua.
------------------------------------------------------------------------------]]

local IsoRules = require 'IsoRules'

local Look = {}

Look.FILE = 'develop/WNE farbe.xmp'
Look.NAME = 'farbe'

-- Angaben über das Preset selbst, keine Einstellungen
local ABOUT = {}
for key in ([[PresetType Cluster UUID SupportsAmount SupportsAmount2 SupportsColor SupportsMonochrome
	SupportsHighDynamicRange SupportsNormalDynamicRange SupportsSceneReferred SupportsOutputReferred
	RequiresRGBTables ShowInPresets ShowInQuickActions CameraModelRestriction Copyright ContactInfo
	Version CompatibleVersion HasSettings Name ShortName SortName Group Description]]):gmatch('%S+') do ABOUT[key] = true end
-- Einstellungen, die Text bleiben, auch wenn sie wie Zahlen aussehen
local TEXT = { ProcessVersion = true, WhiteBalance = true, ToneCurveName2012 = true }
-- Regler, die bei einem unbearbeiteten Foto auf 0 stehen
local ZERO = {}
for key in ([[Exposure2012 Contrast2012 Highlights2012 Shadows2012 Whites2012 Blacks2012 Texture
	Clarity2012 Dehaze Vibrance Saturation]]):gmatch('%S+') do ZERO[#ZERO + 1] = key end

--- Einstellungen aus dem Text einer .xmp für photo:applyDevelopSettings, oder
--- nil und Grund. Was hier nicht bekannt ist (z. B. Masken, Profile), wird
--- abgelehnt statt still weggelassen.
function Look.parse(xmp)
	if type(xmp) ~= 'string' then return nil, 'Preset fehlt im Paket' end
	local head, body = xmp:match('<rdf:Description([^>]*)>(.*)</rdf:Description>')
	if not head then return nil, 'Preset unlesbar' end
	local out = {}
	for key, value in head:gmatch('crs:([%w]+)="([^"]*)"') do
		if not ABOUT[key] then
			if TEXT[key] then out[key] = value
			elseif value == 'True' or value == 'False' then out[key] = value == 'True'
			elseif value:match('^[+-]?%d+%.?%d*$') then out[key] = tonumber((value:gsub('^%+', '')))
			else return nil, 'Einstellung ' .. key .. ' wird nicht unterstützt' end
		end
	end
	local rest = body:gsub('<crs:([%w]+)>(.-)</crs:%1>', function(key, inner)
		if ABOUT[key] then return '' end
		if not key:match('^ToneCurvePV2012') then return nil end
		local points = {}
		for x, y in inner:gmatch('<rdf:li>%s*(%d+)%s*,%s*(%d+)%s*</rdf:li>') do
			points[#points + 1] = tonumber(x)
			points[#points + 1] = tonumber(y)
		end
		if #points < 4 then return nil end
		out[key] = points
		return ''
	end)
	local unknown = rest:match('<([%w]+:[%w]+)')
	if unknown then return nil, 'Einstellung ' .. unknown:gsub('^crs:', '') .. ' wird nicht unterstützt' end
	if not next(out) then return nil, 'Preset ohne Einstellungen' end
	return out
end

--- Ist das Foto noch unbearbeitet? ds: photo:getDevelopSettings()
--- Zuschnitt, Profil und Rauschreduzierung zählen nicht: die bleiben bzw.
--- kommen aus den Regeln.
function Look.untouched(ds)
	for _, key in ipairs(ZERO) do
		if (tonumber(ds[key]) or 0) ~= 0 then return false end
	end
	local wb = ds.WhiteBalance
	if wb and wb ~= 'As Shot' and wb ~= 'Auto' then return false end
	local curve = ds.ToneCurvePV2012
	if type(curve) == 'table' and #curve > 0 and table.concat(curve, ',') ~= '0,0,255,255' then return false end
	return true
end

--- Alles, was ein Klick auf ein Foto anwendet, oder nil, wenn es ausgelassen
--- wird. info wie bei IsoRules.plan. Die Rauschreduzierung rechnet schon mit der
--- Belichtung und den Tiefen des Presets. Gibt Einstellungen und zurück, ob sich
--- die Rauschreduzierung nach den Regeln ändert (dann gibt es das Stichwort).
function Look.plan(look, rules, info, ds)
	if not IsoRules.isRaw(info.fileFormat, info.path) or not Look.untouched(ds) then return nil end
	local out, after = {}, {}
	for k, v in pairs(look) do out[k] = v end
	for k, v in pairs(info) do after[k] = v end
	after.exposure = look.Exposure2012 or info.exposure
	after.shadows = look.Shadows2012 or info.shadows
	after.lum = look.LuminanceSmoothing or info.lum
	after.color = look.ColorNoiseReduction or info.color
	local p = IsoRules.plan(rules, after)
	if p.lum then out.LuminanceSmoothing = p.lum end
	if p.color then out.ColorNoiseReduction = p.color end
	return out, p.state == 'change'
end

return Look
