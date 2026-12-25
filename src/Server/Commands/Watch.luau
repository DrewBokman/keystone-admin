--!strict
--[[
	Tools for watching players. Only the person who uses one sees anything of it: the marks are
	drawn on their device, from what this server sends to them alone.
]]

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Effects = require(Server.Effects)
local Format = require(Server.Format)
local Moderation = require(Server.Services.Moderation)
local Paths = require(Server.Services.Paths)
local Permissions = require(Server.Permissions)
local Queries = require(Server.Queries)
local Readings = require(Server.Services.Readings)
local Registry = require(Server.Registry)
local Visibility = require(Server.Services.Visibility)
local Watching = require(Server.Services.Watching)

type Context = Registry.Context

--- Seconds between rough positions of people who may be too far away to be loaded.
local POSITION_INTERVAL = 1
--- Seconds between looks at the sizes of parts.
local SIZE_INTERVAL = 1
--- Seconds between pieces of a path that is being drawn.
local PATH_INTERVAL = 0.5
--- Seconds between role checks for effects that need nothing else from the server.
local IDLE_INTERVAL = 2

--- An answer about someone is reused for this long, so asking faster gives nothing new.
local READING_SECONDS = 0.2
--- Seconds before warnings are loaded again.
local WARNINGS_SECONDS = 60

local STYLES = { "full", "box", "outline", "names" }

--- Selectors that go on including people who join.
local FOLLOWS: { [string]: boolean } = { all = true, others = true }

--- Who to watch: user IDs, or nil for everyone else, now and later. The last result says it in words.
--- Fails with the problem when it would only be the person who asks.
local function readSubjects(context: Context, players: { Player }, problem: string): ({ number }?, string)
	local others: { Player } = {}
	local userIds: { number } = {}
	for _, player in players do
		if player ~= context.Executor then
			table.insert(others, player)
			table.insert(userIds, player.UserId)
		end
	end
	if FOLLOWS[string.lower(context.Typed[1] or "")] then
		-- Without naming those who are hidden from the viewer.
		for index = #others, 1, -1 do
			if not Visibility.CanFind(context.Executor, others[index]) then
				table.remove(others, index)
			end
		end
		return nil, if #others > 0 then `{Format.Players(others)}, and whoever joins` else "whoever joins"
	elseif #others == 0 then
		context:Fail(problem)
	end
	return userIds, Format.Players(others)
end

--- Fails when the player is hidden from the one who asks.
local function requireFindable(context: Context, target: Player, verb: string)
	if not Visibility.CanFind(context.Executor, target) then
		context:Fail(`You can't {verb} {target.DisplayName} right now.`)
	end
end

--- The command that ends an effect for the person who uses it.
local function ending(
	name: string,
	effect: string,
	description: string,
	reply: string,
	missing: string
): Registry.Definition
	return {
		Name = name,
		Category = "Camera",
		Description = description,
		Undo = { "Watching" },
		Run = function(context: Context)
			if not Watching.Stop(context.Executor, effect) then
				context:Fail(missing)
			end
			return reply
		end,
	}
end

------------------------------------------------------------------------------------------- inspecting

--- What inspecting someone needs to remember between questions.
type Inspection = {
	Target: Player,
	Root: BasePart?,
	Position: Vector3,
	At: number,
	Speed: number,
	Warnings: number?,
	WarningsAt: number,
	--- The latest answer.
	Reading: { [string]: any }?,
}

local inspections: { [Player]: Inspection } = {}

local function loadWarnings(viewer: Player, inspection: Inspection)
	if not Permissions.Has(viewer, "moderation.warnings") then
		inspection.Warnings = nil
		return
	end
	if os.clock() - inspection.WarningsAt < WARNINGS_SECONDS then
		return
	end
	inspection.WarningsAt = os.clock()
	task.spawn(function()
		local ok, record = Moderation.GetRecord(inspection.Target.UserId)
		if ok then
			inspection.Warnings = #record.Warnings
		end
	end)
end

--- Names of the effects Keystone has given someone, without those that are nobody's business.
local function listEffects(player: Player): { string }
	local names: { string } = {}
	for _, name in Effects.GetNames(player) do
		-- "InfiniteJump" is shown as "Infinite jump".
		local spaced = string.gsub(name, "(%l)(%u)", "%1 %2")
		table.insert(names, string.sub(spaced, 1, 1) .. string.lower(string.sub(spaced, 2)))
	end
	table.sort(names)
	return names
end

local function read(inspection: Inspection): { [string]: any }
	local target = inspection.Target
	local reading: { [string]: any } = {
		UserId = target.UserId,
		Ping = math.round(target:GetNetworkPing() * 1000),
		Effects = listEffects(target),
		Warnings = inspection.Warnings,
	}
	local parts = Characters.Get(target)
	if not parts then
		inspection.Root = nil
		return reading
	end

	-- From one position to the next, which also shows movement that bypasses physics.
	local now = os.clock()
	local position = parts.Root.Position
	if inspection.Root == parts.Root then
		local moved = position - inspection.Position
		inspection.Speed = Vector3.new(moved.X, 0, moved.Z).Magnitude / (now - inspection.At)
	else
		local velocity = parts.Root.AssemblyLinearVelocity
		inspection.Speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	end
	inspection.Root, inspection.Position, inspection.At = parts.Root, position, now

	local humanoid = parts.Humanoid
	local tool = parts.Character:FindFirstChildOfClass("Tool")
	reading.Body = {
		Speed = inspection.Speed,
		Height = Readings.HeightOverGround(parts, Readings.SolidParams()),
		Health = humanoid.Health,
		MaxHealth = humanoid.MaxHealth,
		State = humanoid:GetState().Name,
		Tool = if tool then tool.Name else nil,
		WalkSpeed = humanoid.WalkSpeed,
		JumpPower = if humanoid.UseJumpPower then humanoid.JumpPower else nil,
		JumpHeight = if humanoid.UseJumpPower then nil else humanoid.JumpHeight,
	}
	return reading
end

--[[
	Query "inspect"

	Params: none. It is about the player that the reader inspects, and refuses without one.

	Returns:
		UserId, Ping in milliseconds
		Effects   names of the Keystone effects they have
		Warnings  how many they have. Missing until loaded, and for readers who may not see warnings
		Body      missing without a living character:
			Speed      studs per second over the ground, measured from where they were
			Height     studs over the ground, or missing with nothing below
			Health, MaxHealth, State, WalkSpeed
			JumpPower or JumpHeight, whichever the character uses
			Tool       name of what they hold, or missing
]]
Queries.Define("inspect", {
	Permission = function()
		local command = Registry.Find("inspect")
		return if command then command.Permission else nil
	end,
	Read = function(viewer)
		local inspection = inspections[viewer]
		if not inspection then
			return {}
		end
		local isFresh = inspection.Root and os.clock() - inspection.At < READING_SECONDS
		local reading = if isFresh then inspection.Reading else nil
		if not reading then
			reading = read(inspection)
			inspection.Reading = reading
		end
		return reading
	end,
})

local function startInspecting(viewer: Player, target: Player)
	local inspection: Inspection = {
		Target = target,
		Position = Vector3.zero,
		At = 0,
		Speed = 0,
		WarningsAt = -math.huge,
	}
	Watching.Stop(viewer, "Inspect")
	inspections[viewer] = inspection
	Watching.Start(viewer, {
		Effect = "Inspect",
		Command = "inspect",
		Params = { UserId = target.UserId },
		Target = target,
		Interval = IDLE_INTERVAL,
		Tick = function()
			loadWarnings(viewer, inspection)
		end,
		OnEnd = function()
			if inspections[viewer] == inspection then
				inspections[viewer] = nil
			end
		end,
		Again = function()
			startInspecting(viewer, target)
		end,
	})
end

local function inspect(context: Context, target: Player): string
	requireFindable(context, target, "inspect")
	startInspecting(context.Executor, target)
	return `Inspecting {target.DisplayName}. Use uninspect to stop.`
end

---------------------------------------------------------------------------------------------- tracing

local function startTracing(viewer: Player, target: Player, seconds: number)
	local path = Paths.Follow(target)
	--- Number of the last point that was sent.
	local sent = 0
	Watching.Start(viewer, {
		Effect = "Trace",
		Command = "trace",
		Params = { UserId = target.UserId, Seconds = seconds },
		Target = target,
		Interval = PATH_INTERVAL,
		Tick = function(watch)
			local now = os.clock()
			local positions: { Vector3 } = {}
			local ages: { number } = {}
			local kinds: { string } = {}
			for index = math.max(1, sent - path.Dropped + 1), #path.Points do
				local point = path.Points[index]
				if now - point.At <= seconds then
					table.insert(positions, point.Position)
					table.insert(ages, now - point.At)
					table.insert(kinds, point.Kind)
				end
			end
			sent = path.Dropped + #path.Points
			Watching.Send(watch, { Positions = positions, Ages = ages, Kinds = table.concat(kinds) })
		end,
		OnEnd = function()
			Paths.Release(path)
		end,
		Again = function()
			startTracing(viewer, target, seconds)
		end,
	})
end

local function trace(context: Context, target: Player, seconds: number): string
	requireFindable(context, target, "trace")
	startTracing(context.Executor, target, seconds)
	return `Tracing {target.DisplayName}. Use untrace to stop.`
end

--------------------------------------------------------------------------------------------- hitboxes

--- A tick that sends the sizes of parts, but only what changed since the last one.
local function createSizeTick(): (watch: Watching.Watch) -> ()
	local known: { [number]: { [string]: Readings.PartSize } } = {}
	return function(watch)
		local changes: { { UserId: number, Parts: { [string]: Readings.PartSize } } } = {}
		local present: { [number]: { [string]: Readings.PartSize } } = {}
		for _, player in Watching.GetSubjects(watch) do
			local before = known[player.UserId] or {}
			local current = table.clone(before)
			local changed: { [string]: Readings.PartSize } = {}
			for name, size in Readings.BodySizes(player) do
				local old = before[name]
				if not old or old.Size ~= size.Size or old.Enlarged ~= size.Enlarged then
					current[name], changed[name] = size, size
				end
			end
			present[player.UserId] = current
			if next(changed) then
				table.insert(changes, { UserId = player.UserId, Parts = changed })
			end
		end
		known = present
		if #changes > 0 then
			Watching.Send(watch, changes)
		end
	end
end

--------------------------------------------------------------------------------------------- commands

local definitions: { Registry.Definition } = {
	{
		Name = "track",
		Category = "Camera",
		Description = "Marks players with an outline, their name and how far away they are, and points to those out of view. Only you see it.",
		Args = {
			{ Name = "players", Type = "players", Scope = "any" },
		},
		Undo = { "Watching" },
		Run = function(context: Context, players: { Player })
			local userIds, names =
				readSubjects(context, players, "You can't track yourself. Choose someone else.")
			Watching.Start(context.Executor, {
				Effect = "Track",
				Command = "track",
				Params = { UserIds = userIds },
				IsGroup = true,
				Interval = POSITION_INTERVAL,
				Tick = Watching.SendPositions,
			})
			return `Tracking {names}. Use untrack to stop.`
		end,
	},
	ending(
		"untrack",
		"Track",
		"Removes the marks from tracked players.",
		"Stopped tracking.",
		"You aren't tracking anyone."
	),
	{
		Name = "esp",
		Category = "Camera",
		Description = "Shows everyone else, or the players you name, through walls with their name, health, tool and distance. Only you see it.",
		Args = {
			{ Name = "players", Type = "players", Default = "others", Scope = "any" },
			{ Name = "style", Type = "option", Options = STYLES, Default = "full" },
		},
		Undo = { "Watching" },
		Run = function(context: Context, players: { Player }, style: string)
			local userIds, names =
				readSubjects(context, players, "ESP doesn't show yourself. Choose someone else.")
			Watching.Start(context.Executor, {
				Effect = "Esp",
				Command = "esp",
				Params = { UserIds = userIds, Style = style },
				IsGroup = true,
				Interval = POSITION_INTERVAL,
				Tick = Watching.SendPositions,
			})
			return `ESP is on for {names}. Use unesp to stop.`
		end,
	},
	ending("unesp", "Esp", "Stops showing players through walls.", "Stopped ESP.", "ESP isn't on."),
	{
		Name = "inspect",
		Category = "Camera",
		Description = "Shows a small card with a player's speed, height, health, ping and more, as the server sees them.",
		Args = {
			{ Name = "player", Type = "player", Scope = "any" },
		},
		Undo = { "Watching" },
		Run = inspect,
	},
	ending(
		"uninspect",
		"Inspect",
		"Closes the card of inspect.",
		"Stopped inspecting.",
		"You aren't inspecting anyone."
	),
	{
		Name = "trace",
		Category = "Camera",
		Description = "Draws the path a player takes, to spot flying, teleporting and walking through walls. Only you see it.",
		Args = {
			{ Name = "player", Type = "player", Scope = "any" },
			{
				Name = "seconds",
				Type = "integer",
				Description = "How much of the path stays visible",
				Default = "30",
				Min = 5,
				Max = Paths.MAX_SECONDS,
			},
		},
		Undo = { "Watching" },
		Run = trace,
	},
	ending(
		"untrace",
		"Trace",
		"Removes the path drawn by trace.",
		"Stopped tracing.",
		"You aren't tracing anyone."
	),
	{
		Name = "hitboxes",
		Category = "Camera",
		Description = "Shows the real size of everyone else's body parts, or of the players you name, and which ones are enlarged. Only you see it.",
		Args = {
			{ Name = "players", Type = "players", Default = "others", Scope = "any" },
		},
		Undo = { "Watching" },
		Run = function(context: Context, players: { Player })
			local userIds, names =
				readSubjects(context, players, "Your own hitboxes aren't shown. Choose someone else.")
			Watching.Start(context.Executor, {
				Effect = "Hitboxes",
				Command = "hitboxes",
				Params = { UserIds = userIds },
				IsGroup = true,
				Interval = SIZE_INTERVAL,
				Tick = createSizeTick(),
			})
			return `Showing the hitboxes of {names}. Use unhitboxes to stop.`
		end,
	},
	ending(
		"unhitboxes",
		"Hitboxes",
		"Stops showing hitboxes.",
		"Stopped showing hitboxes.",
		"Hitboxes aren't shown."
	),
	{
		Name = "xray",
		Category = "Camera",
		Description = "Makes the map see-through on your own screen. Terrain stays as it is.",
		Args = {
			{
				Name = "transparency",
				Type = "number",
				Description = "How see-through, 1 being invisible",
				Default = "0.7",
				Min = 0.1,
				Max = 1,
			},
		},
		Undo = { "Watching" },
		Run = function(context: Context, transparency: number)
			Watching.Start(context.Executor, {
				Effect = "Xray",
				Command = "xray",
				Params = { Transparency = transparency },
				Interval = IDLE_INTERVAL,
			})
			return "You can see through the map. Use unxray to stop."
		end,
	},
	ending(
		"unxray",
		"Xray",
		"Makes the map solid on your screen again.",
		"The map is solid again.",
		"Xray isn't on."
	),
}

return definitions
