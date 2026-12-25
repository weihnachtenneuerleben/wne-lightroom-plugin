--[[----------------------------------------------------------------------------
Init.lua
Läuft beim Start von Lightroom: prüft im Hintergrund auf neue Presets und eine
neue Plugin-Version (siehe Start.lua). Ohne Internet oder bei Fehlern still.
------------------------------------------------------------------------------]]

local LrTasks = import 'LrTasks'

local Start = require 'Start'

LrTasks.startAsyncTask(function()
	-- Lightroom erst in Ruhe starten lassen
	LrTasks.sleep(Start.DELAY)
	local ok, notice, pkg = LrTasks.pcall(Start.check)
	if ok and notice then Start.show(notice, pkg) end
end)
