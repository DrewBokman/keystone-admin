--!strict
--[[
	Shows somebody a film that staff made, once. Any key skips it, and the camera is back at once, whatever the server says.

	Params: Film, and UserId of whom it follows if it follows somebody.
]]

local Client = script.Parent.Parent
local Careful = require(script.Parent.Lens.Careful)
local Curtain = require(script.Parent.Lens.Curtain)
local Device = require(Client.Core.Device)
local Net = require(Client.Stores.Net)
local Reel = require(script.Parent.Lens.Reel)
local Subject = require(script.Parent.Lens.Subject)

return Careful(function(scope, params)
	Reel(scope, {
		Film = params.Film,
		IsOnce = true,
		Subject = if type(params.UserId) == "number" then Subject.new(params.UserId) else nil,
		Curtain = Curtain(scope),
		Hint = if Device.Input:get() == "touch" then "Tap to skip" else "Press any key to skip",
		OnEnd = function()
			task.defer(function()
				scope:Destroy()
			end)
			task.spawn(Net.UseTool, "film", { Do = "skip" })
		end,
	})
	return nil
end)
