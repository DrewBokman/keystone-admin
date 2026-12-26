--!strict
--[[
	Holds characters in place, for as long as somebody wants them held.

		local release = Hold.Start(player, parts)
		release()

	Anchoring once isn't enough: someone who cheats can take the anchor off on their own device. So every frame the
	server checks that they are where they should be and puts them back if not, and several times a second it sends
	the anchor and the place to every device again. A value that is the same isn't sent, which is why both are
	changed for that, by nothing that anybody could see.

	Only Characters.Teleport and moves announced to Allowances take someone who is held elsewhere.
	Scripts of the experience that move them in other ways are undone as well.

	Whom the experience had anchored itself stays anchored in the end, unless it took its anchor off meanwhile.
]]

local RunService = game:GetService("RunService")

local Allowances = require("@Features/AntiCheat/Server/AntiCheat/Movement/Allowances")

--- What this needs of Characters.Parts.
type Parts = { Character: Model, Humanoid: Humanoid, Root: BasePart }
type Held = {
	Player: Player,
	Parts: Parts,
	Place: CFrame,
	--- Whether the experience holds them as well, so that they stay anchored.
	WasAnchored: boolean,
	--- How many want them held, such as an admin and the anti-cheat at the same time.
	Count: number,
	--- Parts that came off the character, and were anchored on their own.
	Loose: { BasePart },
	SentAt: number,
	--- The side that they were last moved to for sending the place.
	IsNudged: boolean,
}

--- Seconds between sending the anchor and the place again.
local SEND_INTERVAL = 0.1
--- Studs that the place changes by for being sent.
local NUDGE = 0.002
--- Studs, and the sine of the angle, that someone can be off before they are put back at once.
local OFF_PLACE = 0.05
local OFF_ANGLE = 0.02
--- Studs around the end of an announced move that count as having arrived.
local ARRIVED = 12

local Hold = {}

local held: { [BasePart]: Held } = {}
local connection: RBXScriptConnection? = nil

--- Takes someone out of a seat, which would be held along with its vehicle.
local function leaveSeat(humanoid: Humanoid)
	local seat = humanoid.SeatPart
	if seat then
		humanoid.Sit = false
		local weld = seat:FindFirstChild("SeatWeld")
		if weld then
			weld:Destroy()
		end
	end
end

local function isOff(root: BasePart, place: CFrame): boolean
	local now = root.CFrame
	-- Written so that a position that isn't a number is off, too.
	return not (
		(now.Position - place.Position).Magnitude <= OFF_PLACE
		and now.LookVector:Cross(place.LookVector).Magnitude <= OFF_ANGLE
		and now.LookVector:Dot(place.LookVector) > 0
		and now.UpVector:Dot(place.UpVector) > 0.99
	)
end

--- Anchors parts whose joints are gone, since the anchor of the root doesn't hold those.
local function holdLoose(entry: Held)
	local root = entry.Parts.Root
	for _, part in entry.Parts.Character:GetDescendants() do
		if part:IsA("BasePart") and part ~= root and not part.Anchored then
			if part.AssemblyRootPart ~= root.AssemblyRootPart then
				part.Anchored = true
				table.insert(entry.Loose, part)
			end
		end
	end
end

local function put(entry: Held)
	local root = entry.Parts.Root
	root.CFrame = if entry.IsNudged then entry.Place + Vector3.new(0, NUDGE, 0) else entry.Place
end

local function keep(root: BasePart, entry: Held, now: number)
	leaveSeat(entry.Parts.Humanoid)
	local wasLoose = not root.Anchored
	if wasLoose then
		-- Such as at the end of a countdown, after which nobody else would let go of them.
		entry.WasAnchored = false
	end
	local off = isOff(root, entry.Place)
	if off then
		local to = Allowances.TakeMove(entry.Player, root.Position, ARRIVED, now)
		-- Not a move that brought them where they are held already.
		if to and (to - entry.Place.Position).Magnitude > ARRIVED then
			entry.Place = root.CFrame
			off = false
		end
	end
	local isDue = now - entry.SentAt >= SEND_INTERVAL
	if not (wasLoose or off or isDue) then
		return
	end
	entry.SentAt = now
	entry.IsNudged = not entry.IsNudged
	-- Off and on again at once, so that it counts as changed. Nothing moves in between.
	root.Anchored = false
	root.Anchored = true
	put(entry)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	-- A body falls apart, which is as it should be.
	if entry.Parts.Humanoid.Health > 0 then
		holdLoose(entry)
	end
end

local function step()
	local now = os.clock()
	for root, entry in held do
		if root:IsDescendantOf(game) then
			keep(root, entry, now)
		end
	end
end

--- Holds a character where it is. Returns a function that lets go of it, unless somebody else holds it as well. It
--- can be called again without harm.
function Hold.Start(player: Player, parts: Parts): () -> ()
	local root = parts.Root
	local entry = held[root]
	if not entry then
		leaveSeat(parts.Humanoid)
		entry = {
			Player = player,
			Parts = parts,
			Place = root.CFrame,
			WasAnchored = root.Anchored,
			Count = 0,
			Loose = {},
			SentAt = os.clock(),
			IsNudged = false,
		}
		held[root] = entry
		root.Anchored = true
	end
	entry.Count += 1
	connection = connection or RunService.Heartbeat:Connect(step)

	local isOver = false
	return function()
		if isOver then
			return
		end
		isOver = true
		entry.Count -= 1
		if entry.Count > 0 then
			return
		end
		held[root] = nil
		if not isOff(root, entry.Place) then
			root.CFrame = entry.Place
		end
		if not entry.WasAnchored then
			root.Anchored = false
		end
		for _, part in entry.Loose do
			part.Anchored = false
		end
		if connection and next(held) == nil then
			connection:Disconnect()
			connection = nil
		end
	end
end

--- Where someone is held, or nil when they aren't.
function Hold.GetPlace(root: BasePart): Vector3?
	local entry = held[root]
	return if entry then entry.Place.Position else nil
end

--- Goes on holding someone where they are now. Call it right after moving them.
function Hold.NoteMoved(root: BasePart)
	local entry = held[root]
	if entry then
		entry.Place = root.CFrame
	end
end

return Hold
