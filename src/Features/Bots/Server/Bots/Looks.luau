--!strict
--[[
	What bots look like, for devices: one model for each look, which all bots that have it share. Devices copy it as often as they
	draw one near them, see Client/Effects/Horde, so a thousand bots like one player are one avatar for the server.

		local look = Looks.Add(userId, parts, set, "Bob's bot")
		Looks.Release(look)

	Whoever joins later gets all looks with the effect. Nothing in here says whose look it is but the tag that everybody can read.
]]

local Audience = require("@Server/Services/Audience")
local Characters = require("@Server/Characters")
local Disguise = require("@Shared/Disguise")
local HordeWire = require("@Features/Bots/Shared/HordeWire")
local Network = require("@Server/Network")
local Poses = require("./Poses")
local Readings = require("@Server/Services/Readings")

export type Look = {
	--- What devices know of it.
	Shown: HordeWire.Look,
	--- Its body, in the folder that devices see. A body for holding is a copy of it.
	Body: Characters.Parts,
	UserId: number,
	--- What it is made of, for finding the same one again.
	Print: string,
	Health: number,
	Users: number,
}

local Looks = {
	--- The most at once: what a byte can say.
	MOST = 255,
	--- What the effect starts with on a device that joins. Always up to date.
	Params = { Epoch = 0, Bodies = "", Looks = {} } :: HordeWire.Params,
}

--- The most ids of bots that are gone in one message.
local GONE = 500

--- Seconds that devices need for the pieces of the last bots.
local PIECES = 4

local all: { [number]: Look } = {}
local lastIndex = 0
--- The folder with their bodies, as long as there are any.
local folder: Folder? = nil
--- When the last look went. Pieces of its bots may still lie around then.
local endedAt = -math.huge
--- Bots that are gone, until devices are told.
local gone: { number } = {}

local audience = Audience.new("Horde", Looks.Params :: any, function()
	return #Looks.Params.Looks > 0 or os.clock() - endedAt < PIECES
end)

--- Gets every device ready for bots. When none are left of the last ones they get another epoch, so that nothing late about those
--- is taken for news of the new ones.
function Looks.Wake(isNew: boolean)
	Looks.Params.Bodies = Disguise.Get("Bodies")
	if isNew then
		Looks.Params.Epoch = Looks.Params.Epoch % 255 + 1
		table.clear(gone)
		audience.Send({ Epoch = Looks.Params.Epoch })
	end
	audience.Wake()
end

--- What a body is made of, in a line that is the same for the same avatar.
local function printOf(parts: Characters.Parts, tag: string, gait: string?): string
	local pieces = { tag, gait or "", tostring(parts.Character:GetScale()) }
	for _, instance in parts.Character:GetDescendants() do
		if instance:IsA("MeshPart") then
			table.insert(
				pieces,
				`{instance.Name} {instance.Size} {instance.Color} {instance.MeshId} {instance.TextureID}`
			)
		elseif instance:IsA("BasePart") then
			table.insert(pieces, `{instance.Name} {instance.Size} {instance.Color}`)
		elseif instance:IsA("Shirt") then
			table.insert(pieces, instance.ShirtTemplate)
		elseif instance:IsA("Pants") then
			table.insert(pieces, instance.PantsTemplate)
		elseif instance:IsA("Decal") then
			table.insert(pieces, `{instance.Name} {instance.Texture}`)
		elseif instance:IsA("SpecialMesh") then
			table.insert(pieces, `{instance.MeshId} {instance.TextureId}`)
		elseif instance:IsA("CharacterMesh") then
			table.insert(pieces, `{instance.BodyPart.Name} {instance.MeshId} {instance.OverlayTextureId}`)
		end
	end
	table.sort(pieces)
	return table.concat(pieces, "|")
end

--[[
	Takes a body that Copies.Build made and uses it as a look for one user, until Release. When bots with the same look are there
	already it is theirs, and the body is destroyed. Nil when there are too many different ones. Gait is for those that don't move
	like people, see HordeWire. The tag can be empty for none.
]]
function Looks.Add(userId: number, parts: Characters.Parts, set: Poses.Set, tag: string, gait: string?): Look?
	local print = printOf(parts, tag, gait)
	for _, look in all do
		if look.UserId == userId and look.Print == print then
			parts.Character:Destroy()
			look.Users += 1
			return look
		end
	end
	local index: number? = nil
	for step = 1, Looks.MOST do
		-- Not one that has just gone, whose bots may still be on their way to somebody.
		local try = (lastIndex + step - 1) % Looks.MOST + 1
		if not all[try] then
			index = try
			break
		end
	end
	if not index then
		parts.Character:Destroy()
		return nil
	end
	lastIndex = index
	local model = parts.Character
	model.Name = Disguise.Draw("Body")
	model.Archivable = true
	if not parts.Humanoid:FindFirstChildOfClass("Animator") then
		Instance.new("Animator").Parent = parts.Humanoid
	end
	model:PivotTo(CFrame.identity)
	-- Some hair has a camera inside, for its picture in the catalog. Roblox sends no camera to devices, so they would wait for
	-- it for as long as the bot exists.
	for _, instance in model:GetDescendants() do
		if instance:IsA("Camera") then
			instance:Destroy()
		end
	end
	-- So that a device knows when all of it has arrived.
	model:SetAttribute(Disguise.Get("Size"), #model:GetDescendants())
	local isR15 = parts.Humanoid.RigType == Enum.HumanoidRigType.R15
	local shown: HordeWire.Look = {
		Index = index,
		Body = model.Name,
		IsR15 = isR15,
		Scale = model:GetScale(),
		Foot = Readings.StandingHeight(parts),
		Tag = tag,
		Set = Poses.Complete(set, isR15),
		Gait = gait,
	}
	local look: Look = {
		Shown = shown,
		Body = parts,
		UserId = userId,
		Print = print,
		Health = parts.Humanoid.MaxHealth,
		Users = 1,
	}
	all[index] = look
	table.insert(Looks.Params.Looks, shown)
	if not folder then
		local new = Instance.new("Folder")
		new.Name = Disguise.Get("Bodies")
		new.Parent = Network.GetFolder()
		folder = new
	end
	model.Parent = folder
	audience.Send({ Look = shown })
	return look
end

--- Ends one use of a look. The last one takes it along.
function Looks.Release(look: Look)
	look.Users -= 1
	if look.Users <= 0 and all[look.Shown.Index] == look then
		all[look.Shown.Index] = nil
		endedAt = os.clock()
		Audience.Forget(Looks.Params.Looks, look.Shown)
		look.Body.Character:Destroy()
		if folder and #Looks.Params.Looks == 0 then
			folder:Destroy()
			folder = nil
		end
	end
end

--- Notes that a bot isn't there any more, or somewhere else at once under another number.
function Looks.Gone(id: number)
	table.insert(gone, id)
end

--- Tells devices who is gone. Call it before anything new is sent about others.
function Looks.Flush()
	for first = 1, #gone, GONE do
		audience.Send({ Gone = table.move(gone, first, math.min(first + GONE - 1, #gone), 1, {}) })
	end
	table.clear(gone)
end

return Looks
