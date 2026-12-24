--!strict
--[[
	Puts away the extra ones when somebody holds several tools at once, which Roblox doesn't allow by itself.

	In an experience that lets people do so, Calibration learns that and nothing happens.
]]

local Players = game:GetService("Players")

local Calibration = require(script.Parent.Calibration)
local Score = require(script.Parent.Score)

local Tools = {}

--- Seconds between two looks. Changing tools takes a moment in which there can be two.
local INTERVAL = 0.5
--- Seconds after which holding them is another incident.
local REPEAT_AFTER = 30

type Held = { [Instance]: boolean }

--- What each player held at the last look.
local held: { [Player]: Held } = {}
local lastIncidents: { [Player]: number } = {}

local function look(player: Player)
	local character = player.Character
	if not character or not character:FindFirstChildWhichIsA("Tool") then
		-- Nearly everyone, nearly always.
		held[player] = nil
		return
	end
	local before = held[player]
	local now: Held = {}
	--- Those that were there both times, the one that was taken out last at the end.
	local stayed: { Tool } = {}
	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			now[child] = true
			if before and before[child] then
				table.insert(stayed, child)
			end
		end
	end
	held[player] = now
	if #stayed < 2 or os.clock() - (lastIncidents[player] or -math.huge) < REPEAT_AFTER then
		return
	end

	local counts = Score.Add({
		Player = player,
		Check = "Tools",
		Strength = 1,
		Numbers = { #stayed },
		At = os.clock(),
	})
	local backpack = player:FindFirstChildOfClass("Backpack")
	if counts and backpack and Calibration.Allows("Tools", "correct") then
		for index = 1, #stayed - 1 do
			stayed[index].Parent = backpack
		end
	else
		lastIncidents[player] = os.clock()
	end
end

--- Starts watching characters for tools.
function Tools.Start()
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			held[player] = nil
			lastIncidents[player] = nil
		end)
	end)
	task.spawn(function()
		while true do
			task.wait(INTERVAL)
			for _, player in Players:GetPlayers() do
				look(player)
			end
		end
	end)
end

return Tools
