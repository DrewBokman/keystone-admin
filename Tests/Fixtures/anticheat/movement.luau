--!strict
--!optimize 2
--[[
	The movement model that Features/AntiCheat/Server/AntiCheat/Movement/Model.luau comes from, against made-up tracks.
	Prints how often it is wrong about honest players and how soon it notices cheats.

		lune run Tests/Fixtures/anticheat/movement.luau [share of the players, default 1]
]]
local process = require("@lune/process")

local Tracks = require("./Tracks")

type Net = Tracks.Net
type Sample = Tracks.Sample
local truth, network, nets = Tracks.truth, Tracks.network, Tracks.nets
local G, JUMP = Tracks.GRAVITY, Tracks.JUMP_POWER
local RISE = JUMP * JUMP / (2 * G)
local SHARE = tonumber(process.args[1]) or 1
local HONEST, CHEATS = math.ceil(60 * SHARE), math.ceil(40 * SHARE)
math.randomseed(11)
local SETTLE, LATE, KEEP = 2, 1.3, 0.5
local FREE_LAUNCHES = 4
--- Gravity of the best parabola through the points, as a share of the real one.
local function fit(pts: { { number } }): number
	local m = 0
	for _, p in pts do
		m += p[1]
	end
	m /= #pts
	local s1, s2, s3, s4, sy, sty, stty = 0, 0, 0, 0, 0, 0, 0
	for _, p in pts do
		local u = p[1] - m
		s1 += u
		s2 += u * u
		s3 += u ^ 3
		s4 += u ^ 4
		sy += p[2]
		sty += u * p[2]
		stty += u * u * p[2]
	end
	local function det(a, b, c, d, e, f, g, h, i)
		return a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
	end
	return -2 * det(#pts, s1, sy, s1, s2, sty, s2, s3, stty) / det(#pts, s1, s2, s1, s2, s3, s2, s3, s4) / G
end
local function judge(s: { Sample }, net: Net, o: any?)
	local ping = math.min(net.base * 2, 0.4)
	local T = math.clamp(0.5 + 1.5 * ping, 0.5, 1.1)
	local hits = {
		speed = {} :: { number },
		rise = {} :: { number },
		hover = {} :: { number },
		step = {} :: { number },
	}
	local thrown = 0
	local walks: { { t: number, w: number } } = {}
	local tok, credit, X, frozen = 1e9, 0, 0, 0
	local support, peak, peakT, hover, falling = s[1].floor, s[1].y, s[1].t, 0, false
	local vyMax = 0
	local pending: { t: number, before: number, top: number, total: number, late: number, lateN: number }? =
		nil
	local recent: { { t: number, e: number } } = {}
	local stillAir = 0
	local longest, longestT = 0, -99
	local launch: { { number } }? = nil
	local flying, launches = false, {} :: { number }
	for i = 2, #s do
		local a, c = s[i - 1], s[i]
		local dt = c.t - a.t
		table.insert(walks, { t = c.t, w = c.walk })
		while c.t - walks[1].t > math.max(1, 3 * ping) + math.max(frozen, longest) + 0.3 do
			table.remove(walks, 1)
		end
		local W = 0
		for _, w in walks do
			W = math.max(W, w.w)
		end
		local L = W * 1.12
		local cap = L * T + 2
		local d = math.abs(c.x - a.x)
		local same = c.x == a.x and c.y == a.y
		-- 6.2 speed
		local elapsed = dt + frozen
		if same then
			frozen += dt
			if frozen > 0.15 and tok >= cap - 1e-6 then
				credit = math.min(3.5 * L, credit + L * dt)
			end
		elseif frozen == 0 then
			credit = math.max(0, credit - 3 * L * dt)
		end
		tok = math.min(cap, tok + L * dt)
		local need, excess = d - tok, 0
		if need > 0 then
			tok = 0
			local used = math.min(need, credit)
			credit -= used
			excess = need - used
		else
			tok -= d
		end
		table.insert(recent, { t = c.t, e = math.max(0, d / math.max(dt, elapsed) - L) * dt })
		while c.t - recent[1].t > 0.9 do
			table.remove(recent, 1)
		end
		if pending then
			local e = recent[#recent].e
			pending.total += e
			pending.top = math.max(pending.top, e)
			if c.t - pending.t > LATE then
				pending.late += e
				pending.lateN += dt
			end
			if c.t - pending.t >= SETTLE then
				local earlyRate = (pending.total - pending.late) / (0.9 + LATE)
				local lateRate = pending.late / math.max(0.15, pending.lateN)
				local blink = pending.top > 0.7 * pending.total and pending.top > 20
				if lateRate <= KEEP * earlyRate and not blink then
					thrown += 1
				else
					table.insert(hits.speed, pending.t)
				end
				pending = nil
				X = 0
				tok = cap
			end
		else
			X = math.max(0, X + excess - 0.5 * dt)
			if X > 8 then
				local before, top = 0, 0
				for _, r in recent do
					before += r.e
					top = math.max(top, r.e)
				end
				pending = { t = c.t, before = before, top = top, total = before, late = 0, lateN = 0 }
			end
		end
		-- 6.3 vertical step between two samples, also when both end on ground
		if o == "fall" and c.floor > a.floor then
			support = c.floor
			peak = c.y
			peakT = c.t
			a = { t = a.t, x = a.x, y = c.y, floor = c.floor, walk = a.walk }
		end
		local grounded = c.y <= c.floor + 0.1
		local up, down = c.y - a.y, a.y - c.y
		local upMax = 1.15 * RISE + 1.5 + 1.2 * L * elapsed
		if c.floor ~= a.floor and up > upMax then
			table.insert(hits.step, c.t)
		end
		local since = math.max(c.t - peakT, elapsed) + 0.6 * T
		if
			down > 0
			and c.y < math.max(peak, a.y) - math.max(0.5 * G * since * since, 1.2 * L * elapsed) - 4
		then
			table.insert(hits.step, c.t)
			peak = c.y
			peakT = c.t
		end
		-- 6.4 rise and hover
		local bounce = a.y - a.floor <= JUMP * dt / 2 + 0.75 and c.y > a.y and falling
		if c.y < a.y then
			falling = true
		elseif c.y > a.y then
			falling = false
		end
		if grounded or bounce then
			support = c.floor
			peak = c.y
			peakT = c.t
			hover = math.max(0, hover - 2 * dt)
			flying = false
			if launch then
				while launches[1] and c.t - launches[1] > 120 do
					table.remove(launches, 1)
				end
				table.insert(launches, c.t)
				if o ~= "pad" and #launches > FREE_LAUNCHES then
					table.insert(hits.rise, c.t)
				else
					thrown += 1
				end
				launch = nil
			end
		else
			if c.y > peak then
				peak = c.y
				peakT = c.t
			end
			if launch and not same then
				table.insert(launch, { c.t, c.y })
			end
			if not launch and not flying and c.y - support > 1.15 * RISE + 1.5 + 2 then
				launch = { { a.t, a.y }, { c.t, c.y } }
			end
			local n = if launch then #launch else 0
			if launch and (n == 7 or n >= 14) then
				local g = fit(launch)
				if n >= 14 and g > 0.4 and g < 1.8 then
					g = 1
				end
				while launches[1] and c.t - launches[1] > 120 do
					table.remove(launches, 1)
				end
				if g > 0.55 and g < 1.6 and (o == "pad" or #launches < FREE_LAUNCHES) then
					table.insert(launches, c.t)
					thrown += 1
					flying = true
				elseif n >= 14 then
					table.insert(hits.rise, launch[1][1])
					support = c.y
					peak = c.y
					peakT = c.t
				end
				if flying or n >= 14 then
					launch = nil
				end
			end
			if same then
				peakT += dt
				stillAir += dt
			else
				local fall = math.max(0, c.t - peakT - (0.25 + 0.6 * T))
				if c.y > peak - 0.5 * G * fall * fall + 2 then
					hover += dt
				end
				if hover > 1 then
					table.insert(hits.hover, c.t)
					hover = 0
				end
			end
		end
		if not same then
			if frozen >= longest or c.t - longestT > 3 then
				longest = frozen
				longestT = c.t
			end
			frozen = 0
		end
	end
	return hits, thrown
end
local order = { "good", "mobile", "awful", "jitter300", "freeze2s20", "freeze5s300" }
print("== honest, incidents per player-hour (speed/step/rise/hover, thrown dismissed)  60 players x 10 min")
for _, k in
	{
		{ "walk", 1 },
		{ "stairs", 1 },
		{ "fall", 500 },
		{ "lowered", 1 },
		{ "knock", 50 },
		{ "knock", 80 },
		{ "knock", 120 },
		{ "pad", 200 },
		{ "sprint", 24 },
		{ "sprint", 28 },
	}
do
	local row = string.format("%-8s %4d", k[1] :: string, k[2] :: number)
	local hours = HONEST / 6
	for _, name in order do
		local a, b, c, d, th = 0, 0, 0, 0, 0
		for _ = 1, HONEST do
			local h, q =
				judge(network(truth(600, k[1] :: string, k[2] :: number), nets[name]), nets[name], k[1])
			a += #h.speed
			b += #h.step
			c += #h.rise
			d += #h.hover
			th += q
		end
		row ..= string.format(
			" | %s %.1f/%.1f/%.1f/%.1f (%.0f)",
			name,
			a / hours,
			b / hours,
			c / hours,
			d / hours,
			th / hours
		)
	end
	print(row)
end
print("== cheats, 40 x 60 s: share noticed, median seconds to 1st and 3rd incident")
for _, k in
	{
		{ "speed", 1.15 },
		{ "speed", 1.25 },
		{ "speed", 1.5 },
		{ "speed", 2 },
		{ "speed", 5 },
		{ "hop", 10 },
		{ "hop", 3 },
		{ "hopwalk", 1.3 },
		{ "hopwalk", 1.7 },
		{ "decaydash", 80 },
		{ "floors", 12 },
		{ "floors", 30 },
		{ "fly", 0 },
		{ "glide", 10 },
		{ "airjump", 0 },
		{ "high", 1.2 },
		{ "high", 1.4 },
		{ "high", 2 },
	}
do
	local row = string.format("%-9s %5.2f", k[1] :: string, k[2] :: number)
	for _, name in { "good", "mobile", "awful" } do
		local first, third = {}, {}
		local start = if table.find({ "speed", "hopwalk", "high", "decaydash" }, k[1] :: string)
			then 0
			elseif k[1] == "floors" then 10
			else 5
		for _ = 1, CHEATS do
			local h = judge(network(truth(60, k[1] :: string, k[2] :: number), nets[name]), nets[name])
			local all: { number } = {}
			for _, l in h do
				for _, t in l do
					table.insert(all, t)
				end
			end
			table.sort(all)
			if all[1] then
				table.insert(first, all[1] - start)
			end
			if all[3] then
				table.insert(third, all[3] - start)
			end
		end
		table.sort(first)
		table.sort(third)
		row ..= string.format(
			" | %s %3d%% %5.1f %5.1f",
			name,
			#first / CHEATS * 100,
			first[math.ceil(#first / 2)] or -1,
			third[math.ceil(#third / 2)] or -1
		)
	end
	print(row)
end
