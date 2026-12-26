--!strict
--[[
	A sky of our own in front of that of the game, whatever that looks like. It goes along with the camera, so nobody gets to
	its end, and what stands within it is in front of it.

		local dome = Dome(scope, parent, { Radius = 1500, Top = 700, Rim = -200, Bottom = -900, Back = 2000 })
		dome.Paint(colors, opacities)     -- by degrees over the horizon, from the zenith down
		dome.Follow(eye)

	It is a tent of beams from the zenith to the horizon, whose edges are the same, and another one below, so every ray from the
	camera goes through it once. That is as much as Roblox has to paint for it: the screen, one time.
]]

local Client = script.Parent.Parent.Parent
local Kit = require(script.Parent.Kit)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)

export type Shape = {
	--- Studs from the camera to the edge of it, and how high the top, the edge and the bottom are over the camera.
	Radius: number,
	Top: number,
	Rim: number,
	Bottom: number,
	--- Studs that it is drawn farther away than that, so that what is on it or within it is always in front of it.
	Back: number?,
	--- How many sides it has.
	Around: number?,
}
export type Dome = {
	--- Keys are { degrees over the horizon, value }, from 90 down. Below the last it stays the same.
	Paint: (colors: { { any } }, opacities: { { number } }) -> (),
	Follow: (eye: Vector3) -> (),
}

--- Beams around, and pieces of each between which its color changes.
local USUAL, PIECES = 10, 14

return function(scope: Scope.Scope, parent: Instance, shape: Shape): Dome
	local part: Part = Kit.part(scope, "Part", {
		Name = "Dome",
		Transparency = 1,
		Size = Vector3.one,
		Parent = parent,
	})
	local around = shape.Around or USUAL
	--- As wide as to meet the next one.
	local width = 2 * shape.Radius * math.tan(math.pi / around)
	local function newTent(tip: number): { Beam }
		local beams: { Beam } = {}
		for index = 1, around do
			local angle = index / around * 2 * math.pi
			local from = Vector3.yAxis * tip
			local to = Vector3.new(math.cos(angle), 0, math.sin(angle)) * shape.Radius
				+ Vector3.yAxis * shape.Rim
			-- Its pieces are only as long as each other when it bends by a third of its way at both ends, straight ahead.
			local turn = CFrame.lookAlong(Vector3.zero, to - from) * CFrame.Angles(0, math.pi / 2, 0)
			beams[index] = New(scope, "Beam", {
				Name = "Dome",
				Attachment0 = New(scope, "Attachment", { CFrame = turn + from, Parent = part }),
				Attachment1 = New(scope, "Attachment", { CFrame = turn + to, Parent = part }),
				CurveSize0 = (to - from).Magnitude / 3,
				CurveSize1 = (to - from).Magnitude / 3,
				Width0 = 0,
				Width1 = width,
				Segments = PIECES,
				FaceCamera = true,
				LightEmission = 0,
				LightInfluence = 0,
				ZOffset = -(shape.Back or 0),
				Transparency = Kit.CLEAR,
				Enabled = false,
				Parent = part,
			})
		end
		return beams
	end
	local above, below = newTent(shape.Top), newTent(shape.Bottom)

	--- The angle at which both tents meet, in degrees over the horizon.
	local meets = math.deg(math.atan(shape.Rim / shape.Radius))
	--- Where on the way from a tip to the edge something is that is seen so many degrees over the horizon.
	local function along(tip: number, degrees: number): number
		if math.abs(degrees) >= 89.9 then
			return 0
		end
		return math.clamp(tip / (shape.Radius * math.tan(math.rad(degrees)) + tip - shape.Rim), 0, 1)
	end
	--- What a list of keys has at an angle.
	local function valueAt(keys: { { any } }, degrees: number): any
		local before = keys[1]
		for _, key in keys do
			if key[1] <= degrees then
				local span = before[1] - key[1]
				local share = if span > 0 then (before[1] - degrees) / span else 1
				local from: any, to: any = before[2], key[2]
				if typeof(from) == "number" then
					return from + (to - from) * share
				end
				return from:Lerp(to, share)
			end
			before = key
		end
		return before[2]
	end
	--- The same keys along the beams of a tent. They have to begin at 0, end at 1 and never go back.
	local function spread(keys: { { any } }, tip: number): { any }
		local isUpper = tip > shape.Rim
		local list: { any } = { 0, valueAt(keys, if isUpper then 90 else -90) }
		for step = 1, #keys do
			local key = keys[if isUpper then step else #keys + 1 - step]
			local isIn = if isUpper then key[1] > meets else key[1] < meets
			local place = along(tip, key[1])
			if isIn and place > list[#list - 1] + 0.001 and place < 0.999 then
				table.insert(list, place)
				table.insert(list, key[2])
			end
		end
		table.insert(list, 1)
		table.insert(list, valueAt(keys, meets))
		return list
	end
	local function paint(beams: { Beam }, tip: number, colors: { { any } }, opacities: { { number } })
		local list = spread(opacities, tip)
		local most = 0
		for index = 2, #list, 2 do
			most = math.max(most, list[index])
		end
		local color, clear = Kit.colors(spread(colors, tip)), Kit.fade(list)
		for _, beam in beams do
			beam.Enabled = most > 0
			if most > 0 then
				beam.Color, beam.Transparency = color, clear
			end
		end
	end

	return {
		Paint = function(colors, opacities)
			paint(above, shape.Top, colors, opacities)
			paint(below, shape.Bottom, colors, opacities)
		end,
		Follow = function(eye)
			part.CFrame = CFrame.new(eye)
		end,
	}
end
