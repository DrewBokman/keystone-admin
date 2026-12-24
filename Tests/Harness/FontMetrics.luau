--!strict
--[[
	Font lookup and glyph advances for the headless layout engine.

	The numbers come from Tests/Preview/fonts/metrics.luau, which is generated from the very files the painter
	draws with, so what Layout measures is what the PNG shows.

	Roblox's TextSize is the height of a line, not the em size: the font is scaled until ascent + descent equals
	TextSize. `Face.emPerSize` carries that ratio.
]]

local metrics = require("../Preview/fonts/metrics")

export type Face = {
	family: string,
	style: "Normal" | "Italic",
	weight: number,
	--- Name of the CSS font-family render.mjs registers for this face.
	css: string,
	--- em size in pixels for a TextSize of 1.
	emPerSize: number,
	--- Distance from the top of a line to the baseline for a TextSize of 1.
	ascentPerSize: number,
	--- True when the requested family has no metrics and BuilderSans stands in for it.
	substituted: boolean,
	advances: { [number]: number },
}

local FontMetrics = {}

FontMetrics.DEFAULT_FAMILY = "BuilderSans"

--- Advance in em given to code points the font has no glyph for; the painter reserves the same width.
FontMetrics.FALLBACK_ADVANCE = 0.6
FontMetrics.FALLBACK_WIDE_ADVANCE = 1.2

local ALIASES: { [string]: string } = {
	Gotham = "BuilderSans",
	GothamSSm = "BuilderSans",
	Montserrat = "BuilderSans",
	Code = "RobotoMono",
	Inconsolata = "RobotoMono",
}

local families: { [string]: { Face } } = {}

for _, entry in metrics :: { any } do
	local height = entry.ascent + entry.descent
	local advances: { [number]: number } = {}
	local perSize = 1 / height
	for index = 1, #entry.ranges, 2 do
		for codepoint = entry.ranges[index], entry.ranges[index + 1] do
			advances[codepoint] = entry.common * perSize
		end
	end
	for codepoint, advance in entry.advances do
		advances[codepoint] = advance * perSize
	end
	families[entry.family] = families[entry.family] or {}
	table.insert(families[entry.family], {
		family = entry.family,
		style = entry.style,
		weight = entry.weight,
		css = entry.css,
		emPerSize = entry.unitsPerEm / height,
		ascentPerSize = entry.ascent / height,
		substituted = false,
		advances = advances,
	})
end

--- "rbxasset://fonts/families/BuilderSans.json" -> "BuilderSans". Plain names pass through.
function FontMetrics.familyName(family: string): string
	return (string.match(family, "([^/]+)%.json$") or family)
end

-- The CSS weight matching rules, which Roblox follows for weights a family does not ship.
local function weightDistance(wanted: number, have: number): number
	if have == wanted then
		return 0
	elseif wanted >= 400 and wanted <= 500 then
		if have > wanted and have <= 500 then
			return have - wanted
		end
		return if have < wanted then 1000 + wanted - have else 2000 + have - wanted
	elseif wanted < 400 then
		return if have < wanted then wanted - have else 1000 + have - wanted
	end
	return if have > wanted then have - wanted else 1000 + wanted - have
end

local resolved: { [string]: Face } = {}

--- Finds the face Roblox would use. A family without italics renders upright, as in Roblox.
function FontMetrics.resolve(family: string, weight: number, style: string): Face
	local key = `{family}|{weight}|{style}`
	local cached = resolved[key]
	if cached then
		return cached
	end

	local name = FontMetrics.familyName(family)
	local faces = families[name]
	local substituted = false
	if not faces then
		faces = families[ALIASES[name] or FontMetrics.DEFAULT_FAMILY]
		substituted = true
	end

	local best: Face, bestScore = faces[1], math.huge
	for _, face in faces do
		local score = weightDistance(weight, face.weight) + (if face.style == style then 0 else 10000)
		if score < bestScore then
			best, bestScore = face, score
		end
	end
	if substituted then
		best = table.clone(best)
		best.substituted = true
	end
	resolved[key] = best
	return best
end

--- Resolves a Font datatype.
function FontMetrics.fromFont(font: any): Face
	return FontMetrics.resolve(font.Family, font.Weight.Value, font.Style.Name)
end

local function isZeroWidth(codepoint: number): boolean
	return (codepoint >= 0x200B and codepoint <= 0x200F)
		or (codepoint >= 0x0300 and codepoint <= 0x036F)
		or (codepoint >= 0xFE00 and codepoint <= 0xFE0F)
		or (codepoint >= 0x1F3FB and codepoint <= 0x1F3FF)
		or codepoint == 0x2060
		or codepoint == 0xFEFF
end

local function isWide(codepoint: number): boolean
	return codepoint >= 0x1F000
		or (codepoint >= 0x2600 and codepoint <= 0x27BF)
		or (codepoint >= 0x2E80 and codepoint <= 0x9FFF)
		or (codepoint >= 0xAC00 and codepoint <= 0xD7A3)
		or (codepoint >= 0xFF00 and codepoint <= 0xFF60)
end

--- Advance for a TextSize of 1, and whether the font really has the glyph.
function FontMetrics.advance(face: Face, codepoint: number): (number, boolean)
	if isZeroWidth(codepoint) then
		return 0, true
	end
	local advance = face.advances[codepoint]
	if advance then
		return advance, true
	end
	local em = if isWide(codepoint) then FontMetrics.FALLBACK_WIDE_ADVANCE else FontMetrics.FALLBACK_ADVANCE
	return em * face.emPerSize, false
end

return FontMetrics
