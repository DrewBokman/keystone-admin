--!strict
--[[
	Every ray that bots send out, counted, so that a thousand of them need no more than MOST in a frame. While new ones look for their
	places there are some more, see APPEAR_RAYS in Bots. Whoever has a choice asks Has first, and does without one when there are none
	left: those near somebody look closely, and the others know from their way about how high the ground is.
]]

local Workspace = game:GetService("Workspace")

local Server = script.Parent.Parent.Parent
local Readings = require(Server.Services.Readings)

local Rays = {
	--- The most in a frame, and how many of them have been used in this one.
	MOST = 350,
	Used = 0,
	--- How many may have been used when the present kind of work has to stop. Bots sets it.
	Until = 350,
	--- How many there have been since the server started, for measuring.
	Total = 0,
}

--- Whether so many more fit into what is being done now.
function Rays.Has(count: number): boolean
	return Rays.Used + count <= Rays.Until
end

--- Whether so many more are left of the whole frame, for something that has to be done now.
function Rays.HasAny(count: number): boolean
	return Rays.Used + count <= Rays.MOST
end

--- What is solid on a way from a place. Not a character.
function Rays.Cast(from: Vector3, way: Vector3): RaycastResult?
	Rays.Used += 1
	Rays.Total += 1
	return Workspace:Raycast(from, way, Readings.SolidParams())
end

--- The same for something that is so many studs wide to every side. What it touches at first is left out.
function Rays.CastWide(from: Vector3, radius: number, way: Vector3): RaycastResult?
	Rays.Used += 1
	Rays.Total += 1
	return Workspace:Spherecast(from, radius, way, Readings.SolidParams())
end

return Rays
