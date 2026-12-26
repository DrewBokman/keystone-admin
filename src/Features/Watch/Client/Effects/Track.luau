--!strict
--- Marks players with an outline, their name and their distance, and points to those out of view.
--- Params: UserIds, or none for everyone else, and Hidden with those to leave out. The server sends
--- rough positions meanwhile, and Hidden when it changes.

local Marks = require("@Client/Effects/Overlay/Marks")

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local marks = Marks.Add({
		UserIds = params.UserIds,
		Hidden = params.Hidden,
		Label = true,
		Outline = true,
		Pointer = true,
	})
	return marks.Remove,
		function(data: any)
			if data.Hidden then
				marks.SetHidden(data.Hidden)
			else
				Marks.SetPositions(data)
			end
		end
end
