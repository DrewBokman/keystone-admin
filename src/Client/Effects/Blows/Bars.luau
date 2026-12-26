--!strict
--!native
--[[
	A small bar of health over each of the nearest bots that are hurt. One that is whole has none, so the first blow makes it pop up. It
	drops at once, and what the blow took stays there in a pale color for a moment before it runs after it. When somebody falls it
	goes.

		local bars = Bars(scope, 40)
		bars.Paint(colors)                        -- by look. Those without a color lose their bars
		bars.Note(entry, 62)                      -- how much health somebody has, in percent
		bars.Show(false)                          -- none can be seen, such as in photo mode
		bars.Step(now, delta, place, 40, 90)      -- in each frame: the most around a place, and within how many studs

	Who has one goes by the distance to that place and not by where the camera looks, and whoever has one keeps it until others are
	clearly nearer. So none comes and goes while somebody turns around.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Book = require(script.Parent.Parent.Horde.Book)
local Motion = require(Client.Theme.Motion)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Shape = require(Client.Components.Shape)
local Sight = require(script.Parent.Parent.Horde.Sight)
local Theme = require(Client.Theme)
local Wire = require(Client.Parent.Shared.HordeWire)

type Entry = Book.Entry

export type Bars = {
	Paint: (colors: { [number]: Color3 }) -> (),
	Note: (entry: Entry, health: number) -> (),
	Show: (isShown: boolean) -> (),
	Step: (now: number, delta: number, place: Vector3?, most: number, reach: number) -> (),
}

--- What is known of somebody who is hurt.
type Hurt = {
	Entry: Entry,
	Health: number,
	--- When it last lost some.
	At: number,
	Bar: Bar?,
	--- How far away it counts as.
	Away: number,
}

type Bar = {
	Spot: Attachment,
	Gui: BillboardGui,
	Track: Frame,
	Lost: Frame,
	Fill: Frame,
	Scale: UIScale,
	Hurt: Hurt?,
	--- What is drawn: how far it is there, the pale part, and the health.
	Shown: number,
	Late: number,
	Health: number,
	--- When it came and when it was last hit.
	Since: number,
	HitAt: number,
	--- What was last written, since writing the same again costs as well.
	Clear: number,
	Pale: number,
	Size: number,
	Place: Vector3?,
}

--- Studs of a bar, a little less than a head is wide, and pixels on top of that so that it can still be made out far away.
local WIDE, HIGH, MORE_WIDE, MORE_HIGH = 1.15, 0.15, 8, 4
--- Studs from the ground to it, for somebody of the usual size. The plume of a helmet is below that.
local OVER = 6.1
--- Seconds between two times at which it is decided who has one, and how much nearer those count who do.
local CHOOSES, KEEPS = 0.2, 0.72
--- The share of the reach from which on they fade.
local FADES_FROM = 0.6
--- Seconds that a bar takes to come and to go.
local COMES, GOES = 0.12, 0.3
--- Seconds that the pale part stays after a blow, and how fast it goes then, in shares of the way per second.
local STAYS, RUNS = 0.35, 9
--- Seconds of the jump when a bar comes, how large it is at first, and how much larger it gets with each blow.
local POPS, SMALL, KICK = 0.18, 0.55, 0.22
--- How clear the pale part and the back of a bar are.
local PALE, BACK = 0.25, 0.3

local SITS, BROKEN = Wire.Pose.Sits, Wire.Pose.Broken

return function(scope: Scope.Scope, count: number): Bars
	local anchor: Part = New(scope, "Part", {
		Name = "KeystoneBlows",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.one,
		CFrame = CFrame.identity,
		Parent = Workspace,
	})
	local colors: { [number]: Color3 } = {}
	local hurt: { [number]: Hurt } = {}
	local bars: { Bar } = {}
	local chosenAt = -math.huge

	local function piece(name: string, order: number, color: any): Frame
		return New(scope, "Frame", {
			Name = name,
			ZIndex = order,
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = color,
		}, { Shape.corner(scope, "Round") })
	end
	for index = 1, count do
		local spot: Attachment = New(scope, "Attachment", { Name = "Spot", Parent = anchor })
		local lost, fill = piece("Lost", 2, Theme.color("Text")), piece("Health", 3, nil)
		local scale: UIScale = New(scope, "UIScale", {})
		local track = piece("Track", 1, Theme.color("Base"))
		track.AnchorPoint, track.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		-- Room for the jump.
		track.Size = UDim2.fromScale(0.75, 0.6)
		lost.Parent, fill.Parent, scale.Parent = track, track, track
		bars[index] = {
			Spot = spot,
			Gui = New(scope, "BillboardGui", {
				Name = "Bar",
				Adornee = spot,
				Enabled = false,
				LightInfluence = 0,
				Size = UDim2.new(WIDE / 0.75, MORE_WIDE / 0.75, HIGH / 0.6, MORE_HIGH / 0.6),
				Parent = anchor,
			}, { track }),
			Track = track,
			Lost = lost,
			Fill = fill,
			Scale = scale,
			Hurt = nil,
			Shown = 0,
			Late = 1,
			Health = 1,
			Since = 0,
			HitAt = -math.huge,
			Clear = -1,
			Pale = -1,
			Size = 1,
			Place = nil,
		}
	end

	--- Whether somebody is still who was hurt, and is shown as that. Those who gave up only sit there.
	local function isThere(one: Hurt): boolean
		local entry = one.Entry
		return Sight.Find(entry.Id) == entry and entry.Pose ~= SITS and entry.Pose ~= BROKEN
	end

	--- Gives bars to those who should have one, and lets the others go.
	local function choose(place: Vector3, most: number, reach: number)
		local list: { Hurt } = {}
		for id, one in hurt do
			local entry = one.Entry
			if one.Health <= 0 or one.Health >= 100 or not isThere(one) then
				hurt[id] = nil
				continue
			end
			local away = (Vector3.new(entry.X, entry.Y, entry.Z) - place).Magnitude
			one.Away = away * if one.Bar then KEEPS else 1
			if away <= reach and colors[entry.Look] then
				table.insert(list, one)
			elseif one.Bar then
				one.Bar.Hurt, one.Bar = nil, nil
			end
		end
		if #list > most then
			table.sort(list, function(a: Hurt, b: Hurt): boolean
				return a.Away < b.Away
			end)
		end
		for index = most + 1, #list do
			local one = list[index]
			if one.Bar then
				one.Bar.Hurt, one.Bar = nil, nil
			end
		end
		local free = 1
		for index = 1, math.min(#list, most) do
			local one = list[index]
			if one.Bar then
				continue
			end
			-- One that is still fading has to be gone first, so there are never more than that.
			while bars[free] and (bars[free].Hurt or bars[free].Shown > 0) do
				free += 1
			end
			local bar = bars[free]
			if not bar or free > most then
				break
			end
			bar.Hurt, one.Bar = one, bar
			bar.Since, bar.HitAt = os.clock(), one.At
			-- Right after the first blow the pale part still shows what that took.
			bar.Late = if os.clock() - one.At < STAYS then math.max(bar.Late, one.Health / 100) else 0
			bar.Health = -1
			bar.Fill.BackgroundColor3 = colors[one.Entry.Look]
		end
	end

	--- Draws one of them.
	local function draw(bar: Bar, now: number, delta: number, place: Vector3, reach: number)
		local one = bar.Hurt
		local goal = 0
		if one then
			local entry = one.Entry
			if one.Health <= 0 or one.Health >= 100 or not isThere(one) then
				-- It goes where it was, and shows that nothing is left.
				bar.Hurt, one.Bar = nil, nil
			end
			local spot =
				Vector3.new(entry.X, entry.Y + entry.Ground + OVER * math.max(entry.Scale, 0.4), entry.Z)
			if bar.Place ~= spot then
				bar.Place = spot
				bar.Spot.Position = spot
			end
			if bar.Hurt then
				goal = math.clamp((reach - (spot - place).Magnitude) / (reach * (1 - FADES_FROM)), 0.02, 1)
			end
			local health = one.Health / 100
			if bar.Health ~= health then
				bar.Health = health
				bar.Fill.Size = UDim2.fromScale(health, 1)
				bar.Fill.Visible = health > 0
			end
			bar.HitAt = one.At
		end
		local isReduced = Motion.Reduced:get()
		bar.Shown = if goal > bar.Shown
			then math.min(bar.Shown + delta / COMES, goal)
			else math.max(bar.Shown - delta / GOES, goal)

		if bar.Late ~= bar.Health and (isReduced or bar.Late < bar.Health or now - bar.HitAt > STAYS) then
			local left = bar.Late + (bar.Health - bar.Late) * math.min(RUNS * delta, 1)
			bar.Late = if isReduced
					or math.abs(left - bar.Health) < 0.01
					or left < bar.Health
				then bar.Health
				else left
		end
		local pale = if bar.Late > bar.Health then bar.Late else 0
		if pale ~= bar.Pale then
			bar.Pale = pale
			bar.Lost.Size = UDim2.fromScale(pale, 1)
			bar.Lost.Visible = pale > 0
		end

		local clear = 1 - math.round(bar.Shown * 20) / 20
		if clear ~= bar.Clear then
			bar.Clear = clear
			bar.Gui.Enabled = clear < 1
			bar.Fill.BackgroundTransparency = clear
			bar.Lost.BackgroundTransparency = PALE + (1 - PALE) * clear
			bar.Track.BackgroundTransparency = BACK + (1 - BACK) * clear
		end
		local size = 1
		if not isReduced then
			local came, hit = (now - bar.Since) / POPS, (now - bar.HitAt) / POPS
			if came < 1 then
				size = SMALL + (1 - SMALL) * math.sin(came * math.pi / 2)
			end
			if hit < 1 then
				size += KICK * math.sin(hit * math.pi)
			end
		end
		if size ~= bar.Size then
			bar.Size = size
			bar.Scale.Scale = size
		end
		if not bar.Hurt and bar.Shown <= 0 then
			-- Whoever gets it next was whole until now.
			bar.Late = 1
		end
	end

	return {
		Paint = function(new)
			colors = new
			for _, bar in bars do
				local color = if bar.Hurt then new[bar.Hurt.Entry.Look] else nil
				if color then
					bar.Fill.BackgroundColor3 = color
				end
			end
			-- Those without a color go at once, not with the next choice.
			chosenAt = -math.huge
		end,
		Note = function(entry, health)
			local one = hurt[entry.Id]
			if one and one.Entry == entry then
				if health < one.Health then
					one.At = os.clock()
				end
				one.Health = health
			elseif health > 0 and health < 100 then
				hurt[entry.Id] =
					{ Entry = entry, Health = health, At = os.clock(), Bar = nil, Away = math.huge }
				if one and one.Bar then
					one.Bar.Hurt = nil
				end
				-- The bar of a first blow doesn't wait for its turn.
				chosenAt = math.min(chosenAt, os.clock() - CHOOSES + 0.05)
			end
		end,
		Show = function(isShown)
			local parent = if isShown then Workspace else nil
			if anchor.Parent ~= parent then
				anchor.Parent = parent
			end
		end,
		Step = function(now, delta, place, most, reach)
			if not place then
				return
			end
			if now - chosenAt >= CHOOSES then
				chosenAt = now
				choose(place, most, reach)
			end
			for _, bar in bars do
				if bar.Hurt or bar.Shown > 0 then
					draw(bar, now, delta, place, reach)
				end
			end
		end,
	}
end
