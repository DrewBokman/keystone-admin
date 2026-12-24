--!strict
--[[
	The lightning staff: a tool that calls a bolt to where its holder clicks.

	The holder's device only sends the ray that it aims along. Here it is decided whether they may, where exactly the bolt
	strikes and whom it hurts. There is no remote or script in the tool, so a copy of it, or one that got to somebody
	else, does nothing. The request "strike" only exists for those who were given one.

	A staff acts for whoever gave it: it hurts only people below them, and it is gone when they may not give one any more.
	Once they have left it is only a show.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local Characters = require(Server.Characters)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Harm = require(Server.Services.Harm)
local Network = require(Server.Network)
local Permissions = require(Server.Permissions)
local Readings = require(Server.Services.Readings)
local Registry = require(Server.Registry)
local Strikes = require(Server.Services.Strikes)

type Grant = {
	Player: Player,
	Tool: Tool,
	--- User ID of whoever gave it, and their level then.
	Giver: number,
	Level: number,
	Damage: number,
	--- Server time at which it has charged again.
	Ready: number,
	Connections: { RBXScriptConnection },
}
type Spot = { Position: Vector3, Normal: Vector3? }

local LightningTool = {
	--- What somebody must be able to use for the staffs that they gave to work.
	COMMAND = "lightningtool",
	--- Studs around the place where it strikes in which people are hurt.
	RADIUS = 12,
	--- Seconds after a bolt until the next one can be called.
	COOLDOWN = 1.8,
}

local EFFECT = "LightningTool"
--- Seconds that a click can come too early, since requests don't all take the same time, and that a bolt may have to
--- wait for others at most.
local EARLY, LONGEST = 0.15, 2
--- Studs from the holder to the camera and to where it strikes, at most.
local MOST_CAMERA, REACH = 1000, 600
--- Where it strikes when the holder aims at nothing: over the ground so many studs away.
local AHEAD = 150
--- Studs below that place, and below somebody who is aimed at, in which ground is looked for.
local DOWN, BELOW = 600, 12
--- Parts more transparent than this can't be seen. So many of them are passed through.
local UNSEEN, PASSED = 0.9, 12
--- Within so many studs it does all its damage, and at the end of the radius this part of it.
local FULL, LEAST = 2, 0.25
--- Studs that are left out between somebody's middle and the ground they stand on.
local BODY = 3
--- Studs above the place from which walls are looked for.
local OVER = 2
--- Seconds that a staff can be nowhere before it is taken for gone. The refresh command puts tools away until there is a
--- new character.
local PUT_AWAY = 30

local grants: { [Player]: Grant } = {}

------------------------------------------------------------------------------------------ the tool

local WOOD, GOLD, GLOW =
	Color3.fromRGB(52, 44, 66), Color3.fromRGB(224, 180, 84), Color3.fromRGB(150, 176, 255)

--- A dark staff with a glowing orb between four prongs. The orb is what devices dim while it charges.
local function build(): Tool
	local tool = Instance.new("Tool")
	-- This one is for people: the backpack shows it.
	tool.Name = "Lightning Staff"
	tool.ToolTip = "Click where lightning should strike"
	tool.CanBeDropped = false
	tool.Grip = CFrame.new(0, -0.5, 0)

	local handle: Part? = nil
	local function add(name: string, size: Vector3, at: CFrame, color: Color3, material: Enum.Material): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Size = size
		part.CFrame = at
		part.Color = color
		part.Material = material
		part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		part.CanCollide, part.CanTouch, part.CanQuery, part.Massless = false, false, false, true
		if handle then
			local weld = Instance.new("WeldConstraint")
			weld.Part0, weld.Part1 = handle, part
			weld.Parent = part
		end
		part.Parent = tool
		return part
	end

	-- Roblox puts the part with this name into the hand.
	handle = add("Handle", Vector3.new(0.26, 4.2, 0.26), CFrame.identity, WOOD, Enum.Material.Wood)
	local detail = Disguise.Get("KeystoneStaff")
	for _, height in { -2.05, -0.95, 0.05, 1.95 } do
		add(detail, Vector3.new(0.36, 0.14, 0.36), CFrame.new(0, height, 0), GOLD, Enum.Material.Metal)
	end
	for index = 1, 4 do
		local turn = CFrame.Angles(0, index * math.pi / 2, 0)
		add(
			detail,
			Vector3.new(0.12, 0.6, 0.12),
			CFrame.new(0, 2.2, 0) * turn * CFrame.new(0, 0, 0.34) * CFrame.Angles(math.rad(35), 0, 0),
			GOLD,
			Enum.Material.Metal
		)
		add(
			detail,
			Vector3.new(0.1, 0.56, 0.1),
			CFrame.new(0, 2.68, 0) * turn * CFrame.new(0, 0, 0.42) * CFrame.Angles(math.rad(-20), 0, 0),
			GOLD,
			Enum.Material.Metal
		)
	end
	local orb =
		add(Disguise.Get("KeystoneOrb"), Vector3.one * 0.66, CFrame.new(0, 2.56, 0), GLOW, Enum.Material.Neon)
	orb.Shape = Enum.PartType.Ball
	local light = Instance.new("PointLight")
	light.Name = Disguise.Get("KeystoneLight")
	light.Color, light.Brightness, light.Range = GLOW, 1.2, 9
	light.Parent = orb
	-- Nobody can copy it.
	tool.Archivable = false
	return tool
end

------------------------------------------------------------------------------------- who has one

--- Whether somebody may give a staff now.
local function mayGive(player: Player): boolean
	local command = Registry.Find(LightningTool.COMMAND)
	return command ~= nil and Permissions.Has(player, command.Permission)
end

--- Whoever gave a staff, if they are here. Right after they came back nobody knows yet what they may do, which is the
--- same as if they weren't.
local function getGiver(grant: Grant): Player?
	local giver = Players:GetPlayerByUserId(grant.Giver)
	return if giver and Permissions.IsKnown(giver) then giver else nil
end

--- Takes the staff away from a player. Returns false when they have none.
function LightningTool.Take(player: Player): boolean
	local grant = grants[player]
	if not grant then
		return false
	end
	grants[player] = nil
	for _, connection in grant.Connections do
		connection:Disconnect()
	end
	grant.Tool:Destroy()
	Effects.Stop(player, EFFECT)
	Strikes.Release(player)
	return true
end

--- Gives a player a staff, in place of one that they have. Returns false when they have no backpack, which is the case
--- while they load.
function LightningTool.Give(player: Player, giver: Player, damage: number): boolean
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack or player.Parent ~= Players then
		return false
	end
	LightningTool.Take(player)
	local tool = build()
	local grant: Grant = {
		Player = player,
		Tool = tool,
		Giver = giver.UserId,
		Level = Permissions.GetRole(giver).Level,
		Damage = damage,
		Ready = 0,
		Connections = {},
	}
	grants[player] = grant
	tool.Parent = backpack

	local function finish()
		if grants[player] == grant then
			LightningTool.Take(player)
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
	table.insert(grant.Connections, tool.AncestryChanged:Connect(check))
	table.insert(grant.Connections, player.CharacterAdded:Connect(check))
	table.insert(
		grant.Connections,
		tool.Destroying:Connect(function()
			task.defer(finish)
		end)
	)
	Strikes.Hold(player)
	-- Without an attribute: whoever has it sees it in their backpack.
	Effects.StartOnClient(player, EFFECT, { Cooldown = LightningTool.COOLDOWN }, true)
	return true
end

--- Takes back what somebody gave who may not give any more.
local function review(giver: Player)
	for player, grant in table.clone(grants) do
		if getGiver(grant) == giver and not mayGive(giver) then
			LightningTool.Take(player)
		end
	end
end

Permissions.RoleChanged:Connect(review)
Registry.Changed:Connect(function()
	if next(grants) then
		for _, player in Players:GetPlayers() do
			review(player)
		end
	end
end)
Players.PlayerRemoving:Connect(function(player)
	LightningTool.Take(player)
end)

----------------------------------------------------------------------------------- where it strikes

--- The first thing on a way that can be seen.
local function cast(from: Vector3, way: Vector3, params: RaycastParams): RaycastResult?
	local stop, along = from + way, way.Unit
	for _ = 1, PASSED do
		local hit = Workspace:Raycast(from, stop - from, params)
		if not hit or hit.Instance:IsA("Terrain") or (hit.Instance :: BasePart).Transparency < UNSEEN then
			return hit
		end
		from = hit.Position + along * 0.05
		if (stop - from):Dot(along) <= 0 then
			return nil
		end
	end
	return nil
end

--- Whether a part belongs to somebody, also to an NPC.
local function isBody(part: Instance): boolean
	local model = part:FindFirstAncestorOfClass("Model")
	while model do
		if model:FindFirstChildOfClass("Humanoid") then
			return true
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return false
end

--- Where a ray from somebody's camera ends.
local function findSpot(parts: Characters.Parts, origin: Vector3, direction: Vector3): Spot
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { parts.Character }
	local toCamera = (origin - parts.Root.Position).Magnitude
	local hit = cast(origin, direction * (toCamera + REACH), params)
	local over, down = origin + direction * (toCamera + AHEAD), DOWN
	if hit then
		if not isBody(hit.Instance) then
			return { Position = hit.Position, Normal = hit.Normal }
		end
		over, down = hit.Position, BELOW
	end
	-- Below whoever is aimed at, or below the sky.
	local ground = cast(over, Vector3.new(0, -down, 0), Readings.SolidParams())
	return {
		Position = if ground then ground.Position else over,
		Normal = if ground then ground.Normal else nil,
	}
end

------------------------------------------------------------------------------------------ the bolt

--- How much of the damage somebody gets who is so many studs away.
local function getShare(away: number): number
	local radius = LightningTool.RADIUS
	return if away > radius then 0 else 1 - (1 - LEAST) * math.clamp((away - FULL) / (radius - FULL), 0, 1)
end

--- Hurts whoever is near where a bolt struck.
local function land(grant: Grant, spot: Spot)
	local giver = getGiver(grant)
	if grant.Damage <= 0 or grants[grant.Player] ~= grant or not giver or not mayGive(giver) then
		return
	end
	local from = spot.Position + (spot.Normal or Vector3.zero) * OVER
	for _, player in Players:GetPlayers() do
		local parts = Characters.Get(player)
		if not parts or player == grant.Player then
			continue
		end
		local way = parts.Root.Position - spot.Position
		local share = getShare(math.max(way.Magnitude - BODY, 0))
		if
			share > 0
			and Harm.MayDefeat(giver, grant.Level, player)
			and not Harm.IsProtected(player, parts)
			-- Walls and floors keep it out.
			and not Workspace:Raycast(from, parts.Root.Position - from, Readings.SolidParams())
		then
			parts.Humanoid:TakeDamage(grant.Damage * share)
		end
	end
end

--- A vector from a device, if it is one that can be used.
local function readVector(value: unknown, most: number): Vector3?
	if typeof(value) ~= "Vector3" then
		return nil
	end
	-- Which isn't true for what isn't a number either.
	return if value.Magnitude < most then value else nil
end

local function refuse(message: string): any
	return { Ok = false, Message = message }
end

Network.Handle("strike", function(player, payload)
	local grant = grants[player]
	local origin = if type(payload) == "table" then readVector(payload.Origin, 1e6) else nil
	local direction = if type(payload) == "table" then readVector(payload.Direction, 1e6) else nil
	if not grant or not origin or not direction or direction.Magnitude < 1e-3 then
		return Network.REFUSAL
	end
	local giver = getGiver(grant)
	if giver and not mayGive(giver) then
		LightningTool.Take(player)
		return Network.REFUSAL
	end
	local parts = Characters.Get(player)
	if not parts or grant.Tool.Parent ~= parts.Character then
		return refuse("Hold the staff first.")
	elseif Workspace:GetServerTimeNow() < grant.Ready - EARLY then
		return refuse("The staff is still charging.")
	elseif (origin - parts.Root.Position).Magnitude > MOST_CAMERA then
		return refuse("That is too far away.")
	end
	local spot = findSpot(parts, origin, direction.Unit)
	if (spot.Position - parts.Root.Position).Magnitude > REACH then
		return refuse("That is too far away.")
	end
	local at = Strikes.Call({
		{
			Position = spot.Position,
			Normal = spot.Normal,
			Holder = player,
			Land = function()
				land(grant, spot)
			end,
		},
	}, LONGEST, LightningTool.COOLDOWN)
	if not at then
		return refuse("There is a lot of lightning already. Try again in a moment.")
	end
	grant.Ready = at + LightningTool.COOLDOWN
	return { Ok = true }
end, function(player)
	return grants[player] ~= nil
end)

return LightningTool
