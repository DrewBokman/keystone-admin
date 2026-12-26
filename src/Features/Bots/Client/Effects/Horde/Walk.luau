--!strict
--!native
--[[
	How bodies move that no Animator moves, as long as nobody knows what the animations of the avatar do, see Clips. Close to
	Roblox's own ones, and worked out once for all bots. Knows nothing about instances.
]]

--- Where a body is at one moment, by joint. All in radians, seen from the body: Pitch is forward and up for a limb, and to the
--- back for the trunk and the head, Yaw is to the left, and Roll is to the right side of the body. Lift is in studs for a body
--- whose root is 3 over the ground.
export type Turned = { Pitch: number?, Yaw: number?, Roll: number?, Lift: number? }
export type Stance = { [string]: Turned }

--- One thing that it does, over and over or once.
export type Sketch = { Seconds: number, IsLooped: boolean, Frames: { Stance } }

local PI2 = 2 * math.pi
--- Moments in a second.
local RATE = 30
--- How long a leg is, for how much lower somebody is whose legs are apart.
local LEG = 2

--- Legs and arms that swing. Knees bend while their leg comes forward, and elbows when their arm does.
local function stride(
	share: number,
	leg: number,
	knee: number,
	arm: number,
	elbow: number,
	lean: number,
	hop: number
): Stance
	local turn = share * PI2
	local swing, comes = math.sin(turn), math.cos(turn)
	local low = LEG * (1 - math.cos(leg * swing))
	return {
		Root = { Pitch = -lean, Yaw = swing * 0.08, Lift = -low + hop * math.abs(comes) },
		Waist = { Yaw = -swing * 0.2 },
		Neck = { Pitch = lean * 0.8, Yaw = swing * 0.1 },
		LeftHip = { Pitch = leg * swing + lean },
		RightHip = { Pitch = -leg * swing + lean },
		LeftKnee = { Pitch = -0.12 - knee * math.max(comes, 0) },
		RightKnee = { Pitch = -0.12 - knee * math.max(-comes, 0) },
		LeftAnkle = { Pitch = 0.1 - 0.2 * math.max(-comes, 0) },
		RightAnkle = { Pitch = 0.1 - 0.2 * math.max(comes, 0) },
		LeftShoulder = { Pitch = -arm * swing + lean, Roll = -0.08 },
		RightShoulder = { Pitch = arm * swing + lean, Roll = 0.08 },
		LeftElbow = { Pitch = elbow * (1 - 0.4 * swing) },
		RightElbow = { Pitch = elbow * (1 + 0.4 * swing) },
	}
end

--- Arms and legs of one who has no ground under them. Wild is how much they flail.
local function floats(share: number, wild: number): Stance
	local turn = share * PI2
	return {
		LeftShoulder = { Pitch = 2.3 + math.sin(turn) * 0.4 * wild, Roll = -0.4 },
		RightShoulder = { Pitch = 2.3 + math.sin(turn + 2) * 0.4 * wild, Roll = 0.4 },
		LeftElbow = { Pitch = 0.3 },
		RightElbow = { Pitch = 0.3 },
		LeftHip = { Pitch = 0.45 + math.sin(turn + 1) * 0.3 * wild },
		RightHip = { Pitch = 0.05 + math.sin(turn + 4) * 0.3 * wild },
		LeftKnee = { Pitch = -0.7 },
		RightKnee = { Pitch = -0.4 },
	}
end

--- Stands there with its weight on both legs, and with what else is given.
local function stands(share: number, more: Stance?): Stance
	local breath = math.sin(share * PI2)
	local stance: Stance = {
		Waist = { Pitch = breath * 0.01 },
		LeftShoulder = { Pitch = breath * 0.02, Roll = -0.07 },
		RightShoulder = { Pitch = breath * 0.02, Roll = 0.07 },
		LeftElbow = { Pitch = 0.12 },
		RightElbow = { Pitch = 0.12 },
	}
	for name, turned in more or {} do
		stance[name] = turned
	end
	return stance
end

--- Hops from one foot to the other with its arms up.
local function dances(share: number, arm: number, sway: number): Stance
	local turn = share * PI2 * 2
	local beat = math.sin(turn)
	return {
		Root = { Roll = beat * sway, Lift = -0.1 + math.abs(beat) * 0.12 },
		Waist = { Yaw = beat * 0.25 },
		LeftShoulder = { Pitch = arm + beat * 0.6, Roll = -0.35 },
		RightShoulder = { Pitch = arm - beat * 0.6, Roll = 0.35 },
		LeftElbow = { Pitch = 0.8 },
		RightElbow = { Pitch = 0.8 },
		LeftHip = { Pitch = math.max(beat, 0) * 0.6, Roll = -beat * sway },
		RightHip = { Pitch = math.max(-beat, 0) * 0.6, Roll = -beat * sway },
		LeftKnee = { Pitch = -math.max(beat, 0) * 0.9 },
		RightKnee = { Pitch = -math.max(-beat, 0) * 0.9 },
	}
end

--- How far a gesture has begun or is over, from 0 to 1.
local function shown(share: number): number
	return math.clamp(math.min(share, 1 - share) * 8, 0, 1)
end

--- By what it does: how many seconds that takes, whether it goes on, and where the body is at a share of that.
export type Act = { Seconds: number, IsLooped: boolean, At: (share: number) -> Stance }
local ACTS: { [string]: Act } = {
	idle = {
		Seconds = 4,
		IsLooped = true,
		At = function(share)
			return stands(share)
		end,
	},
	walk = {
		Seconds = 1,
		IsLooped = true,
		At = function(share)
			return stride(share, 0.45, 0.7, 0.4, 0.25, 0.03, 0)
		end,
	},
	run = {
		Seconds = 0.67,
		IsLooped = true,
		At = function(share)
			return stride(share, 0.8, 1.2, 0.75, 1, 0.14, 0.15)
		end,
	},
	jump = {
		Seconds = 0.6,
		IsLooped = false,
		At = function()
			return floats(0, 0)
		end,
	},
	fall = {
		Seconds = 0.9,
		IsLooped = true,
		At = function(share)
			return floats(share, 1)
		end,
	},
	climb = {
		Seconds = 0.8,
		IsLooped = true,
		At = function(share)
			local reach = math.sin(share * PI2) * 0.45
			return {
				LeftShoulder = { Pitch = 2.5 + reach },
				RightShoulder = { Pitch = 2.5 - reach },
				LeftElbow = { Pitch = 0.3 - reach },
				RightElbow = { Pitch = 0.3 + reach },
				LeftHip = { Pitch = 0.7 - reach },
				RightHip = { Pitch = 0.7 + reach },
				LeftKnee = { Pitch = -1 + reach },
				RightKnee = { Pitch = -1 - reach },
			}
		end,
	},
	sit = {
		Seconds = 1,
		IsLooped = true,
		At = function()
			return {
				LeftShoulder = { Pitch = 0.4 },
				RightShoulder = { Pitch = 0.4 },
				LeftElbow = { Pitch = 0.5 },
				RightElbow = { Pitch = 0.5 },
				LeftHip = { Pitch = math.pi / 2, Roll = -0.08 },
				RightHip = { Pitch = math.pi / 2, Roll = 0.08 },
				LeftKnee = { Pitch = -math.pi / 2 },
				RightKnee = { Pitch = -math.pi / 2 },
			}
		end,
	},
	wave = {
		Seconds = 2.4,
		IsLooped = false,
		At = function(share)
			local up = shown(share)
			return stands(share, {
				RightShoulder = { Pitch = 2.6 * up, Roll = 0.07 + 0.35 * up },
				RightElbow = { Pitch = 0.3, Roll = math.sin(share * PI2 * 4) * 0.4 * up },
			})
		end,
	},
	point = {
		Seconds = 2.4,
		IsLooped = false,
		At = function(share)
			return stands(share, { RightShoulder = { Pitch = math.pi / 2 * shown(share) } })
		end,
	},
	cheer = {
		Seconds = 2.4,
		IsLooped = false,
		At = function(share)
			local up, beat = shown(share), math.sin(share * PI2 * 4)
			return stands(share, {
				Root = { Lift = math.abs(beat) * 0.25 * up },
				LeftShoulder = { Pitch = (2.7 + beat * 0.25) * up, Roll = -0.25 },
				RightShoulder = { Pitch = (2.7 - beat * 0.25) * up, Roll = 0.25 },
			})
		end,
	},
	laugh = {
		Seconds = 2.4,
		IsLooped = false,
		At = function(share)
			local up, beat = shown(share), math.sin(share * PI2 * 5)
			return stands(share, {
				Waist = { Pitch = (-0.18 + beat * 0.06) * up },
				LeftShoulder = { Pitch = 0.6 * up, Roll = 0.2 * up },
				RightShoulder = { Pitch = 0.6 * up, Roll = -0.2 * up },
				LeftElbow = { Pitch = 0.12 + 1.2 * up },
				RightElbow = { Pitch = 0.12 + 1.2 * up },
			})
		end,
	},
	dance = {
		Seconds = 1.8,
		IsLooped = true,
		At = function(share)
			return dances(share, 1.9, 0.1)
		end,
	},
	dance2 = {
		Seconds = 1.6,
		IsLooped = true,
		At = function(share)
			return dances(share, 1.1, 0.16)
		end,
	},
	dance3 = {
		Seconds = 2,
		IsLooped = true,
		At = function(share)
			return dances(share, 0.6, 0.12)
		end,
	},
}

local Walk = {}

local made: { [string]: Sketch } = {}

--- Works out all moments of something.
function Walk.Draw(act: Act): Sketch
	local frames: { Stance } = {}
	local count = math.ceil(act.Seconds * RATE)
	for index = 1, count do
		frames[index] = act.At((index - 1) / if act.IsLooped then count else math.max(count - 1, 1))
	end
	return { Seconds = act.Seconds, IsLooped = act.IsLooped, Frames = frames }
end

--- What a body does for an animation with that name.
function Walk.Sketch(name: string): Sketch
	local sketch = made[name] or Walk.Draw(ACTS[name] or ACTS.idle)
	made[name] = sketch
	return sketch
end

return Walk
