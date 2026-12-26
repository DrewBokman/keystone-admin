--!strict
--- Shows players through walls. Params: UserIds, or none for everyone else, Hidden with those to
--- leave out, and Style. The server sends rough positions meanwhile, and Hidden when it changes.

local Marks = require("@Client/Effects/Overlay/Marks")

local STYLES: { [string]: Marks.Request } = {
	full = { Label = true, Condition = true, Outline = true, Box = true, Line = true },
	box = { Label = true, Condition = true, Box = true },
	outline = { Label = true, Condition = true, Outline = true },
	names = { Label = true },
}

return function(params: { [string]: any }): (() -> (), (data: any) -> ())
	local request = table.clone(STYLES[params.Style] or STYLES.full)
	request.UserIds = params.UserIds
	request.Hidden = params.Hidden
	local marks = Marks.Add(request)
	return marks.Remove,
		function(data: any)
			if data.Hidden then
				marks.SetHidden(data.Hidden)
			else
				Marks.SetPositions(data)
			end
		end
end
