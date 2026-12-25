--[[----------------------------------------------------------------------------
Init.lua
Läuft beim Start von Lightroom: prüft im Hintergrund auf neue Presets und eine
neue Plugin-Version (siehe Start.lua) und blendet auf Wunsch die Leiste ein. Ohne Internet oder bei Fehlern still.
------------------------------------------------------------------------------]]

local LrPrefs = import 'LrPrefs'
local LrTasks = import 'LrTasks'

local Files = require 'Files'
local Panel = require 'Panel'
local Start = require 'Start'

LrTasks.startAsyncTask(function()
	LrTasks.pcall(Files.adoptOldData)
	-- Lightroom erst in Ruhe starten lassen
	LrTasks.sleep(Start.DELAY)
	if LrPrefs.prefsForPlugin().panelAtStart and Panel.available() then LrTasks.pcall(Panel.open) end
	local ok, notice, pkg = LrTasks.pcall(Start.check)
	if ok and notice then Start.show(notice, pkg) end
end)
