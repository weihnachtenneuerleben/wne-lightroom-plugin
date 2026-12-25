--[[----------------------------------------------------------------------------
Stories.lua
Fotos Stories zuweisen: Jede Story ist ein Satz Stichwörter. Ein Foto kann zu
mehreren gehören. Welche es gibt, steht in einer Textdatei (stories.txt).
------------------------------------------------------------------------------]]

local Stories = {}

local function trim(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end

--- "a, B" als Menge { a = true, b = true }
local function wordSet(text)
	local set = {}
	for w in tostring(text or ''):gmatch('[^,]+') do set[trim(w):lower()] = true end
	return set
end

--- Liste { name, words, group } aus dem Text, oder nil und Grund
function Stories.parse(text)
	if type(text) ~= 'string' then return nil, 'stories.txt fehlt' end
	local out, names, n, group = {}, {}, 0, ''
	for line in (text:gsub('^\239\187\191', '') .. '\n'):gmatch('([^\r\n]*)\r?\n') do
		n = n + 1
		local l = trim(line)
		local heading = l:match('^%[([^%]|]+)%]$')
		if heading then
			group = trim(heading)
		elseif l ~= '' and l:sub(1, 1) ~= '#' then
			local name, list = l:match('^([^|]+)|([^|]+)$')
			local words, seen = {}, {}
			for part in (list or ''):gmatch('[^,]+') do
				local w = trim(part)
				if w ~= '' and not seen[w:lower()] then
					words[#words + 1], seen[w:lower()] = w, true
				end
			end
			if #words == 0 then return nil, 'stories.txt Zeile ' .. n .. ' unlesbar' end
			name = trim(name)
			if names[name] then return nil, 'stories.txt Zeile ' .. n .. ': ' .. name .. ' gibt es doppelt' end
			names[name] = true
			out[#out + 1] = { name = name, words = words, group = group }
		end
	end
	-- sonst wäre eine Story mit der anderen schon halb zugewiesen
	for _, a in ipairs(out) do
		for _, b in ipairs(out) do
			if a ~= b and wordSet(table.concat(b.words, ','))[a.words[1]:lower()] then
				return nil, 'stories.txt: ' .. a.words[1] .. ' gehört zu ' .. a.name .. ' und ' .. b.name
			end
		end
	end
	return out
end

local function has(story, set) return set[story.words[1]:lower()] == true end

--- Stichwörter je Foto als Text, in der Reihenfolge von photos
function Stories.read(catalog, photos)
	local fmt = catalog:batchGetFormattedMetadata(photos, { 'keywordTags' })
	local tags = {}
	for i, p in ipairs(photos) do tags[i] = (fmt[p] or {}).keywordTags or '' end
	return tags
end

--- Wie viele Fotos je Story, und wie viele ohne Story. tags: Stories.read
function Stories.count(stories, tags)
	local counts, none = {}, 0
	for i = 1, #stories do counts[i] = 0 end
	for _, t in ipairs(tags) do
		local set, any = wordSet(t), false
		for i, s in ipairs(stories) do
			if has(s, set) then counts[i], any = counts[i] + 1, true end
		end
		if not any then none = none + 1 end
	end
	return counts, none
end

--- Was ein Klick ändert: Haben alle Fotos die Story, wird sie entfernt, sonst
--- bekommen sie alle. Gibt 'add' oder 'remove' und je Foto die Stichwörter
--- zurück (nil = Foto bleibt). Was eine andere Story des Fotos braucht, bleibt.
--- keep: nur ergänzen, nie entfernen
function Stories.plan(stories, story, tags, keep)
	local sets, all = {}, #tags > 0 and not keep
	for i, t in ipairs(tags) do
		sets[i] = wordSet(t)
		if not has(story, sets[i]) then all = false end
	end
	local out = {}
	for i, set in ipairs(sets) do
		local needed = {}
		if all then
			for _, s in ipairs(stories) do
				if s ~= story and has(s, set) then
					for _, w in ipairs(s.words) do needed[w:lower()] = true end
				end
			end
		end
		local words = {}
		for _, w in ipairs(story.words) do
			local key = w:lower()
			if all and set[key] and not needed[key] or not all and not set[key] then words[#words + 1] = w end
		end
		if #words > 0 then out[i] = words end
	end
	return all and 'remove' or 'add', out
end

--- Story für die Fotos an- oder ausschalten, ein Rückgängig-Schritt.
--- Gibt 'add' oder 'remove' und die Anzahl geänderter Fotos zurück.
function Stories.toggle(catalog, photos, stories, story, keep)
	local what, changes = Stories.plan(stories, story, Stories.read(catalog, photos), keep)
	local n = 0
	if not next(changes) then return what, n end
	catalog:withWriteAccessDo('Story: ' .. story.name, function()
		local keywords = {}
		if what == 'add' then
			for _, w in ipairs(story.words) do keywords[w] = catalog:createKeyword(w, {}, true, nil, true) end
		end
		for i, photo in ipairs(photos) do
			local words = changes[i]
			if words and what == 'add' then
				for _, w in ipairs(words) do photo:addKeyword(keywords[w]) end
				n = n + 1
			elseif words then
				local drop = wordSet(table.concat(words, ','))
				for _, k in ipairs(photo:getRawMetadata('keywords') or {}) do
					if drop[k:getName():lower()] then photo:removeKeyword(k) end
				end
				n = n + 1
			end
		end
	end, { timeout = 300 })
	return what, n
end

--- Story allen Fotos geben, ohne je etwas zu entfernen. Gibt zurück, ob sie
--- danach wirklich alle haben (Lightroom kann beschäftigt sein).
function Stories.ensure(catalog, photos, stories, story)
	Stories.toggle(catalog, photos, stories, story, true)
	return next((select(2, Stories.plan(stories, story, Stories.read(catalog, photos), true)))) == nil
end

return Stories
