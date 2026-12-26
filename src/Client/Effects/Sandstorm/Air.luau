--!strict
--[[
	What a sandstorm is like inside: the air is brown, and what is farther away than some dozen studs is gone.

	Roblox's own haze can't be that thick, and a game without an Atmosphere has none of it. So the dust is on some shells
	around the camera, one behind the other, each a Dome that hides a part of what is behind it. Towards the ground they are
	thinner the nearer that is, as fog over flat ground looks, so nobody sees an edge there.
]]

local Client = script.Parent.Parent.Parent
local Dome = require(Client.Effects.Disaster.Dome)
local Kit = require(Client.Effects.Disaster.Kit)
local Look = require(script.Parent.Look)
local Scope = require(Client.Core.Scope)

--- How far away each shell is, as a part of the sight, and how much it hides. The last one hides
--- everything. TWO is for weak devices.
local THREE = { { Away = 0.5, Hides = 0.34 }, { Away = 1, Hides = 0.6 }, { Away = 1.75, Hides = 1 } }
local TWO = { { Away = 0.75, Hides = 0.55 }, { Away = 1.6, Hides = 1 } }
--- How much sooner than the others the last one gets thick, or a bright horizon would shine through all of them for seconds.
local SOONER = 8
--- Parts of the distance of a shell between which it gets thicker on the ground. Nearer than that it is under the ground, and
--- where it comes out nothing of it may be seen yet.
local THIN, THICK = 0.82, 2.2
--- How high the edge of a near one is, as a part of its distance, and that of the last one. The pieces of a beam blend from one
--- end to the other. Those of the near ones reach over the horizon, so it is soft where they cut through a house. Those of the
--- last one begin right under it, or a bright horizon would shine through.
local NEAR_RIM, LAST_RIM = -0.5, -0.083
--- The least height of the camera over the ground, as a part of the distance of the last one. It may be right over a fence.
local LOWEST = 0.045
--- How much farther away than it is the last one is drawn, as a part of its distance.
local BACK = 0.3
--- Sides of a shell. With few one would see its corners on the ground.
local AROUND = 16
--- How much the dust ahead of the wall hides at angles over the horizon, in degrees. Not more, or nobody would see it come.
local AHEAD = { { 90, 0.1 }, { 50, 0.2 }, { 26, 0.32 }, { 8, 0.4 }, { 0, 0.44 } }
--- What is left of the nearer ones in a room.
local INSIDE = 0.12

export type State = {
	Eye: Vector3,
	--- Studs from the camera down to the ground.
	Height: number,
	--- From 0 to 1, and how hard it blows.
	Density: number,
	--- The same for what is far away, where it is thick at once.
	Far: number,
	--- How much of the dust that runs ahead of the wall is there. It is thick over the ground and thin above.
	Ahead: number,
	Gust: number,
	--- How golden it is, while it clears.
	Gold: number,
	Day: number,
	--- How bright a lightning in it is.
	Flash: number,
	IsInside: boolean,
}

local Air = {}

--- Studs to the last shell. What is farther away is gone once that is thick.
function Air.Edge(count: number, sight: number): number
	local list = if count >= 3 then THREE else TWO
	return list[#list].Away * sight
end

function Air.New(
	scope: Scope.Scope,
	parent: Instance,
	count: number,
	strength: number,
	sight: number
): (state: State) -> ()
	local shells: { { Dome: Dome.Dome, Away: number, Hides: number } } = {}
	local list = if count >= 3 then THREE else TWO
	for index, one in list do
		local away = one.Away * sight
		table.insert(shells, {
			Dome = Dome(scope, parent, {
				Radius = away,
				Top = 0.8 * away,
				Rim = (if index < #list then NEAR_RIM else LAST_RIM) * away,
				Bottom = -0.9 * away,
				-- So the clouds within it are painted over it.
				Back = if index == #list then BACK * away else nil,
				Around = AROUND,
			}),
			Away = away,
			Hides = one.Hides,
		})
	end
	local dust, sky = Look.DUST[strength], Look.SKY[strength]
	local painted = ""
	local room = 0
	return function(state)
		room += math.clamp((if state.IsInside then 1 else 0) - room, -0.03, 0.03)
		-- Gusts carry more of it, so one sees less.
		local carried = 0.55 + 0.45 * state.Gust
		local thick, far = state.Density * carried, state.Far * carried
		local isNew =
			`{math.round(thick * 60)} {math.round(far * 60)} {math.round(state.Ahead * 60)} {math.round(
				state.Gold * 30
			)} {math.round(state.Day * 30)} {math.round(state.Flash * 20)} {math.round(
				4 * math.log(math.max(state.Height, 1))
			)} {math.round(room * 20)}`
		for _, shell in shells do
			shell.Dome.Follow(state.Eye)
		end
		if isNew == painted then
			return
		end
		painted = isNew
		local function tone(color: Color3): Color3
			return Kit.scale(color, state.Day):Lerp(Look.LIGHTNING, 0.4 * state.Flash)
		end
		-- Thin brown dust over a blue sky would be purple. Where the sky shines through, it is the sun that lights it.
		local thin = math.max(state.Gold, state.Ahead * (1 - math.min(far, 1)))
		local over, around = sky:Lerp(Look.GOLD, 0.75 * thin), dust:Lerp(Look.GOLD, 0.6 * state.Gold)
		local colors = {
			{ 90, tone(over) },
			{ 50, tone(over:Lerp(around, 0.35)) },
			{ 18, tone(Kit.scale(around, 1 - 0.1 * state.Ahead)) },
			-- The foot of the wall is in its own shade.
			{ -2, tone(Kit.scale(around, 0.9 - 0.3 * state.Ahead)) },
			{ -20, tone(Kit.scale(around, 0.78 - 0.16 * state.Ahead)) },
		}
		for index, shell in shells do
			local hides = if index < #shells
				then shell.Hides * thick * (1 - (1 - INSIDE) * room)
				else shell.Hides * (1 - (1 - math.min(far, 1)) ^ SOONER)
			local height = if index < #shells
				then state.Height
				else math.max(state.Height, LOWEST * shell.Away)
			local function at(distance: number): number
				-- Under the horizon, where flat ground is that far away.
				return -math.deg(math.atan(height / distance))
			end
			local steep = math.clamp((height / shell.Away - THIN) / (THICK - THIN), 0, 1)
			local hidden: { { number } } = { { 90, 0.97 * hides }, { 25, hides } }
			if index == #shells and state.Ahead > 0 then
				table.clear(hidden)
				for _, key in AHEAD do
					table.insert(hidden, { key[1], math.max(hides, state.Ahead * key[2]) })
				end
				hides = math.max(hides, state.Ahead * AHEAD[#AHEAD][2])
			end
			table.insert(hidden, { at(THICK * shell.Away), hides })
			table.insert(hidden, { at(1.6 * shell.Away), hides * (0.66 + 0.34 * steep) })
			table.insert(hidden, { at(1.15 * shell.Away), hides * (0.28 + 0.72 * steep) })
			table.insert(hidden, { at(THIN * shell.Away), hides * steep })
			shell.Dome.Paint(colors, hidden)
		end
	end
end

return Air
