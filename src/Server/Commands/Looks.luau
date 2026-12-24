--!strict
--- Commands that change how characters look, just for fun. Nothing here hurts or moves anyone.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent
local CapeMesh = require(Server.Services.CapeMesh)
local CharacterActions = require(Server.Services.CharacterActions)
local Characters = require(Server.Characters)
local Copies = require(Server.Services.Copies)
local Disguise = require(Server.Parent.Shared.Disguise)
local Effects = require(Server.Effects)
local Filter = require(Server.Filter)
local Format = require(Server.Format)
local Looks = require(Server.Services.Looks)
local Permissions = require(Server.Permissions)
local Registry = require(Server.Registry)
local Sounds = require(Server.Services.Sounds)
local Types = require(Server.Parent.Shared.Types)

type Context = Registry.Context
type Parts = Characters.Parts
type Layer = Looks.Layer

--- A particle texture that is part of Roblox.
local SPARK = "rbxasset://textures/particles/sparkles_main.dds"

--- Seconds in which a rainbow goes through every colour, and between two steps of it.
local RAINBOW_SECONDS = 8
local RAINBOW_STEP = 0.1
--- With more rainbows than this, each changes less often, so that they send no more.
local FULL_RAINBOWS = 10

--- Seconds for which a burst gives off particles, and until the last one is gone.
local BURST_SECONDS = 0.2
local BURST_LIFETIME = 3
--- Showers of confetti that can fall at once.
local MAX_BURSTS = 20

--- Copies that can dance in the server at once, and for how many seconds: the least, the usual and the most.
local MAX_CLONES = 10
local LEAST_CLONE_SECONDS, CLONE_SECONDS, MOST_CLONE_SECONDS = 5, 120, 600
--- Longest wait for the avatars of copies, in seconds.
local CLONE_TIMEOUT = 10
--- A dance that every experience may play, because Roblox's own character scripts use it.
local DANCE = { R15 = 507771019, R6 = 182435998 }

local MAX_TITLE_LENGTH = 40

type Preset = {
	Material: Enum.Material,
	Color: Color3,
	Reflectance: number?,
	Transparency: number?,
}

--- Each has a colour, because clothes and skin would hide most of the material.
local MATERIALS: { [string]: Preset } = {
	gold = { Material = Enum.Material.Metal, Color = Color3.fromRGB(239, 184, 56), Reflectance = 0.25 },
	silver = { Material = Enum.Material.Metal, Color = Color3.fromRGB(200, 205, 212), Reflectance = 0.25 },
	bronze = { Material = Enum.Material.Metal, Color = Color3.fromRGB(176, 112, 62), Reflectance = 0.15 },
	rust = { Material = Enum.Material.CorrodedMetal, Color = Color3.fromRGB(150, 85, 55) },
	ice = { Material = Enum.Material.Ice, Color = Color3.fromRGB(165, 215, 240), Transparency = 0.2 },
	neon = { Material = Enum.Material.Neon, Color = Color3.fromRGB(70, 200, 215) },
	glass = { Material = Enum.Material.Glass, Color = Color3.fromRGB(205, 230, 240), Transparency = 0.5 },
	wood = { Material = Enum.Material.Wood, Color = Color3.fromRGB(160, 112, 68) },
	stone = { Material = Enum.Material.Slate, Color = Color3.fromRGB(125, 128, 132) },
	marble = { Material = Enum.Material.Marble, Color = Color3.fromRGB(232, 230, 224) },
	brick = { Material = Enum.Material.Brick, Color = Color3.fromRGB(150, 74, 60) },
	sand = { Material = Enum.Material.Sand, Color = Color3.fromRGB(222, 198, 142) },
	grass = { Material = Enum.Material.Grass, Color = Color3.fromRGB(96, 145, 70) },
	plastic = { Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(240, 240, 240) },
	ghost = {
		Material = Enum.Material.SmoothPlastic,
		Color = Color3.fromRGB(225, 235, 245),
		Transparency = 0.6,
	},
}
local MATERIAL_NAMES = {
	"gold",
	"silver",
	"bronze",
	"rust",
	"ice",
	"neon",
	"glass",
	"wood",
	"stone",
	"marble",
	"brick",
	"sand",
	"grass",
	"plastic",
	"ghost",
}

local BODY_COLORS = {
	"HeadColor3",
	"TorsoColor3",
	"LeftArmColor3",
	"RightArmColor3",
	"LeftLegColor3",
	"RightLegColor3",
}

--- Which property of a HumanoidDescription wears each type of item, by asset type ID.
local ACCESSORIES: { [number]: string } = {
	[Enum.AssetType.Hat.Value] = "HatAccessory",
	[Enum.AssetType.HairAccessory.Value] = "HairAccessory",
	[Enum.AssetType.FaceAccessory.Value] = "FaceAccessory",
	[Enum.AssetType.NeckAccessory.Value] = "NeckAccessory",
	[Enum.AssetType.ShoulderAccessory.Value] = "ShouldersAccessory",
	[Enum.AssetType.FrontAccessory.Value] = "FrontAccessory",
	[Enum.AssetType.BackAccessory.Value] = "BackAccessory",
	[Enum.AssetType.WaistAccessory.Value] = "WaistAccessory",
}

local PARTY_COLORS = {
	Color3.fromRGB(235, 95, 95),
	Color3.fromRGB(245, 200, 80),
	Color3.fromRGB(100, 200, 120),
	Color3.fromRGB(90, 160, 240),
	Color3.fromRGB(190, 120, 230),
}

--- Splits players into those who stay and those a condition leaves out.
local function without(players: { Player }, leave: (player: Player) -> boolean): ({ Player }, { Player })
	local kept: { Player } = {}
	local left: { Player } = {}
	for _, player in players do
		table.insert(if leave(player) then left else kept, player)
	end
	return kept, left
end

--- Tells the executor that some players were left out, or fails when nobody remains.
local function explain(context: Context, remaining: { Player }, reason: string)
	if #remaining == 0 then
		context:Fail(reason)
	end
	context:Reply(reason, "warning")
end

--- Leaves out invisible players, for effects that stay visible where someone is.
local function onlyVisible(context: Context, players: { Player }): { Player }
	local visible, hidden = without(players, function(player)
		return Effects.Has(player, "Invisible")
	end)
	if #hidden > 0 then
		local verb = if #hidden == 1 then "is" else "are"
		explain(context, visible, `{Format.Players(hidden)} {verb} invisible, and this would show where.`)
	end
	return visible
end

--- Leaves out whoever is too many for a limit that all players share.
local function onlyRoomFor(context: Context, players: { Player }, room: number, noun: string): { Player }
	if #players <= room then
		return players
	elseif room <= 0 then
		context:Fail(`There are enough {noun} in this server right now. Try again in a moment.`)
	end
	context:Reply(`There is only room for {room} more {noun}, so not everyone got one.`, "warning")
	return table.move(players, 1, room, 1, {})
end

------------------------------------------------------------------------------------------ painting

--- Everything on the outside of a character: its parts and accessories, what covers them, and
--- the changes that uncover them. Tools and models of the experience are left alone.
local function getSurface(parts: Parts): ({ BasePart }, { Decal }, { Looks.Change })
	local solid: { BasePart } = {}
	local decals: { Decal } = {}
	local uncover: { Looks.Change } = {}

	local function clear(instance: Instance, property: string, value: any)
		table.insert(uncover, { Instance = instance, Property = property, Value = value })
	end
	local function scan(instance: Instance)
		if instance:IsA("BasePart") then
			table.insert(solid, instance)
			if instance:IsA("MeshPart") then
				clear(instance, "TextureID", "")
			end
		elseif instance:IsA("SpecialMesh") then
			clear(instance, "TextureId", "")
		elseif instance:IsA("SurfaceAppearance") then
			clear(instance, "Parent", nil)
		elseif instance:IsA("Decal") then
			table.insert(decals, instance)
		end
	end

	for _, child in parts.Character:GetChildren() do
		if (child:IsA("BasePart") and child ~= parts.Root) or child:IsA("Accoutrement") then
			scan(child)
			for _, descendant in child:GetDescendants() do
				scan(descendant)
			end
		elseif child:IsA("Shirt") then
			clear(child, "ShirtTemplate", "")
		elseif child:IsA("Pants") then
			clear(child, "PantsTemplate", "")
		elseif child:IsA("ShirtGraphic") then
			clear(child, "Graphic", "")
		elseif child:IsA("CharacterMesh") then
			clear(child, "BaseTextureId", 0)
			clear(child, "OverlayTextureId", 0)
		end
	end
	-- Another effect may already have taken these out.
	for _, instance in Looks.TakenFrom(parts.Character) do
		clear(instance, "Parent", nil)
	end
	return solid, decals, uncover
end

--- Covers a whole character in one colour, and in a material if there is one.
local function paint(player: Player, parts: Parts, layer: Layer, color: Color3, preset: Preset?)
	local solid, decals, changes = getSurface(parts)
	local function set(instance: Instance, property: string, value: any)
		table.insert(changes, { Instance = instance, Property = property, Value = value })
	end

	-- Roblox colours limbs after this whenever the avatar is updated.
	local bodyColors = parts.Character:FindFirstChildOfClass("BodyColors")
	if bodyColors then
		for _, property in BODY_COLORS do
			set(bodyColors, property, color)
		end
	end
	for _, part in solid do
		set(part, "Color", color)
		if preset then
			set(part, "Material", preset.Material)
			set(part, "MaterialVariant", "")
			set(part, "Reflectance", preset.Reflectance or 0)
		end
	end
	Looks.Change(layer, changes)

	if preset and preset.Transparency then
		local faded: { Instance } = {}
		table.move(solid :: { any }, 1, #solid, 1, faded)
		table.move(decals :: { any }, 1, #decals, #faded + 1, faded)
		Looks.Fade(player, layer, faded, preset.Transparency)
	end
end

--- Highlights that go through the colours of the rainbow. One property for each player costs far
--- less than colouring every part again and again.
local rainbows: { [Highlight]: Player } = {}
local isCycling = false

local function getRainbowColor(): Color3
	return Color3.fromHSV(os.clock() / RAINBOW_SECONDS % 1, 0.8, 1)
end

local function cycleRainbows()
	if isCycling then
		return
	end
	isCycling = true
	task.spawn(function()
		while next(rainbows) do
			local color = getRainbowColor()
			local count = 0
			for highlight, player in rainbows do
				count += 1
				highlight.FillColor = color
				highlight.Enabled = not Effects.Has(player, "Invisible")
			end
			task.wait(RAINBOW_STEP * math.max(1, count / FULL_RAINBOWS))
		end
		isCycling = false
	end)
end

local function addRainbow(parts: Parts, layer: Layer, player: Player)
	local highlight = Instance.new("Highlight")
	highlight.Name = Disguise.Get("KeystoneRainbow")
	-- Never through walls, which would give away where someone is.
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.FillColor = getRainbowColor()
	highlight.FillTransparency = 0.4
	highlight.OutlineTransparency = 1
	highlight.Enabled = not Effects.Has(player, "Invisible")
	highlight.Parent = parts.Character
	table.insert(layer.Added, highlight)
	rainbows[highlight] = player
	table.insert(layer.Cleanups, function()
		rainbows[highlight] = nil
	end)
	cycleRainbows()
end

----------------------------------------------------------------------------------------- body size

--- One of the values that Roblox scales R15 bodies by, e.g. "HeadScale".
local function getScaleValue(parts: Parts, name: string): NumberValue?
	local value = parts.Humanoid:FindFirstChild(name)
	return if value
			and value:IsA("NumberValue")
			and parts.Humanoid.AutomaticScalingEnabled
		then value
		else nil
end

local function getHeadMesh(parts: Parts): SpecialMesh?
	local head = parts.Character:FindFirstChild("Head")
	return head and head:FindFirstChildOfClass("SpecialMesh")
end

--- Multiplies a scale of the body for as long as the effect lasts.
local function stretch(
	context: Context,
	players: { Player },
	effect: string,
	valueName: string,
	factor: number
): string
	local able, unable = without(players, function(player)
		local parts = Characters.Get(player)
		return parts ~= nil
			and not getScaleValue(parts, valueName)
			and not (valueName == "HeadScale" and getHeadMesh(parts))
	end)
	if #unable > 0 then
		explain(context, able, `The avatar of {Format.Players(unable)} has a fixed shape.`)
	end
	return CharacterActions.Each(context, able, function(player)
		Looks.Start(player, effect, function(parts, layer)
			-- Heads of R6 avatars have no value, but a mesh that can be scaled.
			local target: Instance? = getScaleValue(parts, valueName)
			local property = "Value"
			if not target and valueName == "HeadScale" then
				target, property = getHeadMesh(parts), "Scale"
			end
			if target then
				local value = Looks.Original(target, property) * factor
				Looks.Change(layer, { { Instance = target, Property = property, Value = value } })
			end
		end)
	end)
end

--- Runs the size command with a fixed scale, so that size and unsize work on the result.
local function setSize(context: Context, players: { Player }, scale: number): string?
	local size = Registry.Find("size")
	if not size then
		context:Fail("The size command is turned off, and this needs it.")
	end
	return (size :: Registry.Command).Run(context, players, scale)
end

----------------------------------------------------------------------------------------- additions

--- Where things on the back of a character go.
local function getTorso(parts: Parts): BasePart
	local torso = parts.Character:FindFirstChild("UpperTorso") or parts.Character:FindFirstChild("Torso")
	return if torso and torso:IsA("BasePart") then torso else parts.Root
end

local function getHead(parts: Parts): BasePart
	local head = parts.Character:FindFirstChild("Head")
	return if head and head:IsA("BasePart") then head else parts.Root
end

--- Studs from the middle of the head to its top. The effect is applied anew when that changes.
local function followHeadTop(parts: Parts, layer: Layer): number
	local head = getHead(parts)
	Looks.Follow(layer, head, "Size")
	local half = head.Size.Y / 2
	local mesh = head:FindFirstChildOfClass("SpecialMesh")
	if mesh then
		-- Heads with a mesh keep the size of the part when headsize enlarges them.
		Looks.Follow(layer, mesh, "Scale")
		half *= mesh.Scale.Y / Looks.Original(mesh, "Scale").Y
	end
	return half
end

--- Keeps what an effect adds together in the character, where invisible hides it and size
--- scales it.
local function addFolder(layer: Layer, name: string): Folder
	local folder = Instance.new("Folder")
	folder.Name = Disguise.Get(`Keystone{name}`)
	table.insert(layer.Added, folder)
	return folder
end

--- A part that is only there to be seen.
local function newPart(name: string, size: Vector3, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.CastShadow = false
	return part
end

--- Puts a part somewhere relative to a part of the body, and makes it stay there.
local function weld(part: BasePart, body: BasePart, offset: CFrame)
	part.CFrame = body.CFrame * offset
	local constraint = Instance.new("WeldConstraint")
	constraint.Part0 = body
	constraint.Part1 = part
	constraint.Parent = part
end

local function newAttachment(layer: Layer, parent: Instance, cframe: CFrame): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = Disguise.Get("KeystoneAttachment")
	attachment.CFrame = cframe
	attachment.Parent = parent
	table.insert(layer.Added, attachment)
	return attachment
end

--- Makes a loose part follow a point on the character. It never pulls the character.
local function follow(part: BasePart, target: Attachment, responsiveness: number): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Parent = part
	local align = Instance.new("AlignPosition")
	align.Attachment0 = attachment
	align.Attachment1 = target
	align.MaxForce = math.huge
	align.Responsiveness = responsiveness
	align.ReactionForceEnabled = false
	align.Parent = part
	return attachment
end

--- Lets small pictures circle around a character. Physics turns them, so it costs the server
--- nothing. A tilt makes them rise and sink on the way.
local function orbit(
	parts: Parts,
	layer: Layer,
	name: string,
	count: number,
	tilt: number,
	draw: (index: number) -> (GuiObject, number)
)
	local scale = parts.Character:GetScale()
	local folder = addFolder(layer, name)
	local center = newAttachment(layer, parts.Root, CFrame.new(0, 0.8 * scale, 0))

	local hub = newPart("Hub", Vector3.one * 0.2, Color3.new(1, 1, 1))
	hub.Transparency = 1
	hub.Massless = false
	hub.CFrame = parts.Root.CFrame * center.CFrame * CFrame.Angles(tilt, 0, 0)
	local pivot = follow(hub, center, 60)
	local turn = Instance.new("AngularVelocity")
	turn.Attachment0 = pivot
	turn.RelativeTo = Enum.ActuatorRelativeTo.World
	turn.AngularVelocity = hub.CFrame.UpVector * 1.2
	turn.MaxTorque = math.huge
	turn.ReactionTorqueEnabled = false
	turn.Parent = hub

	for index = 1, count do
		local angle = index / count * 2 * math.pi
		local spot = Instance.new("Attachment")
		spot.Position = Vector3.new(math.cos(angle) * 2.6, (index % 2) * 1.2, math.sin(angle) * 2.6) * scale
		spot.Parent = hub
		local gui = Instance.new("BillboardGui")
		local picture, size = draw(index)
		gui.Size = UDim2.fromScale(size * scale, size * scale)
		gui.LightInfluence = 0.5
		gui.MaxDistance = 150
		gui.Adornee = spot
		picture.Parent = gui
		gui.Parent = spot
	end
	hub.Parent = folder
	folder.Parent = parts.Character
end

local function addHearts(parts: Parts, layer: Layer)
	orbit(parts, layer, "Hearts", 4, 0, function()
		local heart = Instance.new("TextLabel")
		heart.Size = UDim2.fromScale(1, 1)
		heart.BackgroundTransparency = 1
		heart.Text = "\u{2665}"
		heart.TextColor3 = Color3.fromRGB(235, 70, 100)
		heart.TextScaled = true
		return heart, 0.9
	end)
end

local function addBubbles(parts: Parts, layer: Layer)
	orbit(parts, layer, "Bubbles", 6, math.rad(35), function(index)
		local bubble = Instance.new("Frame")
		bubble.AnchorPoint = Vector2.new(0.5, 0.5)
		bubble.Position = UDim2.fromScale(0.5, 0.5)
		bubble.Size = UDim2.fromScale(0.9, 0.9)
		bubble.BackgroundColor3 = Color3.fromRGB(190, 230, 255)
		bubble.BackgroundTransparency = 0.75
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = bubble
		local rim = Instance.new("UIStroke")
		rim.Color = Color3.fromRGB(225, 245, 255)
		rim.Transparency = 0.2
		rim.Parent = bubble
		return bubble, 0.4 + index % 3 * 0.2
	end)
end

local function addTrail(parts: Parts, layer: Layer, _: Player, color: Color3)
	local scale = parts.Character:GetScale()
	local trail = Instance.new("Trail")
	trail.Name = Disguise.Get("KeystoneTrail")
	trail.Attachment0 = newAttachment(layer, parts.Root, CFrame.new(0, scale, 0))
	trail.Attachment1 = newAttachment(layer, parts.Root, CFrame.new(0, -scale, 0))
	trail.Color = ColorSequence.new(color)
	trail.Transparency = NumberSequence.new(0.3, 1)
	trail.Lifetime = 1
	trail.LightInfluence = 0.5
	trail.Parent = parts.Root
	table.insert(layer.Added, trail)
end

--- A ring of four beams, each bent into a quarter of a circle.
local function addHalo(parts: Parts, layer: Layer)
	local head, scale = getHead(parts), parts.Character:GetScale()
	local top = followHeadTop(parts, layer)
	local folder = addFolder(layer, "Halo")
	local radius = 0.9 * scale
	local corners: { Attachment } = {}
	for index = 0, 3 do
		local angle = index * math.pi / 2
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local along = Vector3.new(-math.sin(angle), 0, math.cos(angle))
		local position = out * radius + Vector3.new(0, top + 0.6 * scale, 0)
		table.insert(corners, newAttachment(layer, head, CFrame.fromMatrix(position, along, Vector3.yAxis)))
	end
	for index, corner in corners do
		local beam = Instance.new("Beam")
		beam.Attachment0 = corner
		beam.Attachment1 = corners[index % 4 + 1]
		-- How far the handles of a curve reach to look like a quarter of a circle.
		beam.CurveSize0 = radius * 0.5523
		beam.CurveSize1 = radius * 0.5523
		beam.Segments = 8
		beam.Width0 = 0.18 * scale
		beam.Width1 = 0.18 * scale
		beam.FaceCamera = true
		beam.Color = ColorSequence.new(Color3.fromRGB(255, 225, 130))
		beam.LightEmission = 0.6
		beam.LightInfluence = 0
		beam.Parent = folder
	end
	folder.Parent = parts.Character
end

--- Width of a crown, and how deep it is pressed into hair.
local CROWN_WIDTH = 1.3
local CROWN_DEPTH = 0.1
--- Studs above the head up to which it looks for hair and hats.
local CROWN_REACH = 3

--- Whether a handle is something on top of the head that a crown can rest on. Wings aren't, and neither is a
--- halo that hangs in the air.
local function isOnHead(handle: BasePart, head: BasePart, top: number, scale: number): boolean
	local attachment = handle:FindFirstChildOfClass("Attachment")
	if attachment and not head:FindFirstChild(attachment.Name) then
		return false
	end
	local bottom = head.CFrame:PointToObjectSpace(handle.Position).Y - handle.Size.Y / 2
	return bottom < top + 0.2 * scale
end

--- Studs from the middle of the head to where a crown rests: on the hair or hat, or on the head itself. The
--- effect is applied anew when they change.
local function followCrownSeat(parts: Parts, layer: Layer, head: BasePart, scale: number): number
	local top = followHeadTop(parts, layer)
	local worn: { Instance } = {}
	for _, child in parts.Character:GetChildren() do
		local handle = child:IsA("Accoutrement") and child:FindFirstChild("Handle")
		if handle and handle:IsA("BasePart") then
			Looks.Follow(layer, handle, "Size")
			if isOnHead(handle, head, top, scale) then
				table.insert(worn, handle)
			end
		end
	end
	local function onAccessory(child: Instance)
		if child:IsA("Accoutrement") then
			Looks.Refit(layer)
		end
	end
	for _, changed in { parts.Character.ChildAdded, parts.Character.ChildRemoved } do
		local connection = changed:Connect(onAccessory)
		table.insert(layer.Cleanups, function()
			connection:Disconnect()
		end)
	end
	if #worn == 0 then
		return top
	end

	-- Hair is rarely even, and its box says nothing about its shape. So it is felt from above, all around
	-- where the band goes.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = worn
	local height = top + CROWN_REACH * scale
	local sum, count = 0, 8
	for index = 1, count do
		local angle = index / count * 2 * math.pi
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle)) * CROWN_WIDTH / 2 * 0.9 * scale
		local from = head.CFrame:PointToWorldSpace(out + Vector3.yAxis * height)
		local hit = Workspace:Raycast(from, head.CFrame.UpVector * (top - height), params)
		sum += if hit then height - hit.Distance - CROWN_DEPTH * scale else top
	end
	return math.max(top, sum / count)
end

local function addCrown(parts: Parts, layer: Layer)
	local head, scale = getHead(parts), parts.Character:GetScale()
	local folder = addFolder(layer, "Crown")
	local gold = Color3.fromRGB(240, 190, 60)
	local top = CFrame.new(0, followCrownSeat(parts, layer, head, scale), 0)

	local band = newPart("Band", Vector3.new(0.3, CROWN_WIDTH, CROWN_WIDTH) * scale, gold)
	band.Shape = Enum.PartType.Cylinder
	band.Material = Enum.Material.Metal
	weld(band, head, top * CFrame.new(0, 0.1 * scale, 0) * CFrame.Angles(0, 0, math.pi / 2))
	band.Parent = folder
	for index = 1, 6 do
		-- Starts in the middle of the forehead.
		local turn = CFrame.Angles(0, (index - 1) * math.pi / 3, 0)
		local point = newPart("Point", Vector3.new(0.3, 0.3, 0.12) * scale, gold)
		point.Material = Enum.Material.Metal
		-- Standing on a corner, half of it shows as a triangle.
		local offset = CFrame.new(0, 0.28 * scale, -0.57 * scale) * CFrame.Angles(0, 0, math.pi / 4)
		weld(point, head, top * turn * offset)
		point.Parent = folder
	end
	folder.Parent = parts.Character
end

--- The strips of a cape from the shoulders down: how wide each is, in widths of the torso, and how
--- far it leans away from the strip above, in degrees.
local CAPE_STRIPS = { { Width = 0.95, Lean = 9 }, { Width = 1, Lean = -2 }, { Width = 1.05, Lean = -2 } }
--- What a strip shares with the one above, so that no gap opens when they bend.
local CAPE_OVERLAP = 0.12
local CAPE_HEIGHT = 3.2

--- Three strips, each jointed to the one above and the first to the back. Client/Capes moves them or shows a
--- mesh in their place, and relies on the names, the joints and the tag.
local function addCape(parts: Parts, layer: Layer, _: Player, color: Color3)
	CapeMesh.Prepare()
	local torso, scale = getTorso(parts), parts.Character:GetScale()
	Looks.Follow(layer, torso, "Size")
	local folder = addFolder(layer, "Cape")
	local reach, overlap = CAPE_HEIGHT * scale / #CAPE_STRIPS, CAPE_OVERLAP * scale
	local above = torso
	local offset = CFrame.new(0, torso.Size.Y / 2, torso.Size.Z / 2 + 0.08 * scale)
	for index, look in CAPE_STRIPS do
		local size = Vector3.new(torso.Size.X * look.Width, reach + overlap, 0.08 * scale)
		local strip = newPart(if index == 1 then "Cape" else `Cape{index}`, size, color)
		strip.Material = Enum.Material.Fabric
		local joint = Instance.new("Motor6D")
		joint.Name = "CapeJoint"
		joint.Part0 = above
		joint.Part1 = strip
		joint.C0 = offset * CFrame.Angles(math.rad(-look.Lean), 0, 0)
		joint.C1 = CFrame.new(0, reach / 2, 0)
		strip.CFrame = above.CFrame * joint.C0 * joint.C1:Inverse()
		joint.Parent = strip
		strip.Parent = folder
		above, offset = strip, CFrame.new(0, -reach / 2, 0)
	end
	folder:AddTag(Disguise.Get("KeystoneCape"))
	folder.Parent = parts.Character
end

local function addBalloon(parts: Parts, layer: Layer, _: Player, color: Color3)
	local scale = parts.Character:GetScale()
	local folder = addFolder(layer, "Balloon")
	local hand = parts.Character:FindFirstChild("RightHand")
		or parts.Character:FindFirstChild("Right Arm")
		or parts.Root
	local above = newAttachment(layer, parts.Root, CFrame.new(1.8 * scale, 5.5 * scale, 0))

	local balloon = newPart("Balloon", Vector3.one * 1.8 * scale, color)
	balloon.Shape = Enum.PartType.Ball
	balloon.Transparency = 0.1
	balloon.Reflectance = 0.05
	balloon.Massless = false
	balloon.CFrame = parts.Root.CFrame * above.CFrame
	-- Slow to follow, as if it were hanging in the air.
	local middle = follow(balloon, above, 12)
	local upright = Instance.new("AlignOrientation")
	upright.Attachment0 = middle
	upright.Attachment1 = above
	upright.Responsiveness = 12
	upright.Parent = balloon

	local knot = Instance.new("Attachment")
	knot.Position = Vector3.new(0, -0.9 * scale, 0)
	knot.Parent = balloon
	local line = Instance.new("Beam")
	line.Attachment0 = knot
	line.Attachment1 = newAttachment(layer, hand, CFrame.new())
	line.Width0 = 0.05 * scale
	line.Width1 = 0.05 * scale
	line.Segments = 1
	line.FaceCamera = true
	line.Color = ColorSequence.new(Color3.fromRGB(240, 240, 240))
	line.Parent = balloon
	balloon.Parent = folder
	folder.Parent = parts.Character
end

local function addTitle(parts: Parts, layer: Layer, text: string)
	local scale = parts.Character:GetScale()
	local gui = Instance.new("BillboardGui")
	gui.Name = Disguise.Get("KeystoneTitle")
	gui.Adornee = getHead(parts)
	gui.Size = UDim2.fromScale(8 * scale, 0.9 * scale)
	-- Above the name that Roblox shows.
	gui.StudsOffset = Vector3.new(0, 3 * scale, 0)
	gui.MaxDistance = 80
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.BuilderSansBold
	label.Text = text
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextScaled = true
	label.Parent = gui
	local edge = Instance.new("UIStroke")
	edge.Transparency = 0.4
	edge.Parent = label
	gui.Parent = parts.Character
	table.insert(layer.Added, gui)
end

--- Takes the face away. Newer heads have it in their texture instead of a decal.
local function removeFace(parts: Parts, layer: Layer)
	local head = getHead(parts)
	local changes: { Looks.Change } = {}
	local face = head:FindFirstChildOfClass("Decal")
	if face then
		table.insert(changes, { Instance = face, Property = "Texture", Value = "" })
	elseif head:IsA("MeshPart") then
		table.insert(changes, { Instance = head, Property = "TextureID", Value = "" })
		local surface = head:FindFirstChildOfClass("SurfaceAppearance")
		if surface then
			table.insert(changes, { Instance = surface, Property = "Parent", Value = nil })
		end
		for _, instance in Looks.TakenFrom(parts.Character) do
			if Looks.Original(instance, "Parent") == head then
				table.insert(changes, { Instance = instance, Property = "Parent", Value = nil })
			end
		end
	end
	Looks.Change(layer, changes)
end

---------------------------------------------------------------------------------------------- hats

--- Gets an accessory from the catalogue, or nil and the reason why not. Yields.
local function fetchAccessory(id: number): (Accessory?, string)
	local found, info = pcall(function()
		return MarketplaceService:GetProductInfoAsync(id, Enum.InfoType.Asset)
	end)
	if not found or type(info) ~= "table" then
		return nil, `There is no item with the ID {string.format("%d", id)}, or Roblox did not answer.`
	end
	local name = tostring(info.Name)
	local property = ACCESSORIES[info.AssetTypeId]
	if not property then
		return nil, `{name} is not a hat or another accessory.`
	end

	-- Built on a separate avatar, so that a failure leaves everyone as they are.
	local description = Instance.new("HumanoidDescription");
	(description :: any)[property] = string.format("%d", id)
	local built, model = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(description, Enum.HumanoidRigType.R15)
	end)
	description:Destroy()
	local accessory = if built then model:FindFirstChildWhichIsA("Accessory") else nil
	if accessory then
		accessory.Parent = nil
	end
	if built then
		model:Destroy()
	end
	if not accessory then
		return nil, `{name} could not be loaded. Try again in a moment.`
	end
	for _, instance in accessory:GetDescendants() do
		if instance:IsA("LuaSourceContainer") then
			instance:Destroy()
		elseif instance:IsA("BasePart") then
			instance.CanCollide = false
			instance.CanTouch = false
			instance.CanQuery = false
			instance.Massless = true
		end
	end
	return accessory, name
end

local function wearHat(parts: Parts, layer: Layer, template: Accessory)
	local hat = template:Clone()
	hat.Name = Disguise.Get("KeystoneHat")
	table.insert(layer.Added, hat)
	local scale = parts.Character:GetScale()
	if scale ~= 1 then
		-- Accessories come in the size for a normal character.
		local model = Instance.new("Model")
		hat.Parent = model
		model:ScaleTo(scale)
		hat.Parent = nil
		model:Destroy()
	end
	parts.Humanoid:AddAccessory(hat)
end

-------------------------------------------------------------------------------------------- bursts

--- Showers of confetti that are falling.
local bursts = 0

--- Gives off particles in several colours at one place, and cleans up after itself.
local function burst(position: Vector3, colors: { Color3 }, shape: (emitter: ParticleEmitter) -> ())
	local attachment = Instance.new("Attachment")
	attachment.Name = Disguise.Get("KeystoneBurst")
	attachment.CFrame = CFrame.new(position)
	local emitters: { ParticleEmitter } = {}
	for _, color in colors do
		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = SPARK
		emitter.Color = ColorSequence.new(color)
		shape(emitter)
		emitter.Parent = attachment
		table.insert(emitters, emitter)
	end
	attachment.Parent = Workspace.Terrain
	-- Switching them off reaches every client, while Emit is lost on those that don't have the
	-- new emitter yet.
	task.delay(BURST_SECONDS, function()
		for _, emitter in emitters do
			emitter.Enabled = false
		end
	end)
	task.delay(BURST_LIFETIME, attachment.Destroy, attachment)
end

local function throwConfetti(parts: Parts)
	bursts += 1
	local above = Vector3.new(0, 2.5 * parts.Character:GetScale(), 0)
	burst(parts.Root.Position + above, PARTY_COLORS, function(emitter)
		emitter.Rate = 60
		emitter.Lifetime = NumberRange.new(1.8, 2.5)
		emitter.Speed = NumberRange.new(12, 20)
		emitter.SpreadAngle = Vector2.new(40, 40)
		emitter.Acceleration = Vector3.new(0, -14, 0)
		emitter.Drag = 2
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-180, 180)
		emitter.Size = NumberSequence.new(0.35)
		emitter.Transparency = NumberSequence.new(0, 1)
	end)
	Sounds.At("Confetti", parts.Root.Position)
	task.delay(BURST_LIFETIME, function()
		bursts -= 1
	end)
end

-------------------------------------------------------------------------------------------- copies

--- Copies that exist, including those that are still being made.
local copies = 0

--- Makes a copy of a character that nothing of the experience can touch or mistake for the player. Yields.
local function buildCopy(parts: Parts): Model?
	local scale = parts.Character:GetScale()
	local ok, result = pcall(function()
		local description = parts.Humanoid:GetAppliedDescription()
		return Players:CreateHumanoidModelFromDescriptionAsync(description, parts.Humanoid.RigType)
	end)
	if not ok then
		warn(`[Keystone] Could not copy an avatar: {result}`)
		return nil
	end
	local model: Model = result
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		model:Destroy()
		return nil
	end

	model.Name = Disguise.Get("KeystoneCopy")
	for _, instance in model:GetDescendants() do
		if instance:IsA("LuaSourceContainer") then
			instance:Destroy()
		elseif instance:IsA("BasePart") then
			instance.CanCollide = false
			instance.CanTouch = false
			instance.CanQuery = false
		end
	end
	root.Anchored = true
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	-- It never walks, and must not try to stand up by itself while something of Keystone moves it.
	humanoid.EvaluateStateMachine = false
	if scale ~= 1 then
		model:ScaleTo(scale)
	end
	return model
end

--- Puts a finished copy next to a character and lets it dance. Tools can play with it from then on, see Services/Copies.
--- Level is that of whoever made it.
local function placeCopy(player: Player, model: Model, level: number, seconds: number)
	local started = Effects.Start(player, "Clone", function(parts)
		local _, heading = parts.Root.CFrame:ToOrientation()
		local side = CFrame.new(parts.Root.Position)
			* CFrame.Angles(0, heading, 0)
			* CFrame.new(4 * parts.Character:GetScale(), 0, 0)
		model:PivotTo(side)
		model.Parent = Workspace

		local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if not animator then
			animator = Instance.new("Animator")
			animator.Parent = humanoid
		end
		local animation = Instance.new("Animation")
		local id = if humanoid.RigType == Enum.HumanoidRigType.R15 then DANCE.R15 else DANCE.R6
		animation.AnimationId = `rbxassetid://{id}`
		animation.Parent = model
		local track = (animator :: Animator):LoadAnimation(animation)
		track.Looped = true
		track:Play()

		local isOver = false
		local function finish()
			if not isOver then
				Effects.Stop(player, "Clone")
			end
		end
		local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
		local remove = Copies.Add(
			{ Character = model, Humanoid = humanoid, Root = root },
			`{player.DisplayName}'s clone`,
			level,
			track,
			finish
		)
		task.delay(seconds, finish)
		return function()
			isOver = true
			copies -= 1
			remove()
		end
	end, false)
	if not started then
		copies -= 1
		model:Destroy()
	end
end

local function clonePlayers(context: Context, players: { Player }, seconds: number): string
	local visible = onlyVisible(context, players)
	-- A new copy takes the place of the one someone already has.
	for _, player in visible do
		Effects.Stop(player, "Clone")
	end
	local chosen = onlyRoomFor(context, visible, MAX_CLONES - copies, "copies")

	local models: { [Player]: Model } = {}
	local pending, isLate = 0, false
	for _, player in chosen do
		local parts = Characters.Get(player)
		if not parts then
			continue
		end
		pending += 1
		copies += 1
		task.spawn(function()
			local model = buildCopy(parts)
			pending -= 1
			if model and not isLate then
				models[player] = model
			else
				copies -= 1
				if model then
					model:Destroy()
				end
			end
		end)
	end
	local deadline = os.clock() + CLONE_TIMEOUT
	local requested = pending
	while pending > 0 and os.clock() < deadline do
		task.wait()
	end
	isLate = true

	local ready, failed = without(chosen, function(player)
		return requested > 0 and not models[player] and Characters.Get(player) ~= nil
	end)
	if #failed > 0 then
		explain(
			context,
			ready,
			`The avatar of {Format.Players(failed)} could not be copied. Try again in a moment.`
		)
	end
	-- Whoever died or left meanwhile gets none.
	for player, model in models do
		if not Characters.Get(player) then
			copies -= 1
			model:Destroy()
			models[player] = nil
		end
	end
	local level = Permissions.GetRole(context.Executor).Level
	local names = CharacterActions.Each(context, ready, function(player)
		placeCopy(player, models[player], level, seconds)
	end)
	return `Made a dancing copy of {names}.`
end

------------------------------------------------------------------------------------------ commands

local definitions: { Registry.Definition } = {}

type Lasting = {
	Name: string,
	Description: string,
	--- Arguments after the players.
	Args: { Types.ArgSpec }?,
	Effect: string,
	--- What the effect is called when it ends, without an article.
	Noun: string,
	--- The reply, with %s for the players.
	Reply: string,
	Apply: (parts: Parts, layer: Layer, player: Player, ...any) -> (),
}

local function addRemoval(
	name: string,
	effect: string,
	noun: string,
	description: string?,
	aliases: { string }?
)
	table.insert(
		definitions,
		CharacterActions.Removal({
			Name = name,
			Aliases = aliases,
			Category = "Fun",
			Description = description or `Removes {noun}.`,
			Effect = effect,
			Noun = noun,
		})
	)
end

--- Adds a command that starts an effect.
local function addLasting(lasting: Lasting)
	local isOptional = true
	for _, arg in lasting.Args or {} do
		isOptional = isOptional and arg.Default ~= nil
	end
	local args: { Types.ArgSpec } =
		{ { Name = "players", Type = "players", Default = if isOptional then "me" else nil } }
	for _, arg in lasting.Args or {} do
		table.insert(args, arg)
	end
	table.insert(definitions, {
		Name = lasting.Name,
		Category = "Fun",
		Description = lasting.Description,
		Args = args,
		Run = function(context: Context, players: { Player }, ...: any)
			local values = table.pack(...)
			local names = CharacterActions.Each(context, players, function(player)
				Looks.Start(player, lasting.Effect, function(parts, layer)
					lasting.Apply(parts, layer, player, table.unpack(values, 1, values.n))
				end)
			end)
			return string.format(lasting.Reply, names)
		end,
	})
end

--- Adds a command that does something else with its players.
local function add(
	name: string,
	description: string,
	args: { Types.ArgSpec },
	run: (context: Context, ...any) -> string?
)
	table.insert(definitions, {
		Name = name,
		Category = "Fun",
		Description = description,
		Args = args,
		Run = run,
	})
end

local SOMEONE: Types.ArgSpec = { Name = "players", Type = "players" }
local ANYONE: Types.ArgSpec = { Name = "players", Type = "players", Default = "me" }

addLasting({
	Name = "rainbow",
	Description = "Lets players shine in slowly changing colors.",
	Effect = "Rainbow",
	Noun = "rainbow",
	Reply = "Gave %s a rainbow.",
	Apply = addRainbow,
})
addRemoval("unrainbow", "Rainbow", "rainbow")

addLasting({
	Name = "color",
	Description = "Covers players in one color from head to toe.",
	Args = { { Name = "color", Type = "color" } },
	Effect = "Color",
	Noun = "color",
	Reply = "Colored %s.",
	Apply = function(parts, layer, player, color)
		paint(player, parts, layer, color)
	end,
})
addRemoval("uncolor", "Color", "color", "Gives players their own colors back after color.")

addLasting({
	Name = "material",
	Description = "Makes players look like gold, ice, glass, a ghost and more.",
	Args = { { Name = "material", Type = "option", Options = MATERIAL_NAMES } },
	Effect = "Material",
	Noun = "material",
	Reply = "Gave %s a new material.",
	Apply = function(parts, layer, player, name)
		local preset = MATERIALS[name]
		paint(player, parts, layer, preset.Color, preset)
	end,
})
addRemoval("unmaterial", "Material", "material", "Undoes material.")

addLasting({
	Name = "trail",
	Description = "Leaves a colored trail behind players.",
	Args = { { Name = "color", Type = "color", Default = "cyan" } },
	Effect = "Trail",
	Noun = "trail",
	Reply = "Gave %s a trail.",
	Apply = addTrail,
})
addRemoval("untrail", "Trail", "trail")

add("headsize", "Changes the size of players' heads. 1 is the normal size.", {
	SOMEONE,
	{ Name = "scale", Type = "number", Min = 0.5, Max = 4 },
}, function(context, players, scale)
	return `Set the head size of {stretch(context, players, "HeadSize", "HeadScale", scale)} to {Format.Number(
		scale
	)}.`
end)
add("bighead", "Gives players a big head.", { ANYONE }, function(context, players)
	return `Gave {stretch(context, players, "HeadSize", "HeadScale", 2.5)} a big head.`
end)
addRemoval("unheadsize", "HeadSize", "head size", "Undoes headsize and bighead.", { "unbighead" })

add("width", "Makes players wider or thinner. 1 is the normal width.", {
	SOMEONE,
	{ Name = "scale", Type = "number", Min = 0.3, Max = 3 },
}, function(context, players, scale)
	return `Set the width of {stretch(context, players, "Width", "BodyWidthScale", scale)} to {Format.Number(
		scale
	)}.`
end)
addRemoval("unwidth", "Width", "width", "Puts the width of players back to normal.")

add("paper", "Makes players as flat as paper.", { ANYONE }, function(context, players)
	return `Made {stretch(context, players, "Paper", "BodyDepthScale", 0.1)} flat.`
end)
addRemoval("unpaper", "Paper", "paper look", "Makes flat players normal again.")

add("giant", "Makes players three times as big.", { ANYONE }, function(context, players)
	return setSize(context, players, 3)
end)
add("tiny", "Makes players less than half as big.", { ANYONE }, function(context, players)
	return setSize(context, players, 0.4)
end)
addRemoval(
	"unsize",
	"Size",
	"size change",
	"Puts players back to their normal size after giant, tiny or size.",
	{ "ungiant", "untiny" }
)

addLasting({
	Name = "hearts",
	Description = "Lets hearts circle around players.",
	Effect = "Hearts",
	Noun = "hearts",
	Reply = "Gave %s hearts.",
	Apply = addHearts,
})
addRemoval("unhearts", "Hearts", "hearts")

addLasting({
	Name = "bubbles",
	Description = "Lets bubbles float around players.",
	Effect = "Bubbles",
	Noun = "bubbles",
	Reply = "Gave %s bubbles.",
	Apply = addBubbles,
})
addRemoval("unbubbles", "Bubbles", "bubbles")

addLasting({
	Name = "halo",
	Description = "Puts a halo above players.",
	Effect = "Halo",
	Noun = "halo",
	Reply = "Gave %s a halo.",
	Apply = addHalo,
})
addRemoval("unhalo", "Halo", "halo")

addLasting({
	Name = "crown",
	Description = "Puts a golden crown on players.",
	Effect = "Crown",
	Noun = "crown",
	Reply = "Crowned %s.",
	Apply = addCrown,
})
addRemoval("uncrown", "Crown", "crown")

addLasting({
	Name = "cape",
	Description = "Puts a cape on players.",
	Args = { { Name = "color", Type = "color", Default = "red" } },
	Effect = "Cape",
	Noun = "cape",
	Reply = "Gave %s a cape.",
	Apply = addCape,
})
addRemoval("uncape", "Cape", "cape")

addLasting({
	Name = "balloon",
	Description = "Gives players a balloon on a string.",
	Args = { { Name = "color", Type = "color", Default = "red" } },
	Effect = "Balloon",
	Noun = "balloon",
	Reply = "Gave %s a balloon.",
	Apply = addBalloon,
})
addRemoval("unballoon", "Balloon", "balloon")

addLasting({
	Name = "noface",
	Description = "Takes away players' faces.",
	Effect = "NoFace",
	Noun = "blank face",
	Reply = "Took away the face of %s.",
	Apply = removeFace,
})
addRemoval("face", "NoFace", "blank face", "Gives players their face back after noface.", { "unnoface" })

add("title", "Shows a text above players, filtered by Roblox.", {
	SOMEONE,
	{ Name = "text", Type = "text", MaxLength = MAX_TITLE_LENGTH },
}, function(context, players, text)
	if not string.find(text, "%S") then
		context:Fail("A title needs some text.")
	end
	CharacterActions.Require(context, players)
	local filtered, problem = Filter.Submit(context.Executor, text)
	if not filtered then
		context:Fail(problem :: string)
	end
	local names = CharacterActions.Each(context, players, function(player)
		Looks.Start(player, "Title", function(parts, layer)
			addTitle(parts, layer, filtered :: string)
		end)
	end)
	return `Gave {names} a title.`
end)
definitions[#definitions].WritesText = true
addRemoval("untitle", "Title", "title")

add("hat", "Puts a hat or another accessory from the Roblox catalogue on players.", {
	SOMEONE,
	{
		Name = "catalogId",
		Type = "integer",
		Description = "The number in the item's link",
		Min = 1,
		Max = 1e15,
	},
}, function(context, players, id)
	local accessory, text = fetchAccessory(id)
	if not accessory then
		context:Fail(text)
	end
	local names = CharacterActions.Each(context, players, function(player)
		Looks.Start(player, "Hat", function(parts, layer)
			wearHat(parts, layer, accessory :: Accessory)
		end)
	end)
	return `Put {text} on {names}.`
end)
addRemoval("unhat", "Hat", "hat", "Takes off what hat put on. Other accessories stay.")

add("confetti", "Throws confetti over players.", { ANYONE }, function(context, players)
	local visible = onlyVisible(context, players)
	local chosen = onlyRoomFor(context, visible, MAX_BURSTS - bursts, "shows")
	local names = CharacterActions.Each(context, chosen, function(_, parts)
		throwConfetti(parts)
	end)
	return `Threw confetti over {names}.`
end)

add(
	"clone",
	"Puts a dancing copy next to players. Tools such as the gravity gun and the rocket launcher work on it.",
	{
		ANYONE,
		{
			Name = "seconds",
			Type = "number",
			Description = "How long it stays, unless they respawn",
			Default = tostring(CLONE_SECONDS),
			Min = LEAST_CLONE_SECONDS,
			Max = MOST_CLONE_SECONDS,
		},
	},
	clonePlayers
)
addRemoval("unclone", "Clone", "copy", "Removes the dancing copy of players.")

add("clearfx", "Ends every fun effect on players and gives them their normal size.", {
	ANYONE,
}, function(context, players)
	local cleared: { Player } = {}
	for _, player in players do
		local any = false
		for _, effect in CharacterActions.EffectsIn("Fun") do
			any = Effects.Stop(player, effect) or any
		end
		if any then
			table.insert(cleared, player)
		end
	end
	if #cleared == 0 then
		context:Nothing(`There are no fun effects on {Format.Players(players)}.`)
	end
	return `Ended the fun effects on {Format.Players(cleared)}.`
end)

return Registry.AllowUnattended(definitions)
