--!strict
--[[
	The light of the game while a show changes it, such as an eclipse, and the only place where one does. Everything is held with
	Lens/Keep, so it is exactly as the game wants it in the end, whatever commands and scripts set meanwhile.

		local light = Daylight.New(scope)
		light({ Sun = 0.2, Shade = 0.5, Clock = 9 })     -- every frame, what this show wants
		light({})                                        -- nothing any more

	What several shows want at once is put together, so one that ends leaves the light to the others without a step. All of it is
	worked out from what the game has at that moment. Nobody changes anything on the server.
]]

local Lighting = game:GetService("Lighting")

local Client = script.Parent.Parent.Parent
local Keep = require(Client.Effects.Lens.Keep)
local Kit = require(script.Parent.Kit)
local Scope = require(Client.Core.Scope)

export type Air = {
	--- How much of it there is, from 0 to 1.
	Amount: number,
	--- The color of what is far away, and of the sky away from the sun.
	Color: Color3,
	Decay: Color3?,
	--- What the haze of a game with an Atmosphere gets to, and how far one can see in a game without one, in studs.
	Density: number?,
	Haze: number?,
	Sight: number?,
}

export type Wish = {
	--- What is left of the sunlight, of the light in the shade, and of the light and reflections of the sky.
	Sun: number?,
	Shade: number?,
	Sky: number?,
	--- Added to the light in the shade, also where the game has none.
	Fill: Color3?,
	Air: Air?,
	--- How much of the game's haze is taken away, from 0 to 1, for something far away that it would hide.
	Clear: number?,
	--- The time of day, as Lighting.ClockTime.
	Clock: number?,
}

--- Changes that nobody sees, for each kind of value. Each one that is set makes Roblox work out its light again.
local SMALLEST, SMALLEST_CLOCK = 0.004, 0.0005

--- By show. In the order in which they began.
local wishes: { { Wish: Wish } } = {}
local held: Scope.Scope? = nil
local keep: Keep.Keep? = nil
--- What was last held.
local values: { [Instance]: { [string]: any } } = {}

local function isClose(property: string, a: any, b: any): boolean
	if typeof(a) == "Color3" then
		return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < SMALLEST
	elseif property == "ClockTime" then
		return math.abs(a - b) < SMALLEST_CLOCK
	end
	return math.abs(a - b) < SMALLEST * math.max(math.abs(a), 1)
end

--- Holds a property, or lets go of it where the game's own value is right.
local function set(instance: Instance, property: string, value: any)
	local own = values[instance] or {}
	values[instance] = own
	local real = Keep.GetReal(instance, property)
	local now = own[property]
	local holder = keep :: Keep.Keep
	if value == real then
		if now ~= nil then
			own[property] = nil
			holder.Release(instance, property)
		end
	elseif now == nil or not isClose(property, now, value) then
		own[property] = value
		holder.Hold(instance, property, value)
	end
end

--- A color with what is left of it, and more of others. With nothing to change it is the very same one.
local function dim(real: Color3, by: number, fills: { Color3 }): Color3
	if by == 1 and #fills == 0 then
		return real
	end
	local r, g, b = real.R * by, real.G * by, real.B * by
	for _, fill in fills do
		r, g, b = r + fill.R, g + fill.G, b + fill.B
	end
	return Kit.color3(r, g, b)
end

local function toward(real: number, goal: number?, amount: number): number
	return if goal and amount > 0 then real + (goal - real) * amount else real
end

--- The haze of a game that has an Atmosphere, and the fog of one that hasn't. Roblox shows only one of them.
local function breathe(airs: { Air }, clear: number)
	for instance in values do
		-- One that a command took out, or the game, gets back what it had.
		if instance:IsA("Atmosphere") and instance.Parent ~= Lighting then
			values[instance] = nil
			(keep :: Keep.Keep).Clear(instance)
		end
	end
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		local function real(property: string): any
			return Keep.GetReal(atmosphere, property)
		end
		local color: Color3, decay: Color3 = real("Color"), real("Decay")
		local glare: number = real("Glare")
		local density: number, haze: number = real("Density") * (1 - clear), real("Haze") * (1 - clear)
		for _, air in airs do
			color = color:Lerp(air.Color, air.Amount)
			decay = decay:Lerp(air.Decay or air.Color, air.Amount)
			density = toward(density, air.Density, air.Amount)
			haze = toward(haze, air.Haze, air.Amount)
			glare = toward(glare, 0, air.Amount)
		end
		set(atmosphere, "Color", color)
		set(atmosphere, "Decay", decay)
		set(atmosphere, "Density", density)
		set(atmosphere, "Haze", haze)
		set(atmosphere, "Glare", glare)
	end
	local color: Color3 = Keep.GetReal(Lighting, "FogColor")
	local from: number, to: number = Keep.GetReal(Lighting, "FogStart"), Keep.GetReal(Lighting, "FogEnd")
	for _, air in airs do
		color = color:Lerp(air.Color, air.Amount)
		if air.Sight and air.Amount > 0 then
			-- By how many times it is, or most of the change would come at the very end.
			local far = math.max(to, 1)
			to = math.min(to, far * (air.Sight / math.min(far, 4000)) ^ air.Amount)
			from = math.min(from, to) * (1 - air.Amount)
		end
	end
	set(Lighting, "FogColor", color)
	set(Lighting, "FogStart", from)
	set(Lighting, "FogEnd", to)
end

local function apply()
	local sun, shade, sky = 1, 1, 1
	local clock: number?, clear = nil, 0
	local airs: { Air }, fills: { Color3 } = {}, {}
	for _, one in wishes do
		local wish = one.Wish
		sun *= wish.Sun or 1
		shade *= wish.Shade or 1
		sky *= wish.Sky or 1
		clock = wish.Clock or clock
		clear = math.max(clear, wish.Clear or 0)
		if wish.Fill then
			table.insert(fills, wish.Fill)
		end
		if wish.Air then
			table.insert(airs, wish.Air)
		end
	end
	local function real(property: string): any
		return Keep.GetReal(Lighting, property)
	end
	set(Lighting, "Brightness", real("Brightness") * sun)
	set(Lighting, "Ambient", dim(real("Ambient"), shade, fills))
	set(Lighting, "OutdoorAmbient", dim(real("OutdoorAmbient"), shade, fills))
	set(Lighting, "EnvironmentDiffuseScale", real("EnvironmentDiffuseScale") * sky)
	set(Lighting, "EnvironmentSpecularScale", real("EnvironmentSpecularScale") * sky)
	set(Lighting, "ClockTime", if clock then clock % 24 else real("ClockTime"))
	breathe(airs, clear)
end

--- The way from one time of day to another one, in hours, whichever is shorter.
local function between(from: number, to: number): number
	return (to - from + 12) % 24 - 12
end

local Daylight = {}

--- Part of the way from the time that it really is to another one, as the sun would go.
function Daylight.ClockTo(goal: number, share: number): number?
	if share <= 0 then
		return nil
	end
	local real: number = Keep.GetReal(Lighting, "ClockTime")
	return (real + between(real, goal) * share) % 24
end

--- Returns what tells how one show wants the light. It is over when the scope ends.
function Daylight.New(scope: Scope.Scope): (wish: Wish) -> ()
	local mine: { Wish: Wish } = { Wish = {} }
	table.insert(wishes, mine)
	if not held then
		local own = Scope.new()
		held, keep = own, Keep.new(own, true)
	end
	scope:Add(function()
		table.remove(wishes, table.find(wishes, mine) :: number)
		if #wishes > 0 then
			apply()
			return
		end
		local own = held :: Scope.Scope
		held, keep = nil, nil
		table.clear(values)
		own:Destroy()
	end)
	return function(wish)
		mine.Wish = wish
		apply()
	end
end

return Daylight
