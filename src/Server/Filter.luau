--!strict
--[[
	Text that people type and others read.

	Roblox wants such text filtered, and at least a minute between two of them by the same person, or
	games turn into chats outside of its own chat. So there are three ways in:

		Submit        anything someone writes for others, such as announcements, titles and names of warps
		ForBroadcast  the reasons of moderators and what is logged, which don't need the minute
		Saved         text that was saved earlier and is about to be shown again

	What a scheduled event says was written once, when it was saved, so the minute doesn't count for it.

	Someone who changes servers takes the rest of the minute along. Only Dex and code that people run don't
	go through here.
]]

local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local TextService = game:GetService("TextService")

local StandIn = require("./StandIn")

--- Seconds between two texts by the same person. Not a setting on purpose, see above.
local SUBMIT_SECONDS = 60
--- Text filter requests running at the same time for one list.
local WORKERS = 10

local UNAVAILABLE = "The text could not be checked by the text filter. Try again in a moment."
local LIMITED = "Roblox is limiting text in this game right now, to one a minute from each person. Try again in a "
	.. "minute. It ends after the owner publishes an update, and the game's page on the Creator Hub says why."

local Filter = {}

--- Stands in for saved text that can't be shown.
Filter.HIDDEN = "(hidden)"

--- When people last submitted something, by user ID, so that rejoining doesn't start over.
local lastSubmit: { [number]: number } = {}
--- Until when people have to wait who left another server within the minute, in Unix time by user ID.
local travellers: MemoryStoreHashMap? = nil
--- Players that were looked up there.
local arrived: { [Player]: boolean } = {}
--- What was filtered last for each player in this server, so that the log can use it too.
local latest: { [Player]: { Text: string, Filtered: string } } = {}
--- Saved texts that passed the filter since this server started.
local checked: { [string]: string } = {}
local isMuted = function(_player: Player): boolean
	return false
end

--- Whether Roblox replaced a text by stopwatches, as it does in games that let people chat elsewhere.
local function isLimited(text: string): boolean
	local rest, count = string.gsub(text, "\u{23F1}", "")
	return count > 0 and string.match(string.gsub(rest, "\u{FE0F}", ""), "^%s*$") ~= nil
end

--- Filters text for everyone, in the name of who wrote it. Returns nil and a sentence for them when that
--- failed, in which case the text must not be shown or saved. Yields.
function Filter.ForBroadcast(author: Player, text: string): (string?, string?)
	-- The service only knows people who are here.
	local isStandIn = StandIn.Is(author)
	local from = if isStandIn then StandIn.GetPresent(author) else author
	if not from then
		return nil, UNAVAILABLE
	end
	local ok, result = pcall(function()
		return TextService:FilterStringAsync(text, from.UserId):GetNonChatStringForBroadcastAsync()
	end)
	if not ok then
		return nil, UNAVAILABLE
	elseif isLimited(result) and not isLimited(text) then
		return nil, LIMITED
	end
	if not isStandIn and author.Parent == Players then
		latest[author] = { Text = text, Filtered = result }
	end
	return result, nil
end

--- What a text became, if it was the last one that was filtered for its author.
function Filter.Recall(author: Player, text: string): string?
	local last = latest[author]
	return if last and last.Text == text then last.Filtered else nil
end

--- Finds out how much is left of a minute that began in another server. 0 without an answer. Yields.
local function secondsFromElsewhere(author: Player): number
	local map = travellers
	if not map or arrived[author] then
		return 0
	end
	arrived[author] = true
	local ok, ends = pcall(map.GetAsync, map, tostring(author.UserId))
	return if ok and type(ends) == "number" then math.clamp(ends - os.time(), 0, SUBMIT_SECONDS) else 0
end

--- Tells the servers that someone could go to next how long they have to wait. Yields.
local function sendElsewhere(userId: number)
	local map, last = travellers, lastSubmit[userId]
	local left = if last then math.ceil(SUBMIT_SECONDS - (os.clock() - last)) else 0
	if map and left > 0 then
		pcall(map.SetAsync, map, tostring(userId), os.time() + left, left)
	end
end

--- Filters text that someone wrote for others. Takes one a minute from each person, whatever it is for,
--- and none from people who are muted. Returns nil and a sentence for the author when it can't be shown.
--- Check everything else that can go wrong first, so that a mistake doesn't cost the minute. Yields.
function Filter.Submit(author: Player, text: string): (string?, string?)
	if isMuted(author) then
		return nil, "You are muted, so others can't see what you write."
	elseif StandIn.Is(author) then
		return Filter.ForBroadcast(author, text)
	end
	local now = os.clock()
	for userId, at in lastSubmit do
		if now - at >= SUBMIT_SECONDS then
			lastSubmit[userId] = nil
		end
	end
	local last = lastSubmit[author.UserId]
	if not last then
		-- Set before anything yields, so that several commands in one line can't share a minute.
		lastSubmit[author.UserId] = now
		local left = secondsFromElsewhere(author)
		if left > 0 then
			last = os.clock() - (SUBMIT_SECONDS - left)
			lastSubmit[author.UserId] = last
		end
	end
	if last then
		local left = math.ceil(SUBMIT_SECONDS - (os.clock() - last))
		return nil, `Roblox allows one text for others a minute. You can send the next one in {left} s.`
	end
	local filtered, problem = Filter.ForBroadcast(author, text)
	if not filtered then
		Filter.TakeBack(author)
	end
	return filtered, problem
end

--- Gives the minute back after Submit, when the text reached nobody after all.
function Filter.TakeBack(author: Player)
	if not StandIn.Is(author) then
		lastSubmit[author.UserId] = nil
	end
end

--- Filters saved texts again, as what the filter lets through changes. Each is checked once in this server,
--- in the name of the first reader, because their authors may not be here. Returns what to show for each
--- text. Those that couldn't be checked are missing. Yields.
function Filter.Saved(reader: Player, texts: { string }): { [string]: string }
	local shown: { [string]: string } = {}
	local waiting: { string } = {}
	for _, text in texts do
		if checked[text] then
			shown[text] = checked[text]
		elseif not table.find(waiting, text) then
			table.insert(waiting, text)
		end
	end

	local nextIndex, running = 1, 0
	for _ = 1, math.min(WORKERS, #waiting) do
		running += 1
		task.spawn(function()
			while nextIndex <= #waiting do
				local text = waiting[nextIndex]
				nextIndex += 1
				checked[text] = Filter.ForBroadcast(reader, text) or checked[text]
				shown[text] = checked[text]
			end
			running -= 1
		end)
	end
	while running > 0 do
		task.wait()
	end
	return shown
end

--- Features/Moderation/Server/Moderation says who is muted, since it needs the filter itself.
function Filter.Start(muted: (player: Player) -> boolean)
	isMuted = muted
	if game.GameId ~= 0 then
		travellers = MemoryStoreService:GetHashMap("KeystoneTexts")
	end
	local sending = 0
	game:BindToClose(function()
		while sending > 0 do
			task.wait()
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		arrived[player] = nil
		sending += 1
		task.spawn(function()
			sendElsewhere(player.UserId)
			sending -= 1
		end)
		-- Deferred, because the log may still want it.
		task.defer(function()
			latest[player] = nil
		end)
	end)
end

return Filter
