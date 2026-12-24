--!strict
--[[
	Who gets which part of what a device can draw. Made once for the whole show and again when the device, the
	distance or a setting changes, in one pass over its shells.

	The more shells are in the sky, the more it has to be, so none waits for what is left. When a moment needs more
	stars than are free, the oldest shells go out earlier than they would have: they are behind the new ones anyway.
	If that isn't enough, all shells of the moment get fewer stars, and particles that look like stars with a tail
	fill their gaps. Only shells that can't be drawn that way, such as rings, are left out when nothing else helps, and
	then they aren't even launched.
]]

local Kinds = require(script.Parent.Kinds)
local Show = require(script.Parent.Parent.Parent.Parent.Shared.FireworksShow)
local Tiers = require(script.Parent.Tiers)

local Plan = {}

export type Planned = {
	Shell: Show.Shell,
	--- When it leaves the ground.
	Launch: number,
	--- Stars with a tail, and the parts of the usual number of particles and of those that stand in for stars.
	Stars: number,
	Particles: number,
	Streaks: number,
	--- Seconds after the burst at which its last star and tail are gone.
	Life: number,
}

export type Options = {
	Tier: Tiers.Tier,
	Reduced: boolean,
	--- Part of the limits of the tier that may be used, for devices that are too slow.
	Strain: number,
}

type Change = { At: number, By: number }
type Entry = { Planned: Planned, From: number, To: number, Least: number, Count: number }

--- Seconds before a burst at which its stars are taken.
Plan.READY = 0.4
--- Seconds that the tail of a shell on its way up glows, and that of a palm, which is its trunk.
Plan.TRAIL, Plan.TRUNK = 0.55, 2.6
--- With reduced motion, seconds between two bursts at least.
Plan.CALM = 2
--- The part of its life that a shell always gets.
local LEAST_LIFE = 0.5
--- The part of the free particles that one moment may take, so that something is left for the next ones.
--- The crown at the end takes all of them.
local GREED = 0.55
--- Kinds that aren't shown with reduced motion: they are nothing but flashes.
local RESTLESS: { [string]: boolean } = { salute = true, crackle = true }

--- Seconds from its burst until the last star of a shell and its tail are gone.
local function lifeOf(shell: Show.Shell): number
	local kind = Kinds[shell.Kind]
	if shell.Kind == "comet" then
		return kind.Burn + kind.Tail
	end
	return math.min(kind.Burn * shell.Slow * (1 + kind.Spread) + kind.Tail, Show.LINGER)
end

--- The shells that are shown, moment by moment. With reduced motion there are fewer moments, but each is whole, and
--- the crown is one of them.
local function choose(shells: { Show.Shell }, reduced: boolean): { { Show.Shell } }
	local moments: { { Show.Shell } } = {}
	local last = 0
	for _, shell in shells do
		if not (reduced and RESTLESS[shell.Kind]) then
			if shell.Moment ~= last then
				last = shell.Moment
				table.insert(moments, {} :: { Show.Shell })
			end
			table.insert(moments[#moments], shell)
		end
	end
	if not reduced then
		return moments
	end
	-- From the end, so that the crown is kept.
	local kept: { { Show.Shell } } = {}
	local after = math.huge
	for index = #moments, 1, -1 do
		local moment = moments[index]
		if after - moment[#moment].At >= Plan.CALM then
			after = moment[1].At
			table.insert(kept, 1, moment)
		end
	end
	return kept
end

--- The most shells and comets that are on their way up at once, since each of them takes a star as well.
local function countClimbing(moments: { { Show.Shell } }): number
	local changes: { Change } = {}
	for _, moment in moments do
		for _, shell in moment do
			local isComet = shell.Kind == "comet"
			if isComet or shell.Rise > 0 then
				table.insert(changes, { At = shell.At - shell.Rise, By = 1 })
				local after = if isComet
					then lifeOf(shell)
					elseif Kinds[shell.Kind].Trunk then Plan.TRUNK
					else Plan.TRAIL
				table.insert(changes, { At = shell.At + after, By = -1 })
			end
		end
	end
	table.sort(changes, function(a: Change, b: Change): boolean
		return if a.At == b.At then a.By < b.By else a.At < b.At
	end)
	local now, most = 0, 0
	for _, change in changes do
		now += change.By
		most = math.max(most, now)
	end
	return most
end

--- Stars that a shell should have here, and the fewest that it needs.
local function wishes(shell: Show.Shell, tier: Tiers.Tier): (number, number)
	local kind = Kinds[shell.Kind]
	return math.max(kind.Fewest, math.round(kind.Stars * tier.Full)), kind.Fewest
end

--- Part of the stars of a shell that it has to do without.
local function missing(kind: Kinds.Kind, stars: number): number
	return if kind.Stars > 0 then 1 - stars / kind.Stars else 1
end

--- Particles of a shell that are alive at once: those that every device has fewer of or not, and streaks.
local function particlesOf(kind: Kinds.Kind, stars: number): (number, number)
	local others, streaks = 0, 0
	for _, layer in kind.Layers do
		if layer.Kind == "streaks" then
			streaks += layer.Count * missing(kind, stars)
		else
			others += layer.Count
		end
	end
	local sheds = kind.Sheds
	if sheds then
		others += sheds.Stars * sheds.Rate * sheds.Seconds * 0.75
	end
	return others, streaks
end

--- What a device draws of a show, in the order in which it leaves the ground.
function Plan.make(shells: { Show.Shell }, options: Options): { Planned }
	local tier = options.Tier
	local moments = choose(shells, options.Reduced)
	local limit = math.max(0, math.floor(tier.Stars * options.Strain) - countClimbing(moments))
	local budget = tier.Particles * options.Strain
	local list: { Planned } = {}
	--- Shells whose stars, and whose particles, are still in use.
	local burning: { Entry } = {}
	local glowing: { { To: number, Count: number } } = {}

	local crown = 0
	for index, moment in moments do
		if moment[1].Kind ~= "salute" then
			crown = index
		end
	end
	for index, moment in moments do
		local start = moment[1].At - Plan.READY
		local used, sparks = 0, 0
		for old = #burning, 1, -1 do
			if burning[old].To <= start then
				table.remove(burning, old)
			else
				used += burning[old].Count
			end
		end
		for old = #glowing, 1, -1 do
			if glowing[old].To <= moment[1].At then
				table.remove(glowing, old)
			else
				sparks += glowing[old].Count
			end
		end

		-- Large ones first, since the last ones are those that are left out.
		local order = table.clone(moment)
		table.sort(order, function(a: Show.Shell, b: Show.Shell): boolean
			return if a.Size == b.Size then a.Seed < b.Seed else a.Size > b.Size
		end)
		local fresh: { Entry } = {}
		local wanted, least = 0, 0
		for _, shell in order do
			local kind = Kinds[shell.Kind]
			local parts = if kind.Splits then 4 else 1
			local wish, few = wishes(shell, tier)
			local life = lifeOf(shell)
			table.insert(fresh, {
				Planned = {
					Shell = shell,
					Launch = shell.At - shell.Rise,
					Stars = wish,
					Particles = 1,
					Streaks = 1,
					Life = life,
				},
				From = start,
				To = shell.At + life,
				Least = few * parts,
				Count = wish * parts,
			})
			wanted += wish * parts
			least += few * parts
		end

		-- Old ones make room.
		for _, old in burning do
			if used + wanted <= limit then
				break
			end
			local one = old.Planned
			local cut = start - one.Shell.At
			if cut >= LEAST_LIFE * lifeOf(one.Shell) then
				-- A little less, so that they are back in time.
				one.Life = cut - 0.01
				old.To = start
				used -= old.Count
			end
		end
		local free = math.max(limit - used, 0)
		while least > free and #fresh > 0 do
			local last = #fresh
			while last > 0 and fresh[last].Least == 0 do
				last -= 1
			end
			if last == 0 then
				break
			end
			least -= fresh[last].Least
			wanted -= fresh[last].Count
			table.remove(fresh, last)
		end
		local part = if wanted > least then math.clamp((free - least) / (wanted - least), 0, 1) else 1
		local greed = if index == crown then 1 else GREED
		local needed = 0
		for _, entry in fresh do
			local one = entry.Planned
			local kind = Kinds[one.Shell.Kind]
			local parts = if kind.Splits then 4 else 1
			one.Stars = math.floor((entry.Least + (entry.Count - entry.Least) * part) / parts)
			entry.Count = one.Stars * parts
			if entry.Count > 0 then
				table.insert(burning, entry)
			end
			local others, streaks = particlesOf(kind, one.Stars)
			needed += others * tier.Full + streaks
		end
		local share = math.min(1, greed * math.max(budget - sparks, 0) / math.max(needed, 1))
		for _, entry in fresh do
			local one = entry.Planned
			local kind = Kinds[one.Shell.Kind]
			one.Particles, one.Streaks = share * tier.Full, share
			local longest = if kind.Sheds then one.Life else 0
			for _, layer in kind.Layers do
				longest = math.max(longest, layer.Longest)
			end
			local others, streaks = particlesOf(kind, one.Stars)
			table.insert(
				glowing,
				{ To = one.Shell.At + longest, Count = others * one.Particles + streaks * one.Streaks }
			)
			table.insert(list, one)
		end
	end
	table.sort(list, function(a: Planned, b: Planned): boolean
		return if a.Launch == b.Launch then a.Shell.Seed < b.Shell.Seed else a.Launch < b.Launch
	end)
	return list
end

return Plan
