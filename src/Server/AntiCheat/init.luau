--!strict
--[[
	Finds and stops cheating, as far as the server can see it. docs/ANTICHEAT.md explains it to owners.

	Movement, Guard, Traffic, Decoys, Tools and Beat find things and hand each one to Score.Add as an incident. Score
	turns those into points. Calibration knows for every check whether it may act in this place yet, which most
	have to earn. Actions tells staff or kicks.

	Everything but Beat is about what the server measured. Beat asks scripts on players' devices, and what a device says
	is a hint at most.

	Modules that need each other can't be loaded, so they only use what is further right:
	  Commands, API -> Beat -> Movement, Guard, Traffic, Decoys, Tools, Doctor -> Actions, Notices -> Score
	  -> Calibration
	What the rest of the server needs from here, to announce what it does to players, is in Movement/Allowances.
]]

local Players = game:GetService("Players")

local Settings = require(script.Parent.Settings)

local AntiCheat = {}

local hasStarted = false

--- Starts every part. In this order, since those that find something need the score, and the score needs to know what
--- may act.
local function start()
	if hasStarted then
		return
	end
	hasStarted = true
	for _, module in
		{
			script.Calibration,
			script.Score,
			script.Notices,
			script.Actions,
			script.Movement,
			script.Traffic,
			script.Decoys,
			script.Tools,
			script.Beat,
		} :: { ModuleScript }
	do
		-- Commands have to work without the anti-cheat, and one part without another.
		local ok, problem = pcall(function()
			(require :: any)(module).Start()
		end)
		if not ok then
			warn(`[Keystone] The anti-cheat's {module.Name} could not start: {problem}`)
		end
	end
end

--- Clears what was found and lets go of everyone. The parts go on looking, so that they know where everyone is once it
--- is turned on again, but Score and Calibration don't let anything count meanwhile.
local function stop()
	if not hasStarted then
		return
	end
	(require :: any)(script.Score).ClearAll("turning the anti-cheat off")
	for _, player in Players:GetPlayers() do
		(require :: any)(script.Movement).Release(player)
	end
end

--- Starts it, unless the settings turn it off, and follows them from then on. Called once, after Network.Start.
function AntiCheat.Start()
	local function follow()
		if Settings.AntiCheat.Enabled then
			start()
		else
			stop()
		end
	end
	follow()
	Settings.Follow({ "AntiCheat.Enabled" }, follow)
end

return AntiCheat
