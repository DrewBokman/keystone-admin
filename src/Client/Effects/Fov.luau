--!strict
--- Changes the field of view. Params: Degrees.

local Workspace = game:GetService("Workspace")

return function(params: { [string]: any }): () -> ()
	local camera = Workspace.CurrentCamera
	local original = camera.FieldOfView
	camera.FieldOfView = params.Degrees
	return function()
		camera.FieldOfView = original
	end
end
