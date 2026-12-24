--!strict
--[[
	Finds and stops cheating, as far as the server can see it. docs/ANTICHEAT.md explains it to owners.

	Movement, Guard, Traffic, Decoys and Tools find things and hand each one to Score.Add as an incident. Score
	turns those into points. Calibration knows for every check whether it may act in this place yet, which most
	have to earn. Actions tells staff or kicks.

	Everything here is about what the server measured. What a client says is a hint at most.

	Modules that need each other can't be loaded, so they only use what is further right:
	  Commands, API -> Movement, Guard, Traffic, Decoys, Tools, Doctor -> Actions, Notices -> Score -> Calibration
	What the rest of the server needs from here, to announce what it does to players, is in Movement/Allowances.
]]

local Settings = require(script.Parent.Settings)

local AntiCheat = {}

--- Starts every part, unless Config.AntiCheat turns it all off. Called once, after Network.Start.
function AntiCheat.Start()
	if not Settings.AntiCheat.Enabled then
		return
	end
	-- In this order, since those that find something need the score, and the score needs to know what may act.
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

return AntiCheat
