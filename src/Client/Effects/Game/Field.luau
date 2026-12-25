--!strict
--[[
	The edge of the field, as a row of thin lights that stand along it. They only show up near the player and get brighter the
	closer they are, so nobody runs out of it by mistake and nothing is in the way of anybody else.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local GameTypes = require(Client.Parent.Shared.GameTypes)
local Make = require(Client.Effects.Wield.Make)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

--- Lights, studs between them, how high they are, and from how far away the first can be seen.
local COUNT, GAP, HEIGHT, SEEN = 17, 5, 26, 55
--- How much shines through them at the edge itself.
local CLEAREST = 0.25

local FLAT = Vector3.new(1, 0, 1)

return function(scope: Scope.Scope, middle: Vector3, radius: number, outside: State.State<number?>)
	local folder = New(scope, "Folder", { Name = "KeystoneField" })
	local posts: { Part } = {}
	for index = 1, COUNT do
		posts[index] = Make.Part(scope, {
			Name = "Light",
			Material = Enum.Material.Neon,
			Color = Theme.color("Danger"),
			Transparency = 1,
			Size = Vector3.new(0.25, HEIGHT, 0.25),
			Parent = folder,
		})
	end
	folder.Parent = Workspace
	local step = GAP / radius
	local since: number? = nil
	local wasSeen = false
	scope:Connect(RunService.PreRender, function()
		local character = (Players.LocalPlayer :: Player).Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			-- Between two lives nobody has to come back.
			since = nil
			outside:set(nil)
			return
		end
		local away = (root.Position - middle) * FLAT
		local distance = away.Magnitude
		if distance > radius then
			local start = since or os.clock()
			since = start
			outside:set(math.max(math.ceil(GameTypes.OUTSIDE_SECONDS - (os.clock() - start)), 0))
		else
			since = nil
			outside:set(nil)
		end
		local near = math.abs(distance - radius)
		if near > SEEN then
			if wasSeen then
				wasSeen = false
				for _, post in posts do
					post.Transparency = 1
				end
			end
			return
		end
		wasSeen = true
		-- Each stays where it is while the player walks along.
		local angle = math.round(math.atan2(away.Z, away.X) / step) * step
		for index, post in posts do
			local at = angle + (index - (COUNT + 1) / 2) * step
			local place = middle + Vector3.new(math.cos(at), 0, math.sin(at)) * radius
			local far = ((place - root.Position) * FLAT).Magnitude
			post.CFrame = CFrame.new(place.X, root.Position.Y + HEIGHT / 2 - 6, place.Z)
			post.Transparency = 1 - (1 - CLEAREST) * math.clamp(1 - far / SEEN, 0, 1)
		end
	end)
end
