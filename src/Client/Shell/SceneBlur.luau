--!strict
--[[
	Softens the game behind dialogs, with one BlurEffect that everything shares.

		SceneBlur(scope, amount)    -- a state from 0 to 1, usually the opacity of the shade

	The effect only exists while something needs it, because it costs fill rate and other scripts
	may have effects of their own.
]]

local Workspace = game:GetService("Workspace")

local Client = script.Parent.Parent
local Device = require(Client.Core.Device)
local Disguise = require(Client.Parent.Shared.Disguise)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

local amounts: { State.State<number> } = {}
local effect: BlurEffect? = nil

local function update()
	local amount = 0
	for _, state in amounts do
		amount = math.max(amount, state:get())
	end
	local camera = Workspace.CurrentCamera
	local size = math.clamp(amount, 0, 1) * Theme.token("Surface", "SceneBlur"):get()
	if size < 0.5 or not camera or Device.LowQuality:get() or not Theme.SceneBlurAllowed:get() then
		if effect then
			effect:Destroy()
			effect = nil
		end
		return
	end
	local blur = effect or Instance.new("BlurEffect")
	effect = blur
	blur.Name = Disguise.Get("KeystoneBlur")
	blur.Size = size
	blur.Parent = camera
end

return function(scope: Scope.Scope, amount: State.State<number>)
	table.insert(amounts, amount)
	scope:Add(function()
		table.remove(amounts, table.find(amounts, amount) :: number)
		update()
	end)
	scope:Add(amount:onChange(update))
	update()
end
