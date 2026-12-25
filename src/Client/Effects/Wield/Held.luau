--!strict
--[[
	The tools of one kind that people near this player hold, so that what moves on them moves. Every device does that for
	itself, and nothing is sent.

		local held = Held.new(scope, "KeystoneTank", function(tool) return { ... } end, function(value, delta) ... end)
		local tank = held.Get(player)

	A tool has two kinds of parts that move: those with a Weld, whose C0 is changed here, and the tool as a whole, which jumps
	back in the hand when it fires.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Disguise = require(Client.Parent.Shared.Disguise)
local Motion = require(Client.Theme.Motion)
local Scope = require(Client.Core.Scope)

--- A part of a tool that moves, and where it is when it doesn't.
export type Piece = { Part: BasePart, Weld: Weld, At: CFrame, Size: Vector3 }
export type Held<T> = {
	--- What somebody holds, if it is such a tool and near enough to be seen.
	Get: (player: Player?) -> T?,
	--- Lets a tool jump back by some studs and up by some degrees, and settle again.
	Kick: (player: Player?, back: number, degrees: number) -> (),
}

type Entry = {
	Tool: Tool,
	Value: any,
	--- What is left of the last kick, from 1 to 0, and how strong it was.
	Kick: number,
	Back: number,
	Angle: number,
	Grip: Weld?,
}

--- Seconds between looks at who holds what, and studs from the camera within which it is worth it.
local LOOK, SEEN = 0.25, 160
--- Seconds in which a kick settles.
local SETTLE = 0.45

local Held = {}

--- The body with a mark, see ToolShows.Hold, once it is on this device.
function Held.FindMarked(mark: number): Model?
	for _, body in CollectionService:GetTagged(Disguise.Get("KeystoneBody")) do
		if body:IsA("Model") and body:GetAttribute(Disguise.Get("Bot")) == mark then
			return body
		end
	end
	return nil
end

--- The parts with a name that Disguise is asked for, in the order that they were made.
function Held.Pieces(tool: Tool, name: string): { Piece }
	local pieces: { Piece } = {}
	for _, part in tool:GetChildren() do
		local weld = part:FindFirstChildOfClass("Weld")
		if part:IsA("BasePart") and weld and part.Name == Disguise.Get(name) then
			table.insert(pieces, { Part = part, Weld = weld, At = weld.C0, Size = part.Size })
		end
	end
	return pieces
end

--- What Roblox holds a tool with.
local function findGrip(tool: Tool): Weld?
	local character = tool.Parent
	local hand = character
		and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm"))
	local grip = hand and hand:FindFirstChild("RightGrip")
	return if grip and grip:IsA("Weld") then grip else nil
end

function Held.new<T>(
	scope: Scope.Scope,
	marker: string,
	make: (tool: Tool, holder: Player) -> T,
	animate: (value: T, delta: number) -> ()
): Held<T>
	local entries: { [Player]: Entry } = {}
	local running: RBXScriptConnection? = nil
	local name = Disguise.Get(marker)

	local function settle(entry: Entry)
		entry.Kick = 0
		if entry.Grip and entry.Grip.Parent then
			entry.Grip.C1 = entry.Tool.Grip
		end
		entry.Grip = nil
	end
	local function step(delta: number)
		for _, entry in entries do
			animate(entry.Value, delta)
			if entry.Kick <= 0 then
				continue
			end
			entry.Kick -= delta / SETTLE
			local grip = entry.Grip
			if entry.Kick <= 0 or not grip or not grip.Parent then
				settle(entry)
				continue
			end
			local much = entry.Kick * entry.Kick
			local jump = CFrame.new(0, 0, entry.Back * much)
				* CFrame.Angles(math.rad(entry.Angle) * much, 0, 0)
			grip.C1 = entry.Tool.Grip * jump:Inverse()
		end
	end

	local function find(player: Player): Tool?
		for _, child in if player.Character then player.Character:GetChildren() else {} do
			if child:IsA("Tool") and child:FindFirstChild(name) then
				return child
			end
		end
		return nil
	end
	local function look(player: Player, eye: Vector3?)
		local tool = find(player)
		local handle = tool and tool:FindFirstChild("Handle")
		local isNear = handle ~= nil
			and handle:IsA("BasePart")
			and eye ~= nil
			and (handle.Position - eye).Magnitude < SEEN
		local entry = entries[player]
		if entry and (entry.Tool ~= tool or not isNear) then
			settle(entry)
			entries[player] = nil
			entry = nil :: any
		end
		if tool and isNear and not entry then
			entries[player] = { Tool = tool, Value = make(tool, player), Kick = 0, Back = 0, Angle = 0 }
		end
	end
	local function lookAtAll()
		local camera = Workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else nil
		for player, entry in entries do
			if player.Parent ~= Players then
				settle(entry)
				entries[player] = nil
			end
		end
		for _, player in Players:GetPlayers() do
			look(player, eye)
		end
		if next(entries) and not running then
			running = RunService.PreRender:Connect(step)
		elseif not next(entries) and running then
			running:Disconnect()
			running = nil
		end
	end
	scope:Add(task.spawn(function()
		while true do
			lookAtAll()
			task.wait(LOOK)
		end
	end))
	scope:Add(function()
		if running then
			running:Disconnect()
		end
		for _, entry in entries do
			settle(entry)
		end
		table.clear(entries)
	end)

	local function get(player: Player?): Entry?
		if not player then
			return nil
		end
		if not entries[player] then
			-- They may have taken it out just now. Only at them, since this is asked in every frame for somebody far away.
			local camera = Workspace.CurrentCamera
			look(player, if camera then camera.CFrame.Position else nil)
			if entries[player] and not running then
				running = RunService.PreRender:Connect(step)
			end
		end
		return entries[player]
	end
	return {
		Get = function(player)
			local entry = get(player)
			return if entry then entry.Value else nil
		end,
		Kick = function(player, back, degrees)
			local entry = get(player)
			if entry and not Motion.Reduced:get() then
				entry.Kick, entry.Back, entry.Angle = 1, back, degrees
				entry.Grip = findGrip(entry.Tool)
			end
		end,
	}
end

--- Where something leaves a tool that somebody holds: a part of it, or in front of them when it isn't here.
function Held.Muzzle(player: Player?, part: BasePart?): Vector3?
	if part and part:IsDescendantOf(Workspace) then
		return part.Position
	end
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then (root.CFrame * CFrame.new(1.4, 1, -3)).Position else nil
end

return Held
