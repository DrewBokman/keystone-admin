--!strict
--!optimize 2
--[[
	Made-up movement and connections for testing the movement model. Not Roblox's physics, so passing with these
	shows that the design has no mistake, not that it works in Roblox.

		math.randomseed(11)
		local samples = Tracks.network(Tracks.truth(60, "speed", 1.5), Tracks.nets.mobile)

	Honest: walk, stairs, fall (height), lowered, knock (studs/s), pad (studs/s). Only on the player's own device,
	so not to be told from cheating: sprint (studs/s). Cheats: speed (factor), hop (seconds between), hopwalk
	(factor), decaydash (studs/s), floors (height), fly, glide (studs/s), airjump, high (factor).
]]
local G, DT, SAMPLE = 196.2, 1 / 60, 0.15
local WALK, JUMP = 16, 50
local RISE = JUMP * JUMP / (2 * G)
local rnd = math.random
export type Net = { base: number, jit: number, every: number, len: number, long: boolean?, fps: number? }
--- Connections: delay, jitter, seconds between pauses and their length, and frames per second.
local nets: { [string]: Net } = {
	good = { base = 0.04, jit = 0.01, every = 0, len = 0 },
	mobile = { base = 0.12, jit = 0.05, every = 40, len = 0.8 },
	awful = { base = 0.25, jit = 0.12, every = 12, len = 3 },
	jitter300 = { base = 0.1, jit = 0.15, every = 0, len = 0, fps = 15 },
	freeze2s20 = { base = 0.05, jit = 0.02, every = 20, len = 2, long = true },
	freeze5s300 = { base = 0.05, jit = 0.02, every = 300, len = 5, long = true },
}
local function gauss()
	return math.sqrt(-2 * math.log(math.max(1e-9, rnd()))) * math.cos(6.2831853 * rnd())
end
--- One entry per frame: X, Y, F the height of the floor below, W the WalkSpeed that the server has set.
export type Track = { X: { number }, Y: { number }, F: { number }, W: { number } }
--- Where a player really is, by the kind of movement and a number that belongs to it: a speed, height or factor.
local function truth(seconds: number, kind: string, p: number): Track
	local n = math.ceil(seconds / DT)
	local X, Y, F, W = table.create(n, 0), table.create(n, 0), table.create(n, 0), table.create(n, WALK)
	local x, y, vy, vx, dir, floor = 0, 0, 0, 0, 1, 0
	local nextKick = 5
	for i = 1, n do
		local t = i * DT
		if rnd() < DT / 3 then
			dir = math.random(-1, 1)
		end
		local speed = WALK
		if kind == "speed" then
			speed = WALK * p
			dir = 1
		end
		if kind == "sprint" then
			speed = p
			dir = 1
		end
		if kind == "lowered" then
			local fast = t % 30 < 10
			W[i] = if fast then 50 else 16
			speed = W[i]
			dir = 1
		end
		local step = dir * speed * DT
		if kind == "knock" or kind == "decaydash" then
			if t >= nextKick then
				vx = p
				nextKick = t + (if kind == "knock" then -30 * math.log(math.max(1e-6, rnd())) else 3)
			end
			if vx > speed then
				step = vx * DT
			end
			vx = math.max(0, vx - 60 * DT)
		end
		if kind == "hop" and t % p < DT and t > 5 then
			x += 30
		end
		if kind == "hopwalk" then
			step = 0
			x = math.floor(t / 0.9) * 0.9 * WALK * p
		end
		x += step
		if kind == "stairs" then
			floor = math.max(0, x)
			y = floor
			vy = 0
		elseif kind == "floors" then -- vertical teleport: one floor of p studs every 10 s, standing on it
			floor = math.floor(t / 10) * p
			y = floor
			vy = 0
		elseif kind == "fly" and t > 5 then
			y = math.min(30, (t - 5) * 20)
		elseif kind == "glide" and t > 5 then
			if t - 5 < DT * 1.5 then
				y = 60
			end
			vy = math.max(vy - G * DT, -p)
			y = math.max(0, y + vy * DT)
		elseif kind == "airjump" and t > 5 then
			vy -= G * DT
			if vy < -10 and y < 60 then
				vy = JUMP
			end
			y = math.max(0, y + vy * DT)
		else
			if kind == "pad" and t >= nextKick and y <= 0 then
				vy = p
				nextKick = t + 20
			end
			if kind == "fall" then
				floor = if t % 30 < 10 then p else 0
				if t % 30 < DT then
					y = p
					vy = 0
				end
			end
			if y <= floor then
				if kind == "high" then
					if t % 4 < DT then
						vy = JUMP * p
					end
				elseif kind ~= "hopwalk" and kind ~= "fall" and rnd() < DT / 1.5 then
					vy = JUMP
				end
			end
			vy -= G * DT
			y += vy * DT
			if y < floor and vy < 0 then
				y = floor
				vy = 0
			end
		end
		X[i], Y[i], F[i] = x, y, floor
	end
	return { X = X, Y = Y, F = F, W = W }
end
--- What the server sees at one of its samples.
export type Sample = { t: number, x: number, y: number, floor: number, walk: number }
--- What a server that samples every 0.15 s sees of a track over a connection.
local function network(tr: Track, net: Net): { Sample }
	local n = #tr.X
	local out: { Sample } = {}
	local untilT, nextStall = -1, if net.every > 0 then -net.every * math.log(math.max(1e-9, rnd())) else 1e9
	local seen, k, delay = 1, 0, net.base
	local each = math.max(1, math.round(60 / (net.fps or 20)))
	for i = 1, n do
		local t = i * DT
		if t >= nextStall then
			untilT = t + (if net.long then net.len else rnd() * net.len)
			nextStall = untilT - net.every * math.log(math.max(1e-9, rnd()))
		end
		if t > untilT and i % each == 0 then
			delay += (net.base - delay) * 0.3 + gauss() * net.jit * 0.6
			local d = math.clamp(delay, net.base * 0.5, net.base + 4 * net.jit)
			seen = math.max(seen, math.clamp(math.floor((t - d) / DT), 1, n))
		end
		k += 1
		if k * DT >= SAMPLE then
			k = 0
			table.insert(out, { t = t, x = tr.X[seen], y = tr.Y[seen], floor = tr.F[seen], walk = tr.W[i] })
		end
	end
	return out
end

return {
	GRAVITY = G,
	JUMP_POWER = JUMP,
	--- Seconds between samples.
	SAMPLE = SAMPLE,
	nets = nets,
	truth = truth,
	network = network,
}
