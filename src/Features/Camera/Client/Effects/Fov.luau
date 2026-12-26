--!strict
--- Changes the field of view. Params: Degrees.

local Workspace = game:GetService("Workspace")

local Keep = require("@Client/Effects/Lens/Keep")

return function(params: { [string]: any }): () -> ()
	local camera = Workspace.CurrentCamera
	-- A film or a photo can have a zoom of its own meanwhile.
	local original = Keep.GetReal(camera, "FieldOfView")
	Keep.SetReal(camera, "FieldOfView", params.Degrees)
	return function()
		Keep.SetReal(camera, "FieldOfView", original)
	end
end
