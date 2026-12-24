--!strict
--- Keeps Roblox's camera from zooming while the wheel or two fingers mean something else. Returns what lets it zoom again.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

--- Studs behind the camera in which a wall means that it is closer than the player wants it.
local PUSHED = 1.5

return function(): () -> ()
	local player = Players.LocalPlayer :: Player
	local camera = Workspace.CurrentCamera
	local least, most = player.CameraMinZoomDistance, player.CameraMaxZoomDistance
	if not camera or least >= most then
		return function() end
	end
	local focus = camera.Focus.Position
	local back = camera.CFrame.Position - focus
	local now = math.clamp(back.Magnitude, least, most)
	if back.Magnitude > 1 and Workspace:Raycast(focus, back.Unit * (back.Magnitude + PUSHED)) then
		-- It would stay that close afterwards.
		return function() end
	end
	player.CameraMaxZoomDistance = now
	player.CameraMinZoomDistance = now
	return function()
		-- The experience may have set something else meanwhile.
		if player.CameraMaxZoomDistance == now then
			player.CameraMaxZoomDistance = most
		end
		if player.CameraMinZoomDistance == now then
			player.CameraMinZoomDistance = least
		end
	end
end
