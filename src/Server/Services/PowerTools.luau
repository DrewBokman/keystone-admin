--!strict
--[[
	What every tool has in common that Keystone hands out itself and that does something the server decides, such as the
	lightning staff, the gravity gun, the freeze ray and the rocket launcher.

		local staffs = PowerTools.Define({ Effect = "LightningTool", Command = "lightningtool", Request = "strike", ... })
		staffs.Give(player, giver, 50)

	There is no remote or script in such a tool, so a copy of it, or one that got to somebody else, does nothing. The
	holder's device sends the ray that it aims along as a request that only exists for those who were given one. Whether
	they hold the very tool that they were given, whether it has charged and whether they can aim from there is checked
	here, before the tool's own Use is called.

	A tool acts for whoever gave it: it touches only people below them, and is gone when they may not use its command any
	more. Once they have left it does nothing to people, until they are back and their role is known.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Aim = require("./Aim")
local Characters = require("../Characters")
local Copies = require("./Copies")
local Effects = require("../Effects")
local Harm = require("./Harm")
local Network = require("../Network")
local Permissions = require("../Permissions")
local Readings = require("./Readings")
local Registry = require("../Registry")

--- Somebody's tool.
export type Grant = {
	Kind: Kind,
	Player: Player,
	Tool: Tool,
	--- User ID of whoever gave it, and their level then.
	Giver: number,
	Level: number,
	--- What the giver chose, such as the damage.
	Power: number,
	--- Server time at which it has charged again.
	Ready: number,
	--- The character that holds it, for kinds that are told of that.
	Out: Model?,
	Connections: { RBXScriptConnection },
}

export type Kind = {
	--- The module in Client/Effects that whoever has one runs, and what it gets.
	Effect: string,
	Params: { [string]: any },
	--- What somebody must be able to use for those that they gave to work. Nil for what belongs to a game and not to whoever
	--- began that: nobody else can take or renew such a tool, and it is no part of what Undo puts back.
	Command: string?,
	--- The kind of request that uses it. Nil for what only does something by being held.
	Request: string?,
	--- What it is called in answers, such as "staff".
	Noun: string,
	Build: () -> Tool,
	--- After somebody got one, and after it was taken from them.
	Given: ((grant: Grant) -> ())?,
	Taken: ((grant: Grant) -> ())?,
	--- When they take it into their hand, and when they put it away, also because they lose it, die or leave.
	TakenOut: ((grant: Grant, parts: Characters.Parts) -> ())?,
	PutAway: ((grant: Grant) -> ())?,
	--- Answers a request that may be one. It must not yield. Every kind with a Request has it.
	Use: ((grant: Grant, parts: Characters.Parts, aim: Aim.Aim, payload: { [string]: any }) -> any)?,
	--- Whether a request has to wait until the tool has charged. All of them if left out.
	NeedsCharge: ((payload: { [string]: any }) -> boolean)?,
}

export type Tools = {
	--- Gives a player one, in place of one that they have. Returns false when they have no backpack, which is the case
	--- while they load.
	Give: (player: Player, giver: Player, power: number) -> boolean,
	--- Takes it away. Returns false when they have none.
	Take: (player: Player) -> boolean,
}

--- Somebody whom something reaches that went off.
export type Reached = { Player: Player, Parts: Characters.Parts, Share: number }

--- The same for a copy of somebody.
export type ReachedCopy = { Copy: Copies.Copy, Share: number }

--- Seconds that a request can come too early, since they don't all take the same time.
local EARLY = 0.15
--- Studs from the holder to the camera at most.
local MOST_CAMERA = 1000
--- Within so many studs something that goes off has its full effect, and at the end of its reach this part of it.
local FULL, LEAST = 2, 0.25
--- Studs that are left out between somebody's middle and the ground they stand on.
local BODY = 3
--- Studs above a place from which walls are looked for.
local OVER = 2
--- Seconds that a tool can be nowhere before it is taken for gone. The refresh command puts tools away until there is a
--- new character.
local PUT_AWAY = 30
--- Seconds that somebody has to themselves after a tool held them: this share of how long that was, at least and at most.
local REST_SHARE, LEAST_REST, MOST_REST = 0.5, 3, 10

local PowerTools = {}

type Grants = { [Player]: Grant }
--- Everything that was handed out, by its kind.
local all: { [Kind]: Grants } = {}

--- Until when whoever was held by a tool can't be held again.
local restsUntil: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any

function PowerTools.Refuse(message: string): any
	return { Ok = false, Message = message }
end

------------------------------------------------------------------------------------- who may what

--- Whether somebody may give such a tool now.
local function mayGive(kind: Kind, player: Player): boolean
	if not kind.Command then
		return true
	end
	local command = Registry.Find(kind.Command)
	return command ~= nil and Permissions.Has(player, command.Permission)
end

--- Whoever gave a tool, if they are here. Right after they came back nobody knows yet what they may do, which is the
--- same as if they weren't.
local function getGiver(grant: Grant): Player?
	local giver = Players:GetPlayerByUserId(grant.Giver)
	return if giver and Permissions.IsKnown(giver) then giver else nil
end

--- Whether somebody still has a tool.
function PowerTools.IsActive(grant: Grant): boolean
	return all[grant.Kind][grant.Player] == grant
end

--- Whether somebody holds their tool, and can use it.
function PowerTools.IsHeld(grant: Grant): boolean
	local parts = Characters.Get(grant.Player)
	return PowerTools.IsActive(grant) and parts ~= nil and grant.Tool.Parent == parts.Character
end

--- Whether a tool may do something to somebody at all: they rank below whoever gave it, who is here and may still give
--- one. Never its holder.
function PowerTools.MayTouch(grant: Grant, player: Player): boolean
	local giver = getGiver(grant)
	return PowerTools.IsActive(grant)
		and player ~= grant.Player
		and giver ~= nil
		and mayGive(grant.Kind, giver)
		and Harm.MayDefeat(giver, grant.Level, player)
end

--- Whether a tool may do something to a dancing copy. It isn't a person, so what counts is who made it: nobody whose role
--- was higher then than that of whoever gave the tool.
function PowerTools.MayTouchCopy(grant: Grant, copy: Copies.Copy): boolean
	local giver = getGiver(grant)
	return PowerTools.IsActive(grant)
		and giver ~= nil
		and mayGive(grant.Kind, giver)
		and math.min(grant.Level, Permissions.GetRole(giver).Level) >= copy.Level
end

--- Why a tool can't hold a copy, or nil.
function PowerTools.CheckCopy(grant: Grant, copy: Copies.Copy): string?
	if not Copies.IsThere(copy) then
		return `{copy.Name} is gone.`
	elseif not getGiver(grant) then
		return `Whoever gave you the {grant.Kind.Noun} isn't here. It works on clones again when they are back.`
	elseif not PowerTools.MayTouchCopy(grant, copy) then
		return `{copy.Name} was made by somebody who ranks above whoever gave you the {grant.Kind.Noun}.`
	elseif Copies.IsHeld(copy) then
		return `Something else holds {copy.Name} right now. Try again when it is free.`
	elseif not Copies.CanHold(copy) then
		return "Too many are being held. Let one go first."
	end
	return nil
end

--- Notes that a tool has let go of somebody whom it held for so many seconds.
function PowerTools.NoteFreed(player: Player, seconds: number)
	restsUntil[player] = os.clock() + math.clamp(seconds * REST_SHARE, LEAST_REST, MOST_REST)
end

--- Whether somebody was held by any tool a moment ago. None may hold them again until that is over, or people with several
--- tools could take turns and never let go of them.
function PowerTools.IsResting(player: Player): boolean
	return os.clock() < (restsUntil[player] or -math.huge)
end

--- How much of something that goes off at a place gets to the middle of a body, or 0 beyond the radius.
local function shareAt(middle: Vector3, place: Vector3, radius: number): number
	local away = math.max((middle - place).Magnitude - BODY, 0)
	return if away > radius then 0 else 1 - (1 - LEAST) * math.clamp((away - FULL) / (radius - FULL), 0, 1)
end

local function isFreeTo(from: Vector3, middle: Vector3): boolean
	return Workspace:Raycast(from, middle - from, Readings.SolidParams()) == nil
end

--- Everyone whom something reaches that goes off at a place, and how much of it, from 1 in the middle to a quarter at the
--- end of the radius. Those whom the tool may not touch, god mode, force fields and walls protect aren't in it.
function PowerTools.Reach(grant: Grant, place: Vector3, normal: Vector3?, radius: number): { Reached }
	local reached: { Reached } = {}
	local from = place + (normal or Vector3.zero) * OVER
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if not parts or player == grant.Player then
			continue
		end
		local share = PowerTools.GetShare(parts, place, radius)
		if
			share > 0
			and PowerTools.MayTouch(grant, player)
			and not Harm.IsProtected(player, parts)
			-- Walls and floors keep it out.
			and PowerTools.IsFree(from, parts)
		then
			table.insert(reached, { Player = player, Parts = parts, Share = share })
		end
	end
	return reached
end

--- Like Reach, for the dancing copies of people.
function PowerTools.ReachCopies(
	grant: Grant,
	place: Vector3,
	normal: Vector3?,
	radius: number
): { ReachedCopy }
	local reached: { ReachedCopy } = {}
	local from = place + (normal or Vector3.zero) * OVER
	for _, copy in Copies.GetAll() do
		local middle = Copies.PlaceOf(copy)
		local share = shareAt(middle, place, radius)
		if share > 0 and PowerTools.MayTouchCopy(grant, copy) and isFreeTo(from, middle) then
			table.insert(reached, { Copy = copy, Share = share })
		end
	end
	return reached
end

--- How much of something that goes off at a place gets to somebody, or 0 beyond the radius.
function PowerTools.GetShare(parts: Characters.Parts, place: Vector3, radius: number): number
	return shareAt(parts.Root.Position, place, radius)
end

--- Whether nothing solid is between a place and somebody.
function PowerTools.IsFree(from: Vector3, parts: Characters.Parts): boolean
	return isFreeTo(from, parts.Root.Position)
end

--- Allows only so many of something in the whole server: at once, and per second. Returns a function that says whether
--- there may be another one, and counts it if so.
function PowerTools.NewBudget(most: number, perSecond: number): () -> boolean
	local left, at = most, os.clock()
	return function()
		local now = os.clock()
		left, at = math.min(most, left + (now - at) * perSecond), now
		if left < 1 then
			return false
		end
		left -= 1
		return true
	end
end

------------------------------------------------------------------------------------- who has one

--- Tells a kind when its tool is taken out or put away.
local function follow(grant: Grant)
	local kind = grant.Kind
	if not kind.TakenOut then
		return
	end
	local parts = if PowerTools.IsHeld(grant) then Characters.Get(grant.Player) else nil
	local now = if parts then parts.Character else nil
	if grant.Out == now then
		return
	elseif grant.Out and kind.PutAway then
		kind.PutAway(grant)
	end
	grant.Out = now
	if parts then
		kind.TakenOut(grant, parts)
	end
end

local function take(kind: Kind, player: Player): boolean
	local grants = all[kind]
	local grant = grants[player]
	if not grant then
		return false
	end
	grants[player] = nil
	for _, connection in grant.Connections do
		connection:Disconnect()
	end
	-- While it is still there, so that whoever is up in the air with it can be let down.
	follow(grant)
	grant.Tool:Destroy()
	Effects.Stop(player, kind.Effect)
	if kind.Taken then
		kind.Taken(grant)
	end
	return true
end

local function give(kind: Kind, player: Player, giver: Player, power: number): boolean
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack or player.Parent ~= Players then
		return false
	end
	take(kind, player)
	local tool = kind.Build()
	local grant: Grant = {
		Kind = kind,
		Player = player,
		Tool = tool,
		Giver = giver.UserId,
		Level = Permissions.GetRole(giver).Level,
		Power = power,
		Ready = 0,
		Connections = {},
	}
	all[kind][player] = grant
	tool.Parent = backpack

	local function finish()
		if PowerTools.IsActive(grant) then
			take(kind, player)
		end
	end
	--- Ends it when the tool is neither in their hand nor in their backpack: after a respawn, or when something gave it to
	--- somebody else. While it is nowhere it can still come back, and does nothing.
	local function check()
		task.defer(function()
			local at = tool.Parent
			if not at then
				task.delay(PUT_AWAY, function()
					if not tool.Parent then
						finish()
					end
				end)
			elseif at ~= player.Character and at ~= player:FindFirstChildOfClass("Backpack") then
				finish()
			end
		end)
	end
	table.insert(
		grant.Connections,
		tool.AncestryChanged:Connect(function()
			follow(grant)
			check()
		end)
	)
	table.insert(grant.Connections, player.CharacterAdded:Connect(check))
	table.insert(
		grant.Connections,
		tool.Destroying:Connect(function()
			task.defer(finish)
		end)
	)
	if kind.Given then
		kind.Given(grant)
	end
	-- Without an attribute: whoever has it sees it in their backpack.
	Effects.StartOnClient(player, kind.Effect, kind.Params, true)
	return true
end

--- What a player was given and still has, by its kind, without what belongs to a game. The same grant is the same table.
function PowerTools.ReadAll(player: Player): { [Kind]: Grant }
	local found: { [Kind]: Grant } = {}
	for kind, grants in all do
		local grant = grants[player]
		if grant and grant.Tool.Parent and kind.Command then
			found[kind] = grant
		end
	end
	return found
end

--- Takes a tool of a kind away. Returns false when they have none.
function PowerTools.Take(kind: Kind, player: Player): boolean
	return take(kind, player)
end

--- Gives somebody a tool like one that they had, in the name of whoever gave them that one. Returns the new grant, or nil
--- when that person isn't here or may not give it any more, or the player can't get anything.
function PowerTools.Renew(grant: Grant): Grant?
	local giver = getGiver(grant)
	if giver and mayGive(grant.Kind, giver) and give(grant.Kind, grant.Player, giver, grant.Power) then
		return all[grant.Kind][grant.Player]
	end
	return nil
end

--- Takes back what somebody gave who may not give any more.
local function review(giver: Player)
	for kind, grants in all do
		for player, grant in table.clone(grants) do
			if getGiver(grant) == giver and not mayGive(kind, giver) then
				take(kind, player)
			end
		end
	end
end

Permissions.RoleChanged:Connect(review)
Registry.Changed:Connect(function()
	for _, player in Players:GetPlayers() do
		review(player)
	end
end)
Players.PlayerRemoving:Connect(function(player)
	for kind in all do
		take(kind, player)
	end
end)

------------------------------------------------------------------------------------- using one

local function use(kind: Kind, player: Player, payload: any): any
	local grant = all[kind][player]
	local aim = Aim.Read(payload)
	if not grant or not aim then
		return Network.REFUSAL
	end
	local giver = getGiver(grant)
	if giver and not mayGive(kind, giver) then
		take(kind, player)
		return Network.REFUSAL
	end
	local parts = Characters.Get(player)
	if not parts or grant.Tool.Parent ~= parts.Character then
		return PowerTools.Refuse(`Hold the {kind.Noun} first.`)
	elseif Effects.Has(player, "Ice") then
		return PowerTools.Refuse("You are frozen. Wait until the ice breaks.")
	elseif
		Workspace:GetServerTimeNow() < grant.Ready - EARLY
		and (not kind.NeedsCharge or kind.NeedsCharge(payload))
	then
		return PowerTools.Refuse(`The {kind.Noun} is still charging.`)
	elseif (aim.Origin - parts.Root.Position).Magnitude > MOST_CAMERA then
		return PowerTools.Refuse("That is too far away.")
	end
	return if kind.Use then kind.Use(grant, parts, aim, payload) else Network.REFUSAL
end

--- Adds a kind of tool. Once for each, when the server starts.
function PowerTools.Define(kind: Kind): Tools
	all[kind] = {}
	if kind.Request then
		Network.Handle(kind.Request, function(player, payload)
			return use(kind, player, payload)
		end, function(player)
			return all[kind][player] ~= nil
		end)
	end
	return {
		Give = function(player, giver, power)
			return give(kind, player, giver, power)
		end,
		Take = function(player)
			return take(kind, player)
		end,
	}
end

return PowerTools
