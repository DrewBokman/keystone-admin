--!strict
--[[
	Being stuck in snow up to the chest, for this player. It only counts how far they have dug themselves out and shows it; Swim
	holds them there. Moving and jumping both dig, somebody who walks around right next to them helps, and whoever does nothing
	comes free as well after a while, so nobody is ever left in it.
]]

local Players = game:GetService("Players")

local Client = script.Parent.Parent.Parent
local LocalCharacter = require(Client.LocalCharacter)
local MoveInput = require(Client.MoveInput)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Sign = require(script.Parent.Sign)
local Sounds = require(Client.Sounds)
local Stage = require(script.Parent.Stage)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Buried = {
	IsIn: () -> boolean,
	--- Begins it for somebody who looks that way, under so many studs of snow. False when they had it already: once is enough.
	Begin: (look: Vector3, depth: number) -> boolean,
	--- Digs for a moment. True when they are out.
	Step: (own: LocalCharacter.Parts, dt: number) -> boolean,
	Leave: () -> (),
	--- How they are turned by what they do right now, and the way that they look.
	Struggle: () -> CFrame,
	Facing: Vector3,
}

--- Parts of the snow that are dug away per second: without doing anything, by moving, by holding jump, and by each jump.
local ALONE, MOVES, HOLDS, JUMPS = 1 / 12, 0.12, 0.06, 0.05
--- Seconds between jumps that count.
local AGAIN = 0.2
--- How much quicker it is with somebody else there, and how close, in studs, and how fast they have to be at least.
local HELPED, BESIDE, BUSY = 2.2, 8, 1
--- Snow of so many studs takes as long as that says, and less takes less.
local WHOLE = 3.4
--- Seconds between two sounds of digging, and two looks for helpers.
local SCRAPES, LOOKS = 0.55, 0.3

--- A heap with an arrow out of it, drawn on 16 pixels.
local function heap(scope: Scope.Scope, color: State.State<Color3>): Frame
	local function bar(x: number, y: number, wide: number, high: number, turn: number): Instance
		return New(scope, "Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(x, y),
			Size = UDim2.fromOffset(wide, high),
			Rotation = turn,
			BackgroundColor3 = color,
			BackgroundTransparency = 0,
		}, { Shape.corner(scope, "Round") })
	end
	return New(scope, "Frame", {
		Name = "Heap",
		Size = UDim2.fromOffset(16, 16),
		LayoutOrder = 1,
	}, {
		bar(8, 6, 1.5, 10, 0),
		bar(5.8, 3.4, 6, 1.5, -45),
		bar(10.2, 3.4, 6, 1.5, 45),
		bar(8, 14, 15, 2, 0),
	})
end

return function(scope: Scope.Scope, stage: Stage.Stage): Buried
	local dug, isIn, hasBeen = 0, false, false
	local need, jumpedAt, scrapedAt, lookedAt = 1, -math.huge, -math.huge, -math.huge
	local isJumping, isHelped = false, false
	--- How hard they struggle, for how they look.
	local effort, phase = 0, 0
	local share, words, isShown = State.value(0), State.value(""), State.value(false)
	local isBuilt = false

	--- Nobody hears of somebody who can't be seen.
	local function canBeSeen(character: Model): boolean
		for _, part in character:GetChildren() do
			if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and part.Transparency < 1 then
				return true
			end
		end
		return false
	end

	local function lookForHelp(own: LocalCharacter.Parts): boolean
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if
				player ~= Players.LocalPlayer
				and character
				and root
				and root:IsA("BasePart")
				and (root.Position - own.Root.Position).Magnitude < BESIDE
				and root.AssemblyLinearVelocity.Magnitude > BUSY
				and canBeSeen(character)
			then
				return true
			end
		end
		return false
	end

	local buried: Buried
	buried = {
		Facing = Vector3.xAxis,
		IsIn = function()
			return isIn
		end,
		Begin = function(look: Vector3, depth: number)
			if hasBeen then
				return false
			end
			isIn, hasBeen, dug = true, true, 0
			need = math.clamp(depth / WHOLE, 0.35, 1)
			local flat = look * Vector3.new(1, 0, 1)
			buried.Facing = if flat.Magnitude > 0.2 then flat.Unit else stage.Frame.XVector
			if not isBuilt then
				isBuilt = true
				local color = Theme.color("Accent")
				Sign(scope, {
					Name = "Buried",
					Usual = "Buried. Move or jump to dig out",
					Icon = function(own)
						return heap(own, color)
					end,
					Color = color,
					Share = share,
					Words = words,
					IsShown = isShown,
				})
			end
			share:set(0)
			words:set("")
			isShown:set(true)
			return true
		end,
		Step = function(own: LocalCharacter.Parts, dt: number)
			local now = stage.T
			local isFree = not MoveInput.IsTaken()
			local moves = isFree and MoveInput.GetMove(own.Humanoid).Magnitude > 0.1
			local jumps = isFree and own.Humanoid.Jump
			local gain = ALONE + (if moves then MOVES else 0) + (if jumps then HOLDS else 0)
			if now - lookedAt > LOOKS or now < lookedAt then
				lookedAt = now
				isHelped = lookForHelp(own)
				words:set(if isHelped then "Somebody is digging you out" else "")
			end
			gain *= (if isHelped then HELPED else 1) * dt
			if jumps and not isJumping and now - jumpedAt > AGAIN then
				jumpedAt = now
				gain += JUMPS
			end
			isJumping = jumps
			local works = moves or jumps
			effort += ((if works then 1 else 0) - effort) * math.min(8 * dt, 1)
			phase += dt
			if (works or isHelped) and now - scrapedAt > SCRAPES then
				scrapedAt = now
				scope:Add(Sounds.Play("AvalancheDig", { Place = own.Root.Position }))
			end
			dug += gain / need
			share:set(math.clamp(math.round(dug * 50) / 50, 0, 1))
			if dug >= 1 then
				buried.Leave()
				return true
			end
			return false
		end,
		Leave = function()
			isIn = false
			isShown:set(false)
		end,
		Struggle = function()
			return CFrame.Angles(
				0.09 * effort * math.sin(11 * phase),
				0.16 * effort * math.sin(7 * phase),
				0.12 * effort * math.sin(8.5 * phase + 1)
			)
		end,
	}
	return buried
end
