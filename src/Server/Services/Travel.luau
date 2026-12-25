--!strict
--[[
	Moving players, within this server and to other places.

	Groups are spread out so nobody lands inside a wall, a drop or someone else. Where each
	player stood before is remembered, which is what ;return uses.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local Workspace = game:GetService("Workspace")

local Characters = require(script.Parent.Parent.Characters)
local Network = require(script.Parent.Parent.Network)
local Places = require(script.Parent.Parent.Places)
local Signal = require(script.Parent.Parent.Parent.Shared.Signal)

--- Earlier positions remembered for each player.
local HISTORY_LENGTH = 10
--- Studs between people who arrive together, and from the person they are sent to.
local SPACING = 4
local MAX_RINGS = 8
--- How far below a spot the floor may be. Lower than this counts as a drop.
local MAX_DROP = 12
--- Longest wait for a destination to stream in, in seconds.
local STREAM_TIMEOUT = 3
--- Studs around somebody that are always streamed in for them. Scripts may not read what a place has set, and Roblox
--- recommends at least this.
local ALWAYS_THERE = 64
--- Roblox's limit for one teleport between places.
local MAX_GROUP = 50

local FAILURES: { [Enum.TeleportResult]: string } = {
	[Enum.TeleportResult.GameNotFound] = "the server or place was not found",
	[Enum.TeleportResult.GameEnded] = "the server has closed",
	[Enum.TeleportResult.GameFull] = "the server is full",
	[Enum.TeleportResult.Unauthorized] = "they are not allowed to join it",
	[Enum.TeleportResult.Flooded] = "there were too many teleports at once",
	[Enum.TeleportResult.IsTeleporting] = "they are already being teleported",
}

local Travel = {
	--- Fires after a command has moved somebody in this server.
	Sent = Signal.new() :: Signal.Signal<Player>,
}

local history: { [Player]: { CFrame } } = {}
--- Who to tell when a player's teleport to another place fails.
local senders: { [Player]: Player } = {}
--- What handles that instead, for those that have something of their own.
local onFailed: { [Player]: (reason: string) -> () } = {}

--- The same position and heading without any tilt, so people arrive standing up.
function Travel.Level(cframe: CFrame): CFrame
	local look = cframe.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then
		return CFrame.new(cframe.Position)
	end
	return CFrame.lookAlong(cframe.Position, flat.Unit)
end

--- Finds spots for people around an anchor, which should already be level.
--- When the anchor is occupied they stand around it and face it. Otherwise the first stands
--- on it and everyone looks the way it does.
function Travel.FindSpots(anchor: CFrame, count: number, occupied: boolean): { CFrame }
	local origin = anchor.Position
	local params = RaycastParams.new()
	params.RespectCanCollide = true
	params.FilterType = Enum.RaycastFilterType.Exclude
	local characters = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(characters, player.Character)
		end
	end
	params.FilterDescendantsInstances = characters

	local down = Vector3.new(0, -MAX_DROP, 0)
	local floor = Workspace:Raycast(origin, down, params)

	local spots: { CFrame } = if occupied then {} else { anchor }
	for ring = 1, MAX_RINGS do
		local radius = ring * SPACING
		local places = ring * 6
		for index = 0, places - 1 do
			if #spots >= count then
				return spots
			end
			-- Starts in front and alternates between the two sides.
			local step = if index % 2 == 0 then index / 2 else -(index + 1) / 2
			local angle = step * 2 * math.pi / places
			local direction = (anchor * CFrame.Angles(0, angle, 0)).LookVector
			if Workspace:Raycast(origin, direction * (radius + SPACING / 2), params) then
				continue
			end

			local position = origin + direction * radius
			if floor then
				local ground = Workspace:Raycast(position, down, params)
				if not ground then
					continue
				end
				position =
					Vector3.new(position.X, ground.Position.Y + origin.Y - floor.Position.Y, position.Z)
			end
			local look = if occupied then -direction else anchor.LookVector
			table.insert(spots, CFrame.lookAlong(position, look))
		end
	end

	-- Too cramped. Overlapping characters push each other apart, a wall would trap them.
	local found = math.max(#spots, 1)
	spots[1] = spots[1] or anchor
	while #spots < count do
		table.insert(spots, spots[(#spots % found) + 1])
	end
	return spots
end

--- Asks for destinations to be streamed in before anyone moves there. Yields for a few
--- seconds at most, and not at all without streaming.
function Travel.Load(destinations: { [Player]: Vector3 })
	if not Workspace.StreamingEnabled then
		return
	end
	local waiting = 0
	for player, position in destinations do
		local parts = Characters.Get(player)
		if parts and (parts.Root.Position - position).Magnitude > ALWAYS_THERE then
			waiting += 1
			task.spawn(function()
				-- Only affects how smooth the arrival is, so a failure is not worth reporting.
				pcall(player.RequestStreamAroundAsync, player, position, STREAM_TIMEOUT)
				waiting -= 1
			end)
		end
	end
	local deadline = os.clock() + STREAM_TIMEOUT
	while waiting > 0 and os.clock() < deadline do
		task.wait()
	end
end

local function move(player: Player, destination: CFrame): boolean
	local parts = Characters.Get(player)
	if not parts then
		return false
	end
	local previous = Travel.Level(parts.Root.CFrame)
	if not Characters.Teleport(player, destination) then
		return false
	end
	local past = history[player] or {}
	history[player] = past
	table.insert(past, previous)
	if #past > HISTORY_LENGTH then
		table.remove(past, 1)
	end
	Travel.Sent:Fire(player)
	return true
end

export type Outcome = {
	Moved: { Player },
	--- Players without a living character.
	Missing: { Player },
}

--- Moves players to an anchor. The anchor is asked for again once the area has loaded, since
--- a person may have walked on. Returns nil when it is gone by then. Yields.
function Travel.Send(players: { Player }, getAnchor: () -> CFrame?, occupied: boolean): Outcome?
	local anchor = getAnchor()
	if anchor then
		local destinations: { [Player]: Vector3 } = {}
		for _, player in players do
			destinations[player] = anchor.Position
		end
		Travel.Load(destinations)
		anchor = getAnchor()
	end
	if not anchor then
		return nil
	end

	local outcome: Outcome = { Moved = {}, Missing = {} }
	local spots = Travel.FindSpots(Travel.Level(anchor), #players, occupied)
	for _, player in players do
		if move(player, spots[#outcome.Moved + 1]) then
			table.insert(outcome.Moved, player)
		else
			table.insert(outcome.Missing, player)
		end
	end
	return outcome
end

--- Lets two players trade places. When one of them has no living character, nobody moves and those
--- without one are returned. Yields while the places load, and calls check right before anyone moves,
--- which can raise an error to stop it.
function Travel.Swap(first: Player, second: Player, check: () -> ()): { Player }
	local one, other = Characters.Get(first), Characters.Get(second)
	if one and other then
		Travel.Load({ [first] = other.Root.Position, [second] = one.Root.Position })
		one, other = Characters.Get(first), Characters.Get(second)
	end
	check()
	if one and other then
		local place, otherPlace = Travel.Level(one.Root.CFrame), Travel.Level(other.Root.CFrame)
		move(first, otherPlace)
		move(second, place)
		return {}
	end
	local missing: { Player } = {}
	for _, player in { first, second } do
		if not Characters.Get(player) then
			table.insert(missing, player)
		end
	end
	return missing
end

--- Moves players back to where they were before their last teleport. Used again, it goes
--- one teleport further back. Also returns those who were never teleported. Yields.
function Travel.GoBack(players: { Player }): (Outcome, { Player })
	local outcome: Outcome = { Moved = {}, Missing = {} }
	local unmoved: { Player } = {}
	local destinations: { [Player]: Vector3 } = {}
	for _, player in players do
		local past = history[player]
		if past and #past > 0 then
			destinations[player] = past[#past].Position
		end
	end
	Travel.Load(destinations)

	for _, player in players do
		local past = history[player]
		if not past or #past == 0 then
			table.insert(unmoved, player)
		elseif Characters.Teleport(player, past[#past]) then
			table.remove(past)
			table.insert(outcome.Moved, player)
			Travel.Sent:Fire(player)
		else
			table.insert(outcome.Missing, player)
		end
	end
	return outcome, unmoved
end

--- Sends players to a place. Returns false and a reason when it could not be started.
--- Later failures are reported to the sender and leave the player here, or go to a function that gets the reason, such as
--- "the server is full". Yields.
function Travel.ToPlace(
	sender: Player,
	players: { Player },
	placeId: number,
	options: TeleportOptions?,
	failed: ((reason: string) -> ())?
): (boolean, string?)
	if RunService:IsStudio() then
		return false, "Teleporting to a place does not work in Studio."
	end

	-- Roblox only keeps groups together within one experience.
	local groupSize = if #players > 1 and Places.IsOwn(placeId) then MAX_GROUP else 1
	for first = 1, #players, groupSize do
		local group = {}
		for index = first, math.min(first + groupSize - 1, #players) do
			local player = players[index]
			if player.Parent == Players then
				senders[player] = sender
				onFailed[player] = failed :: any
				table.insert(group, player)
			end
		end
		if #group == 0 then
			continue
		end
		local ok, problem = pcall(function()
			TeleportService:TeleportAsync(placeId, group, options)
		end)
		if not ok then
			warn(`[Keystone] Teleport to place {placeId} failed: {problem}`)
			return false,
				"Roblox refused the teleport. Check that the place is public and that this "
					.. "experience allows teleports to other experiences."
		end
	end
	return true, nil
end

TeleportService.TeleportInitFailed:Connect(function(player, result)
	local sender, failed = senders[player], onFailed[player]
	senders[player], onFailed[player] = nil, nil
	if failed then
		failed(FAILURES[result] or "Roblox could not start the teleport")
		return
	elseif not sender then
		return
	end
	local name = if sender == player then "You" else player.DisplayName
	local reason = FAILURES[result] or "Roblox could not start the teleport"
	if sender == player then
		reason = string.gsub(reason, "^they are", "you are")
	end
	Network.Toast(sender, `{name} could not be teleported: {reason}.`, "error")
end)

Players.PlayerRemoving:Connect(function(player)
	history[player] = nil
	senders[player], onFailed[player] = nil, nil
end)

return Travel
