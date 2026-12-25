--[[----------------------------------------------------------------------------
Init.lua
Läuft beim Start von Lightroom: prüft im Hintergrund auf neue Presets und eine
neue Plugin-Version (siehe Start.lua) und blendet auf Wunsch die Leiste ein. Ohne Internet oder bei Fehlern still.
------------------------------------------------------------------------------]]

local LrApplication = import 'LrApplication'
local LrDialogs = import 'LrDialogs'
local LrPrefs = import 'LrPrefs'
local LrTasks = import 'LrTasks'

local Files = require 'Files'
local Panel = require 'Panel'
local Start = require 'Start'

-- Leiste einblenden, sobald der Katalog antwortet, spätestens nach einer halben
-- Minute; dann zeigt sie selbst, was nicht geht
local function showPanel()
	for _ = 1, 30 do
		LrTasks.sleep(1)
		if LrTasks.pcall(function() LrApplication.activeCatalog():getTargetPhotos() end) then break end
	end
	local ok, err = LrTasks.pcall(Panel.open)
	if not ok then LrDialogs.message('Die Leiste ließ sich beim Start nicht einblenden', tostring(err), 'warning') end
end

LrTasks.startAsyncTask(function()
	LrTasks.pcall(Files.adoptOldData)
	if LrPrefs.prefsForPlugin().panelAtStart and Panel.available() then LrTasks.startAsyncTask(showPanel) end
	-- Lightroom erst in Ruhe starten lassen
	LrTasks.sleep(Start.DELAY)
	local ok, notice, pkg = LrTasks.pcall(Start.check)
	if ok and notice then Start.show(notice, pkg) end
end)
