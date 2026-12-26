--!strict
--[[
	Shows who is down and needs help, over their heads and through walls, with a bar that fills while somebody stands next to them.
	Nobody sees one over their own head, since theirs is on the screen.
]]

local Players = game:GetService("Players")

local Client = script.Parent.Parent.Parent
local Label = require(Client.Components.Label)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Stage = require(script.Parent.Stage)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

type Mark = { Scope: Scope.Scope, Character: Model, Helped: State.State<number> }

local FILLS: Motion.Preset = { Speed = 14, Bounce = 0 }

return function(scope: Scope.Scope, parent: Instance, rows: State.State<{ [number]: Stage.Row }>)
	local marks: { [number]: Mark } = {}
	local own = (Players.LocalPlayer :: Player).UserId

	local function mark(id: number, character: Model, helped: number)
		local life = scope:Child()
		local value = State.value(helped)
		local filled = Motion.follow(life, value, FILLS)
		New(life, "Highlight", {
			Name = "KeystoneOutline",
			Adornee = character,
			DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
			FillColor = Theme.color("Warning"),
			OutlineColor = Theme.color("Warning"),
			FillTransparency = 0.8,
			OutlineTransparency = 0,
			Parent = parent,
		})
		New(life, "BillboardGui", {
			Name = "KeystoneRole",
			Adornee = character:FindFirstChild("Head") or character.PrimaryPart,
			AlwaysOnTop = true,
			Size = UDim2.fromOffset(120, 32),
			StudsOffsetWorldSpace = Vector3.new(0, 3.2, 0),
			ResetOnSpawn = false,
			Parent = parent,
		}, {
			New(life, "Frame", {
				Name = "Down",
				AnchorPoint = Vector2.new(0.5, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0, 1),
				BackgroundTransparency = 0,
				BackgroundColor3 = Theme.color("Warning"),
				ClipsDescendants = true,
			}, {
				Shape.corner(life, "Control"),
				New(life, "Frame", {
					Name = "Bar",
					AnchorPoint = Vector2.new(0, 1),
					Position = UDim2.fromScale(0, 1),
					Size = State.computed(life, { filled }, function(share)
						return UDim2.new(share, 0, 0, 6)
					end),
					BackgroundTransparency = 0,
					BackgroundColor3 = Theme.color("Base"),
				}),
				Label(life, {
					Text = State.computed(life, { value }, function(share)
						return if share > 0 then "Stay here" else "Help me up"
					end),
					Size = "Small",
					Font = "SemiBold",
					Color = "OnDanger",
					Props = {
						Name = "Text",
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.new(0, 0, 1, -4),
					},
				}) :: Instance,
				Shape.padding(life, 0, 0),
			}),
		})
		marks[id] = { Scope = life, Character = character, Helped = value }
	end

	local function look()
		local now = rows:get()
		for id, one in table.clone(marks) do
			local row = now[id]
			local player = Players:GetPlayerByUserId(id)
			if not row or row.State ~= "down" or not player or player.Character ~= one.Character then
				one.Scope:Destroy()
				marks[id] = nil
			end
		end
		for id, row in now do
			local player = if row.State == "down" and id ~= own then Players:GetPlayerByUserId(id) else nil
			local character = player and player.Character
			local known = marks[id]
			if known then
				known.Helped:set(row.Helped)
			elseif character then
				mark(id, character, row.Helped)
			end
		end
	end
	scope:Add(rows:observe(look))
end
