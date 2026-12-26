--!strict
--[[
	The characters near this player that wear something of a name that the server put on them, such as a jetpack, so that what is
	drawn around it is drawn for everybody. Every device finds them by itself, and nothing is sent.

		Wearers(scope, "KeystoneJetpack", function(own, model, player) return { ... } end, function(value, dt) ... end)

	The scope that make gets ends when the thing is taken off, its wearer dies or leaves, or is far away.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Disguise = require("@Shared/Disguise")
local Scope = require("@Client/Core/Scope")

--- Somebody who wears it, and how they move. Hidden while nobody can see the thing, such as on somebody invisible.
export type Wearer = {
	Player: Player,
	Character: Model,
	Root: BasePart,
	Model: Model,
	Velocity: Vector3,
	--- What the velocity was in the last frame.
	Before: Vector3,
	IsHidden: boolean,
}

type Entry = { Wearer: Wearer, Value: any, Scope: Scope.Scope }

--- Seconds between looks at who wears one, and studs from the camera within which it is worth it.
local LOOK, SEEN = 0.25, 320
local HIDDEN = 0.95

return function<T>(
	scope: Scope.Scope,
	name: string,
	make: (own: Scope.Scope, wearer: Wearer) -> T,
	animate: (value: T, wearer: Wearer, dt: number) -> (),
	finish: ((value: T, wearer: Wearer) -> ())?
)
	local entries: { [Player]: Entry } = {}
	local running: RBXScriptConnection? = nil

	local function find(player: Player): (Model?, BasePart?)
		local character = player.Character
		local model = character and character:FindFirstChild(Disguise.Get(name))
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if model and model:IsA("Model") and root and root:IsA("BasePart") then
			return model, root
		end
		return nil, nil
	end
	local function drop(player: Player)
		local entry = entries[player]
		if entry then
			entries[player] = nil
			if finish then
				finish(entry.Value, entry.Wearer)
			end
			entry.Scope:Destroy()
		end
	end
	local function step(delta: number)
		local dt = math.min(delta, 0.1)
		for player, entry in entries do
			local wearer = entry.Wearer
			if not wearer.Model:IsDescendantOf(Workspace) then
				drop(player)
				continue
			end
			wearer.Before, wearer.Velocity = wearer.Velocity, wearer.Root.AssemblyLinearVelocity
			animate(entry.Value, wearer, dt)
		end
	end
	local function look()
		local camera = Workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else nil
		for player, entry in entries do
			if player.Parent ~= Players or find(player) ~= entry.Wearer.Model then
				drop(player)
			end
		end
		for _, player in Players:GetPlayers() do
			local model, root = find(player)
			local first = if model then model:FindFirstChildWhichIsA("BasePart") else nil
			if not model or not root or not first then
				continue
			end
			local isNear = eye ~= nil and (root.Position - eye).Magnitude < SEEN
			local entry = entries[player]
			if not isNear then
				drop(player)
			elseif entry then
				entry.Wearer.IsHidden = first.Transparency > HIDDEN
			else
				local velocity = root.AssemblyLinearVelocity
				local wearer: Wearer = {
					Player = player,
					Character = player.Character :: Model,
					Root = root,
					Model = model,
					Velocity = velocity,
					Before = velocity,
					IsHidden = first.Transparency > HIDDEN,
				}
				local own = scope:Child()
				entries[player] = { Wearer = wearer, Value = make(own, wearer), Scope = own }
			end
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
			look()
			task.wait(LOOK)
		end
	end))
	scope:Add(function()
		if running then
			running:Disconnect()
		end
		for player in entries do
			drop(player)
		end
	end)
end
