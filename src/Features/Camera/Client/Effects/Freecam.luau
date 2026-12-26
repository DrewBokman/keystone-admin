--!strict
--- Moves the camera on its own while the character stays where it is, see Lens/FreeCamera for what steers it.

local FreeCamera = require("@Client/Effects/Lens/FreeCamera")
local Scope = require("@Client/Core/Scope")

return function(_params: { [string]: any }): () -> ()
	local scope = Scope.new()
	FreeCamera(scope, {})
	return function()
		scope:Destroy()
	end
end
