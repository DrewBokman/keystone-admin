--!strict
--- Points the camera at another player. Params: UserId of who to watch.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local function humanoidOf(player: Player?): Humanoid?
	local character = player and player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

return function(params: { [string]: any }): () -> ()
	-- Checked every frame because respawns, on either side, and streaming change the subject.
	local rendering = RunService.PreRender:Connect(function()
		local camera = Workspace.CurrentCamera
		local subject = humanoidOf(Players:GetPlayerByUserId(params.UserId))
		if camera and subject and camera.CameraSubject ~= subject then
			camera.CameraSubject = subject
		end
	end)

	return function()
		rendering:Disconnect()
		local camera = Workspace.CurrentCamera
		local own = humanoidOf(Players.LocalPlayer)
		if camera and own then
			camera.CameraSubject = own
		end
	end
end
