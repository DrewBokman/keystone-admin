--!strict
--[[
	Where the giant is about to hit, on the ground, in the same color every time: a disc that fills from its middle, a fan that fills
	from the side that the arm comes from, a lane that fills the way it runs, and a ring that runs outwards and has to be jumped
	over. When it is full, it hits. The marks are the ones that the server judges by, see Shared/BossTimeline.

	They lie on the ground as it is here, also on a slope. Nothing of them can be felt.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent.Parent
local Flashes = require(Client.Effects.Lightning.Flashes)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local New = require(Client.Core.New)
local Scope = require(Client.Core.Scope)
local Stage = require(script.Parent.Stage)
local Timeline = require(Client.Parent.Shared.BossTimeline)

--- One mark, with what draws it. Step returns false when it is over.
type Shown = { Scope: Scope.Scope, Mark: Timeline.Mark, Act: Timeline.Act, Step: (t: number) -> boolean }

--- Studs over the ground, and how high the edge of a mark stands.
local LIFT, TALL = 0.12, 0.28
--- Studs that an edge is wide, and how much that is more in the moment before the hit.
local EDGE, SWELLS = 0.7, 0.5
--- Seconds that a mark takes to come, that it is bright for when it hits, and to go.
local COMES, STAYS, GOES = 0.18, 0.08, 0.3
--- How much can be seen through what is filled and what isn't yet.
local FULL, EMPTY = 0.5, 0.86
--- How far apart in time the last pulses are, which is slower than what counts as flashing.
local PULSES = 0.36
--- Pieces of a fan.
local SLICES = 14
--- Studs above and below a place in which its ground is looked for.
local UP, DOWN = 14, 30
--- Studs that a ring runs until a piece of it looks for its ground again, and how high it stands.
local RUNS, WALL = 7, 2.6

local smooth = Timeline.Smooth

--- A piece of light from one place to another.
local function between(from: Vector3, to: Vector3): CFrame
	return CFrame.lookAt((from + to) / 2, to)
end

return function(scope: Scope.Scope, stage: Stage.Stage): (() -> (), (act: Timeline.Act) -> ())
	local shown: { Shown } = {}
	--- The height of the ground at a place, or that of the place.
	local function heightAt(place: Vector3): number
		local hit =
			Workspace:Raycast(place + Vector3.new(0, UP, 0), Vector3.new(0, -UP - DOWN, 0), stage.Rays)
		return if hit then hit.Position.Y else place.Y
	end

	local function glowing(own: Scope.Scope, name: string, properties: { [string]: any }?): Part
		local part: Part = Kit.part(own, "Part", properties or {})
		part.Name = name
		part.Material = Enum.Material.Neon
		part.Color = Look.WARN
		part.Transparency = 1
		part.Parent = stage.Base
		return part
	end

	--- The line around a mark, through some places on the ground.
	local function edge(own: Scope.Scope, places: { Vector3 }, isClosed: boolean): { Part }
		local parts: { Part } = {}
		for index = 1, if isClosed then #places else #places - 1 do
			local from, to = places[index], places[index % #places + 1]
			table.insert(
				parts,
				glowing(own, "Edge", {
					Size = Vector3.new(EDGE, TALL, (to - from).Magnitude + 0.25),
					CFrame = between(from, to),
				})
			)
		end
		return parts
	end

	--- By mark, whether it turns bright when it hits.
	local bright: { [Timeline.Mark]: boolean } = {}
	--- How a mark looks at a moment: its color, how much of it is there, and how wide its edge is.
	local function look(mark: Timeline.Mark, t: number, goesAt: number): (Color3, number, number)
		local there = smooth((t - mark.Shown) / COMES) * (1 - smooth((t - goesAt - STAYS) / GOES))
		if t >= mark.Hits then
			local isBright = bright[mark]
			if isBright == nil then
				-- Rocks land faster after another than anything may flash. The others stay red.
				isBright = not Flashes.IsCalm() and Flashes.Claim(stage.Now)
				bright[mark] = isBright
			end
			local now = if isBright then Look.NOW else Look.SOON
			return now:Lerp(Look.WARN, smooth((t - mark.Hits - STAYS) / GOES)), there, 1 + SWELLS
		end
		local left = mark.Hits - t
		local soon = 1 - smooth(left / 0.8)
		local beat = if left < 0.8 then 0.5 + 0.5 * math.cos(left / PULSES * 2 * math.pi) else 0
		return Look.WARN:Lerp(Look.SOON, soon), there, 1 + SWELLS * beat * soon
	end

	local function paint(parts: { Part }, color: Color3, there: number, wide: number)
		for _, part in parts do
			part.Color = color
			part.Transparency = 1 - 0.95 * there
			part.Size = Vector3.new(EDGE * wide, TALL, part.Size.Z)
		end
	end

	local function disc(own: Scope.Scope, mark: Timeline.Mark): (t: number) -> boolean
		local places: { Vector3 } = {}
		local highest = mark.Place.Y
		for index = 1, stage.Tier.Edge do
			local angle = index / stage.Tier.Edge * 2 * math.pi
			local spot = mark.Place + Vector3.new(math.cos(angle), 0, math.sin(angle)) * mark.Radius
			local height = heightAt(spot)
			highest = math.max(highest, height)
			table.insert(places, Vector3.new(spot.X, height + LIFT, spot.Z))
		end
		local line = edge(own, places, true)
		local flat = CFrame.new(mark.Place.X, 0, mark.Place.Z) * CFrame.Angles(0, 0, math.pi / 2)
		-- On a slope it lies where the middle is, and the edge says the rest.
		local height = mark.Place.Y + LIFT
		local whole = glowing(own, "Whole", { Shape = Enum.PartType.Cylinder })
		whole.Size = Vector3.new(0.05, 2 * mark.Radius, 2 * mark.Radius)
		whole.CFrame = CFrame.new(0, height, 0) * flat
		local fill = glowing(own, "Fill", { Shape = Enum.PartType.Cylinder })
		return function(t)
			local color, there, wide = look(mark, t, mark.Until)
			paint(line, color, there, wide)
			local share = math.clamp((t - mark.Shown) / math.max(mark.Hits - mark.Shown, 0.01), 0, 1)
			whole.Color, fill.Color = color, color
			whole.Transparency = 1 - (1 - EMPTY) * there
			fill.Transparency = 1 - (1 - FULL) * there * (if t >= mark.Hits then 1.3 else 0.75)
			local across = math.max(2 * mark.Radius * share, 0.1)
			fill.Size = Vector3.new(0.05, across, across)
			fill.CFrame = CFrame.new(0, height + 0.03, 0) * flat
			return t < mark.Until + STAYS + GOES
		end
	end

	local function sector(own: Scope.Scope, mark: Timeline.Mark): (t: number) -> boolean
		local middle = mark.Place
		local function at(share: number, radius: number): Vector3
			-- From the side that the arm comes from.
			local angle = mark.Yaw - mark.Side * mark.Half * (1 - 2 * share)
			local spot = middle + Timeline.Look(angle) * radius
			return Vector3.new(spot.X, heightAt(spot) + LIFT, spot.Z)
		end
		local places: { Vector3 } = { middle + Vector3.new(0, LIFT, 0) }
		for index = 0, stage.Tier.Edge // 2 do
			table.insert(places, at(index / (stage.Tier.Edge // 2), mark.Radius))
		end
		local line = edge(own, places, true)
		--- Triangles from the middle to the edge, each a flat beam that gets wider.
		local slices: { Beam } = {}
		local base = stage.Base.Position
		for index = 1, SLICES do
			local from, to = at((index - 1) / SLICES, mark.Radius), at(index / SLICES, mark.Radius)
			local out = (from + to) / 2
			local way = out - middle
			local across = (to - from).Unit
			local up = across:Cross(way).Unit
			local function hold(place: Vector3): Attachment
				local attachment: Attachment = New(own, "Attachment", { Name = "Slice", Parent = stage.Base })
				attachment.CFrame = CFrame.fromMatrix(
					place - base + Vector3.new(0, 0.04, 0),
					way.Unit,
					across,
					if up.Y >= 0 then up else -up
				)
				return attachment
			end
			table.insert(
				slices,
				New(own, "Beam", {
					Name = "Slice",
					Attachment0 = hold(middle + Vector3.new(0, LIFT, 0)),
					Attachment1 = hold(out),
					Width0 = 0,
					Width1 = (to - from).Magnitude,
					FaceCamera = false,
					Segments = 1,
					LightEmission = 0.6,
					LightInfluence = 0,
					Transparency = Kit.CLEAR,
					Parent = stage.Base,
				})
			)
		end
		return function(t)
			local color, there, wide = look(mark, t, mark.Until)
			paint(line, color, there, wide)
			local filled = math.clamp((t - mark.Shown) / math.max(mark.Hits - mark.Shown, 0.01), 0, 1)
				* SLICES
			local arm = math.clamp((t - mark.Hits) / math.max(mark.Until - mark.Hits, 0.01), 0, 1) * SLICES
			for index, slice in slices do
				local full = math.clamp(filled - index + 1, 0, 1)
				-- What the arm has passed is over.
				local left = if t >= mark.Hits then 1 - math.clamp(arm - index + 1, 0, 1) else 1
				local clear = 1 - (0.16 + 0.42 * full) * there * left
				slice.Color = Kit.color(color)
				slice.Transparency = NumberSequence.new(clear)
			end
			return t < mark.Until + STAYS + GOES
		end
	end

	local function lane(own: Scope.Scope, mark: Timeline.Mark): (t: number) -> boolean
		local ahead = Timeline.Look(mark.Yaw)
		local right = Vector3.new(-ahead.Z, 0, ahead.X)
		local count = math.max(math.ceil(mark.Radius / 12), 2)
		local heights: { number } = {}
		for index = 0, count do
			heights[index] = heightAt(mark.Place + ahead * mark.Radius * index / count) + LIFT
		end
		local function at(share: number, side: number): Vector3
			local step = math.min(math.floor(share * count), count - 1)
			local rest = share * count - step
			local height = heights[step] + (heights[step + 1] - heights[step]) * rest
			local spot = mark.Place + ahead * mark.Radius * share + right * side * mark.Width
			return Vector3.new(spot.X, height, spot.Z)
		end
		local line: { Part } = {}
		local floors: { Part } = {}
		for index = 1, count do
			for _, side in { -1, 1 } do
				for _, part in edge(own, { at((index - 1) / count, side), at(index / count, side) }, false) do
					table.insert(line, part)
				end
			end
			local from, to = at((index - 1) / count, 0), at(index / count, 0)
			table.insert(
				floors,
				glowing(own, "Floor", {
					Size = Vector3.new(2 * mark.Width, 0.05, (to - from).Magnitude),
					CFrame = between(from, to),
				})
			)
		end
		for _, share in { 0, 1 } do
			for _, part in edge(own, { at(share, -1), at(share, 1) }, false) do
				table.insert(line, part)
			end
		end
		-- Arrows that run the way that it will.
		local arrows: { { Part } } = {}
		for _ = 1, math.max(math.floor(mark.Radius / 14), 2) do
			table.insert(arrows, { glowing(own, "Arrow"), glowing(own, "Arrow") })
		end
		return function(t)
			local color, there, wide = look(mark, t, mark.Until)
			paint(line, color, there, wide)
			local filled = math.clamp((t - mark.Shown) / math.max(mark.Hits - mark.Shown, 0.01), 0, 1) * count
			for index, floor in floors do
				floor.Color = color
				floor.Transparency = 1 - (0.12 + 0.34 * math.clamp(filled - index + 1, 0, 1)) * there
			end
			for index, arrow in arrows do
				local share = ((index - 1) / #arrows + t * 0.45) % 1
				local long = mark.Width * 0.62
				local tip = at(share, 0) + Vector3.new(0, 0.06, 0)
				local shows = there * math.sin(share * math.pi) * (if t < mark.Hits then 0.9 else 0)
				for side, part in arrow do
					local out = right * (side * 2 - 3) * long - ahead * long * 0.8
					part.Size = Vector3.new(0.9, 0.06, out.Magnitude)
					part.CFrame = between(tip, tip + out)
					part.Color = color
					part.Transparency = 1 - shows
				end
			end
			return t < mark.Until + STAYS + GOES
		end
	end

	--- The ring of a stomp: a low wall of earth and light that everybody can see over.
	local function wave(own: Scope.Scope, mark: Timeline.Mark): (t: number) -> boolean
		local count = stage.Tier.Ring
		local parts: { Part }, crests: { Part }, heights: { number }, looked: { number } = {}, {}, {}, {}
		local soil = Kit.ground(mark.Place, Vector3.yAxis)
		for index = 1, count do
			local part = glowing(own, "Ring")
			part.Material = Enum.Material.Slate
			parts[index], crests[index] = part, glowing(own, "Crest")
			part.Color = Kit.scale(soil, 0.8)
			heights[index], looked[index] = mark.Place.Y, -index / count * RUNS
		end
		local all: { BasePart }, frames: { CFrame } = {}, {}
		return function(t)
			if t < mark.Hits then
				return true
			end
			local radius = math.max(Timeline.Ring(mark, t), 1)
			local left = 1 - smooth((t - mark.Until + 0.35) / 0.35)
			local rises = smooth((t - mark.Hits) / 0.15) * left
			table.clear(all)
			table.clear(frames)
			local long = 2 * math.pi * radius / count * 1.12
			for index = 1, count do
				local angle = index / count * 2 * math.pi
				local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
				local spot = mark.Place + out * radius
				if radius - looked[index] > RUNS then
					looked[index] = radius
					heights[index] = heightAt(spot)
				end
				-- Uneven, as earth is.
				local tall = WALL * rises * (0.8 + 0.2 * math.sin(index * 2.4 + stage.Seed))
				local part, crest = parts[index], crests[index]
				part.Size = Vector3.new(long, math.max(tall, 0.05), 1.5)
				crest.Size = Vector3.new(long, 0.3, 0.55)
				part.Transparency = if left > 0 then 0 else 1
				crest.Transparency = 1 - left
				crest.Color = Look.WARN:Lerp(Look.RING, 0.4)
				local base = CFrame.lookAt(
					Vector3.new(spot.X, heights[index], spot.Z),
					Vector3.new(spot.X, heights[index], spot.Z) + out
				)
				table.insert(all, part)
				table.insert(frames, base * CFrame.new(0, tall / 2 - 0.1, 0) * CFrame.Angles(0.35, 0, 0))
				table.insert(all, crest)
				table.insert(frames, base * CFrame.new(0, tall, 0))
			end
			Workspace:BulkMoveTo(all, frames, Enum.BulkMoveMode.FireCFrameChanged)
			return t < mark.Until
		end
	end

	local MAKERS: { [string]: (own: Scope.Scope, mark: Timeline.Mark) -> (t: number) -> boolean } =
		{ disc = disc, sector = sector, lane = lane, wave = wave }

	scope:Add(function()
		table.clear(shown)
	end)
	--- Lets go of what the giant was kept from doing by a new act.
	local function drop(act: Timeline.Act)
		for index = #shown, 1, -1 do
			local one = shown[index]
			local mark, t = one.Mark, act.At - one.Act.At
			if one.Act.Id == act.Id or Timeline.GoesOn(one.Act, t) then
				continue
			elseif mark.Shape == "wave" then
				-- Nothing of a ring shows before it runs.
				one.Scope:Destroy()
				table.remove(shown, index)
			else
				-- It fades from now on, without the light of a hit.
				bright[mark] = false
				mark.Until = math.min(mark.Until, stage.Now - one.Act.At - STAYS)
			end
		end
	end
	local function add(act: Timeline.Act)
		drop(act)
		for _, mark in Timeline.Marks(act, stage.Size) do
			-- Somebody who has just come sees only what still counts.
			if stage.Now - act.At < mark.Until then
				local own = scope:Child()
				table.insert(
					shown,
					{ Scope = own, Mark = mark, Act = act, Step = MAKERS[mark.Shape](own, mark) }
				)
			end
		end
	end
	return function()
		for index = #shown, 1, -1 do
			local one = shown[index]
			if stage.IsOver or not one.Step(stage.Now - one.Act.At) then
				one.Scope:Destroy()
				bright[one.Mark] = nil
				table.remove(shown, index)
			end
		end
	end,
		add
end
