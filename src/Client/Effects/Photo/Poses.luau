--!strict
--[[
	Poses for a copy of one's own character: moments of the emotes that come with Roblox, which every experience may play.
	They are the same ones as in Server/Services/Bots/Poses.
]]

local Client = script.Parent.Parent.Parent
local Scope = require(Client.Core.Scope)

export type Poses = { Show: (name: string, share: number) -> () }

type Entry = { Id: string, Label: string, R15: number, R6: number, Share: number }

--- With the part of each that looks best.
local LIST: { Entry } = {
	{ Id = "wave", Label = "Wave", R15 = 507770239, R6 = 128777973, Share = 0.4 },
	{ Id = "point", Label = "Point", R15 = 507770453, R6 = 128853357, Share = 0.5 },
	{ Id = "cheer", Label = "Cheer", R15 = 507770677, R6 = 129423030, Share = 0.45 },
	{ Id = "laugh", Label = "Laugh", R15 = 507770818, R6 = 129423131, Share = 0.4 },
	{ Id = "dance", Label = "Dance", R15 = 507771019, R6 = 182435998, Share = 0.3 },
	{ Id = "sit", Label = "Sit", R15 = 507768133, R6 = 178130996, Share = 0.5 },
	{ Id = "jump", Label = "Jump", R15 = 507765000, R6 = 125750702, Share = 0.6 },
}
--- Seconds that an animation may take to load.
local PATIENCE = 6

local Poses = {}

Poses.List = LIST

local function find(name: string): Entry?
	for _, entry in LIST do
		if entry.Id == name then
			return entry
		end
	end
	return nil
end

--- The part of a pose that it starts at.
function Poses.GetShare(name: string): number
	local entry = find(name)
	return if entry then entry.Share else 0
end

function Poses.new(scope: Scope.Scope, model: Model): Poses
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return { Show = function() end }
	end
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local tracks: { [string]: AnimationTrack } = {}
	local wanted, wantedShare = "", 0

	local function hold(track: AnimationTrack)
		track:AdjustSpeed(0)
		track.TimePosition = math.clamp(wantedShare, 0, 0.99) * track.Length
	end
	return {
		Show = function(name, share)
			wantedShare = share
			local entry = find(name)
			if not entry then
				return
			end
			local before = tracks[name]
			if name == wanted and before then
				hold(before)
				return
			end
			wanted = name
			for _, track in tracks do
				track:Stop(0)
			end
			local track: AnimationTrack
			if before then
				track = before
			else
				local animation = Instance.new("Animation")
				local id = if humanoid.RigType == Enum.HumanoidRigType.R15 then entry.R15 else entry.R6
				animation.AnimationId = `rbxassetid://{id}`
				local ok, loaded = pcall(function()
					return animator:LoadAnimation(animation)
				end)
				animation:Destroy()
				if not ok then
					return
				end
				track = loaded
				track.Looped = true
				track.Priority = Enum.AnimationPriority.Action4
				tracks[name] = track
				scope:Add(function()
					track:Stop(0)
					track:Destroy()
				end)
			end
			track:Play(0)
			hold(track)
			-- How long it is isn't known until it has loaded.
			scope:Add(task.spawn(function()
				local latest = os.clock() + PATIENCE
				while track.Length == 0 and os.clock() < latest do
					task.wait()
				end
				if wanted == name then
					hold(track)
				end
			end))
		end,
	}
end

return Poses
