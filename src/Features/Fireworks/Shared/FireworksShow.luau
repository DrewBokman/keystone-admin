--!strict
--[[
	What bursts when in a show of fireworks. The server sends a seed, and every device makes the same show of it,
	so whoever joins in the middle sees the same rest as everyone else.

	A show is made of moments. Everything of a moment bursts within TOGETHER, and two moments are never closer than
	GAP: each one gets brighter and darker again, and more than three such changes a second can harm people with
	photosensitive epilepsy. Whatever is changed here has to keep to that. Comets don't count: each burns for two
	seconds, so a row of them gets brighter only once.

		opening   one of three: comets and mines from the ground, then the first large shells
		scenes    pairs, triads, walks, figures of comets and single large shells, faster and faster
		breath    a pause, and one slow shell that hangs in the sky
		finale    volleys that grow, one of three crowns over the whole width, and three booms

	Kinds, figures and colours are drawn from bags: each comes once before any comes again.
]]

local Show = {}

export type Kind =
	"peony"
	| "chrysanthemum"
	| "willow"
	| "brocade"
	| "palm"
	| "ring"
	| "crossette"
	| "crackle"
	| "glitter"
	| "comet"
	| "mine"
	| "salute"

--- One thing that is shot up. Studs are measured from the place of the show, X to the right and Z away from
--- whoever it is for.
export type Shell = {
	Kind: Kind,
	--- Counts up. Shells with the same number belong together.
	Moment: number,
	--- Seconds from the start of the show until it bursts, or for comets and mines, until it leaves the ground.
	At: number,
	--- Seconds on its way up. 0 for what starts on the ground.
	Rise: number,
	--- Where it leaves the ground, and where it bursts. A comet burns out there.
	From: Vector3,
	To: Vector3,
	--- Radius in studs that its stars reach.
	Size: number,
	--- What it is coloured like: a name in PALETTES.
	Palette: string,
	--- A second, smaller ball in the middle, coloured like this.
	Core: string?,
	--- How many times longer than usual it burns.
	Slow: number,
	--- For everything about it that is random.
	Seed: number,
	--- Whether it whistles on its way up.
	Whistles: boolean,
}

--- Seconds of a show until its last burst, by the name of its length.
Show.LENGTHS = { short = 22, medium = 45, long = 80 } :: { [string]: number }
Show.LENGTH_NAMES = { "short", "medium", "long" }

--- Shortest time between two moments, in seconds, and the longest between two shells of the same one.
Show.GAP = 0.5
Show.TOGETHER = 0.08
--- Seconds before the first launch, in which devices get everything ready.
Show.LEAD = 2.5
--- Seconds after its burst at which the last spark of anything is gone, and its smoke.
Show.LINGER = 9

type Style = {
	--- Kinds for single large shells, and for groups.
	Large: { Kind },
	Small: { Kind },
	Palettes: { string },
	--- What may hang in the sky during the breath, and what the crown at the end may be made of.
	Breath: { Kind },
	Crown: { Kind },
	--- Whether there may be booms, whistles and crackling.
	Loud: boolean,
}

local COLORFUL = { "red", "blue", "green", "violet", "lemon", "pink", "ice" }
local WARM = { "gold", "gold", "silver", "amber" }

local STYLES: { [string]: Style } = {
	classic = {
		Large = { "chrysanthemum", "willow", "palm", "crossette", "peony", "brocade" },
		Small = { "peony", "ring", "crackle", "glitter", "chrysanthemum", "crossette", "palm" },
		Palettes = { "red", "gold", "blue", "green", "silver", "violet", "lemon", "pink" },
		Breath = { "willow", "brocade", "glitter" },
		Crown = { "brocade", "willow", "chrysanthemum" },
		Loud = true,
	},
	gold = {
		Large = { "willow", "palm", "brocade", "chrysanthemum" },
		Small = { "glitter", "chrysanthemum", "crackle", "palm" },
		Palettes = WARM,
		Breath = { "willow", "brocade" },
		Crown = { "willow", "brocade" },
		Loud = true,
	},
	colorful = {
		Large = { "peony", "chrysanthemum", "crossette" },
		Small = { "peony", "ring", "chrysanthemum", "crackle", "crossette" },
		Palettes = COLORFUL,
		Breath = { "chrysanthemum", "peony" },
		Crown = { "chrysanthemum", "peony" },
		Loud = true,
	},
	quiet = {
		Large = { "willow", "peony", "glitter" },
		Small = { "peony", "glitter", "ring" },
		Palettes = { "gold", "ice", "violet", "silver", "blue" },
		Breath = { "willow", "glitter" },
		Crown = { "willow", "glitter" },
		Loud = false,
	},
}
--- Styles that mix several kinds. Every kind that bursts is a style of its own as well.
Show.STYLES = {
	"classic",
	"gold",
	"colorful",
	"quiet",
	"peony",
	"chrysanthemum",
	"willow",
	"brocade",
	"palm",
	"ring",
	"crossette",
	"crackle",
	"glitter",
}

--- Kinds that are always golden or silver, whatever the scene is coloured like.
local METAL: { [string]: { string } } = {
	willow = { "gold", "gold", "silver" },
	brocade = { "gold", "amber" },
	palm = { "gold", "amber" },
	glitter = { "gold", "silver" },
	crackle = { "gold", "red", "green" },
}

--- Kinds whose ball can have a second one inside, and how often it does.
local CORED: { [string]: boolean } = { peony = true, chrysanthemum = true }
local CORES = 0.45

--- Radius and height of small, middle and large shells in studs, and seconds on their way up.
local SIZES = { 52, 74, 98 }
local HEIGHTS = { 92, 130, 158 }
local RISES = { 1.6, 1.9, 2.2 }
--- Studs to each side, and up and down, by which a shell misses its place. Real ones are never quite even.
local ASIDE, ALOFT = 9, 11
--- Heights that comets and mines reach.
local COMET, MINE = 96, 118
--- How much longer the one in the breath burns, and seconds until the finale starts over it.
local SLOW, HANGS = 1.65, 3.4

local function styleOf(name: string): Style
	local kind = name :: any
	return STYLES[name]
		or {
			Large = { kind },
			Small = { kind },
			Palettes = if METAL[name] then WARM else COLORFUL,
			Breath = { kind },
			Crown = { kind },
			Loud = true,
		}
end

--- Makes the show for a seed, a length and a style, in the order in which things burst.
function Show.compose(seed: number, length: string, style: string): { Shell }
	local random = Random.new(seed)
	local plan = styleOf(style)
	local ending = Show.LENGTHS[length] or Show.LENGTHS.medium
	local shells: { Shell } = {}
	--- Time and number of the moment that is being made.
	local now, moment = 0.2, 1

	--- What is left in the bag of each list, and what came out of it last.
	local bags: { [any]: { any } } = {}
	local lasts: { [any]: any } = {}
	local function draw<T>(list: { T }): T
		local bag = bags[list]
		if not bag or #bag == 0 then
			bag = table.clone(list)
			random:Shuffle(bag)
			-- Not the same twice in a row where one bag ends and the next one begins.
			if #bag > 1 and bag[#bag] == lasts[list] then
				bag[1], bag[#bag] = bag[#bag], bag[1]
			end
			bags[list] = bag
		end
		local found = table.remove(bag) :: any
		lasts[list] = found
		return found
	end
	local function paletteFor(kind: string, wish: string): string
		local metal = METAL[kind]
		return if metal then metal[random:NextInteger(1, #metal)] else wish
	end
	local function add(shell: any)
		shell.Moment = moment
		shell.Seed = random:NextInteger(1, 1000000)
		table.insert(shells, shell)
	end

	--- A shell that bursts now, or nearly so. Step is 1 for small to 3 for large.
	local function burst(kind: Kind, x: number, step: number, palette: string, properties: { [string]: any }?)
		local size = SIZES[step] * random:NextNumber(0.92, 1.07)
		local to = Vector3.new(
			x + random:NextNumber(-ASIDE, ASIDE),
			HEIGHTS[step] + random:NextNumber(-ALOFT, ALOFT),
			random:NextNumber(-14, 14) + step * 6
		)
		local shell: any = {
			Kind = kind,
			At = now + random:NextNumber(0, Show.TOGETHER),
			Rise = RISES[step] + random:NextNumber(-0.12, 0.12),
			From = Vector3.new(x * 0.55 + random:NextNumber(-4, 4), 0, to.Z * 0.3),
			To = to,
			Size = if kind == "ring" then size * 0.85 else size,
			Palette = paletteFor(kind, palette),
			Core = if CORED[kind]
					and step > 1
					and random:NextNumber() < CORES
				then draw(plan.Palettes)
				else nil,
			Slow = 1,
			Whistles = plan.Loud and step < 3 and random:NextNumber() < 0.22,
		}
		for name, value in properties or {} do
			shell[name] = value
		end
		add(shell)
	end
	--- Something that starts on the ground, some seconds from now. A comet flies to a height, a mine throws its
	--- stars about that high.
	local function ground(
		kind: Kind,
		x: number,
		lean: number,
		height: number,
		palette: string,
		later: number?
	)
		add({
			Kind = kind,
			At = now + (later or 0),
			Rise = 0,
			From = Vector3.new(x, 0, random:NextNumber(-3, 3)),
			To = Vector3.new(
				x + lean + random:NextNumber(-3, 3),
				height * random:NextNumber(0.94, 1.05),
				random:NextNumber(-8, 8)
			),
			Size = height,
			Palette = palette,
			Slow = 1,
			Whistles = false,
		})
	end
	--- Seconds until the next moment.
	local function wait(seconds: number)
		now += math.max(seconds, Show.GAP + Show.TOGETHER)
		moment += 1
	end

	-- What comets draw into the air from the ground. Each returns how many seconds later the last one starts.
	local figures: { (palette: string) -> number } = {
		-- A fan
		function(palette)
			for index = -2, 2 do
				ground("comet", index * 14, index * 26, COMET - 5 * index * index, palette)
			end
			return 0
		end,
		-- One after the other, from one side to the other
		function(palette)
			local side = if random:NextNumber() < 0.5 then -1 else 1
			for index = 0, 6 do
				local x = side * (index - 3)
				ground("comet", x * 24, -x * 5, 0.86 * COMET, palette, index * 0.13)
			end
			return 0.78
		end,
		-- Three times a V
		function(palette)
			for _, x in { -62, 0, 62 } do
				ground("comet", x, -20, 0.84 * COMET, palette)
				ground("comet", x, 20, 0.84 * COMET, palette)
			end
			return 0
		end,
		-- From both sides, crossing in the middle
		function(palette)
			for index = 1, 3 do
				for _, side in { -1, 1 } do
					ground(
						"comet",
						side * (30 + 16 * index),
						-side * (44 + 14 * index),
						0.72 * COMET + 9 * index,
						palette
					)
				end
			end
			return 0
		end,
	}
	local function mines(count: number, palette: string)
		for index = 1, count do
			local side = if count == 1 then 0 else 2 * (index - 1) / (count - 1) - 1
			ground("mine", side * 58, side * 10, if side == 0 then MINE else 0.86 * MINE, palette)
		end
	end

	local bright = draw(plan.Palettes)
	local first = draw(plan.Large)
	local openings: { () -> () } = {
		function()
			wait(draw(figures)("gold") + 1.4)
			mines(2, bright)
			wait(1.6)
			burst(first, 0, 3, bright)
			wait(2.4)
		end,
		function()
			mines(3, bright)
			wait(1.5)
			wait(draw(figures)(bright) + 1.2)
			burst(first, -44, 2, bright)
			burst(first, 44, 2, bright)
			wait(1.9)
		end,
		function()
			wait(draw(figures)("silver") + 1.1)
			wait(draw(figures)("gold") + 1.3)
			burst(first, 0, 3, bright)
			mines(2, bright)
			wait(2.4)
		end,
	}
	openings[random:NextInteger(1, #openings)]()

	local finaleSeconds = 5 + 0.075 * ending
	local finaleAt = ending - finaleSeconds
	local breathAt = finaleAt - 5
	local scenes: { (pace: number) -> () } = {
		-- One that has the sky for itself
		function(pace)
			burst(draw(plan.Large), random:NextNumber(-14, 14), 3, draw(plan.Palettes))
			wait(2.1 * pace)
		end,
		-- Left and right, wider with every step
		function(pace)
			local kind, palette = draw(plan.Small), draw(plan.Palettes)
			for step = 1, 2 do
				for _, side in { -1, 1 } do
					burst(kind, side * (24 + 34 * step), step, palette)
				end
				wait(1.05 * pace)
			end
			wait(0.5 * pace)
		end,
		-- Two low ones, then a higher one between them
		function(pace)
			local kind, palette = draw(plan.Small), draw(plan.Palettes)
			burst(kind, -62, 1, palette)
			burst(kind, 62, 1, palette)
			wait(0.8 * pace)
			burst(draw(plan.Large), 0, 3, draw(plan.Palettes))
			wait(1.7 * pace)
		end,
		-- From one side to the other
		function(pace)
			local kind, palette = draw(plan.Small), draw(plan.Palettes)
			local side = if random:NextNumber() < 0.5 then -1 else 1
			for index = -2, 2 do
				burst(kind, side * index * 42, if index % 2 == 0 then 1 else 2, palette)
				wait(0.64 * pace)
			end
			wait(0.7 * pace)
		end,
		-- From the ground, then in the sky
		function(pace)
			local palette = draw(plan.Palettes)
			mines(2, palette)
			wait(1 * pace)
			burst(draw(plan.Small), random:NextNumber(-34, 34), 2, palette)
			wait(1.5 * pace)
		end,
		-- A figure of comets under a shell
		function(pace)
			local palette = draw(plan.Palettes)
			wait(draw(figures)(palette) + 0.7 * pace)
			burst(draw(plan.Small), 0, 2, draw(plan.Palettes))
			wait(1.5 * pace)
		end,
	}
	while now < breathAt - 2 do
		local pace = 1.25 - 0.4 * math.clamp(now / breathAt, 0, 1)
		draw(scenes)(pace)
	end

	-- The breath
	now = math.max(now + 0.6, breathAt)
	burst(draw(plan.Breath), 0, 3, draw(plan.Palettes), { Slow = SLOW, Whistles = false })
	wait(HANGS)

	-- The finale
	now = math.max(now, finaleAt)
	local volley = 0
	while now < ending - 1.6 do
		volley += 1
		local palette = draw(plan.Palettes)
		if volley % 4 == 1 then
			draw(figures)(palette)
		end
		local side = if volley % 2 == 0 then -1 else 1
		burst(draw(plan.Small), side * random:NextNumber(16, 48), 1, palette)
		burst(draw(plan.Small), -side * random:NextNumber(48, 92), 2, draw(plan.Palettes))
		-- Longer than the last comet of a figure takes to start.
		wait(math.max(1.05 - 0.07 * volley, 0.6))
	end
	now += 0.5
	local crown = plan.Crown[random:NextInteger(1, #plan.Crown)]
	local metal = if METAL[crown]
		then METAL[crown][1]
		else if random:NextNumber() < 0.5 then "gold" else "silver"
	local function crowned(x: number, step: number)
		burst(crown, x, step, metal, { Palette = metal, Whistles = false })
	end
	local crowns: { () -> () } = {
		-- Three side by side
		function()
			crowned(-84, 2)
			crowned(0, 3)
			crowned(84, 2)
		end,
		-- Five in a V
		function()
			crowned(-104, 2)
			crowned(-52, 1)
			crowned(0, 1)
			crowned(52, 1)
			crowned(104, 2)
		end,
		-- Two, and then a large one over them, out of mines
		function()
			crowned(-76, 2)
			crowned(76, 2)
			wait(0.8)
			mines(3, metal)
			crowned(0, 3)
		end,
	}
	crowns[random:NextInteger(1, #crowns)]()
	if plan.Loud then
		for index = 1, 3 do
			wait(0.75)
			burst("salute", (index - 2) * 50, 2, "silver", { Whistles = false })
		end
	end
	table.sort(shells, function(a: Shell, b: Shell): boolean
		return if a.At == b.At then a.Seed < b.Seed else a.At < b.At
	end)
	return shells
end

--- Seconds from the start of a show until nothing is left of it.
function Show.duration(shells: { Shell }): number
	return shells[#shells].At + Show.LINGER
end

--- How far up a shell is after a part of its way, from 0 to 1: fast at first, and nearly still where it bursts.
function Show.climb(part: number): number
	local left = 1 - math.clamp(part, 0, 1)
	return 1 - left ^ 1.9
end

return Show
