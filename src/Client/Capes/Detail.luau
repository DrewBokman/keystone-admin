--!strict
--[[
	How much detail capes have on this device, for both styles: one of the steps in Levels.

	It follows the graphics quality of the player. Scripts can't see what Roblox chose while that is automatic, so
	Pace.luau then finds a step by how smoothly the game runs. The style with capes tells it about each frame. Without
	capes nobody does.
]]

local UserInputService = game:GetService("UserInputService")

local Device = require(script.Parent.Parent.Core.Device)
local Levels = require(script.Parent.Levels)
local Pace = require(script.Parent.Pace)

--- The step for each graphics quality from 1 to 10.
local STEPS = { 1, 2, 2, 3, 3, 3, 4, 4, 5, 5 }
--- The step to start with while the quality is automatic, and the most that computers get then. The steps above are
--- for people who asked for them.
local USUAL, MOST = 3, 4

local Detail = {}

local pace = Pace.New(USUAL)

local function isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

--- The step from 1 to 5.
function Detail.GetStep(): number
	return STEPS[Device.Quality:get()] or pace.Step
end

--- What capes may have and cost now.
function Detail.Get(): Levels.Details
	return (if isTouch() then Levels.Touch else Levels.Computer)[Detail.GetStep()]
end

--- Notes the length of a frame with capes.
function Detail.Note(delta: number)
	if Device.Quality:get() ~= 0 then
		return
	elseif not Device.Focused:get() then
		-- Roblox draws less often then, which says nothing about the device.
		Pace.Skip(pace)
		return
	end
	Pace.Note(pace, delta, USUAL, if isTouch() then USUAL else MOST)
end

return Detail
