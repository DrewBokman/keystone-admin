--!strict
--[[
	The layer that a storm puts over the picture makes everything darker and greyer, a bolt too, however bright that is.
	So the lightning can take the grey away for as long as it is bright. It is only lent the layer: while that fades in or
	out nothing happens, and the grey comes back exactly as it was.
]]

local Picture = {}

local WHITE = Color3.new(1, 1, 1)

local layer: ColorCorrectionEffect? = nil
local grey = WHITE

--- Lends the layer of a storm, with the colour that it has from now on.
function Picture.Lend(lent: ColorCorrectionEffect, tint: Color3)
	layer, grey = lent, tint
end

--- Takes it back, before it fades out. That of another storm stays.
function Picture.TakeBack(lent: ColorCorrectionEffect)
	if layer == lent then
		layer = nil
	end
end

--- How much of the grey is away, from 0 to 1.
function Picture.Clear(share: number)
	if layer then
		layer.TintColor = grey:Lerp(WHITE, share)
	end
end

return Picture
