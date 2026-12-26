--!nonstrict
--[[
	Headless reproduction of Roblox's 2D layout.

	Layout.compute(collectors, viewport, set, setReadonly)
		Lays out every GuiObject below the given LayerCollectors. `set` receives each object (and the collector)
		with its absolute position and size; `setReadonly` receives derived properties such as TextBounds,
		AbsoluteContentSize and AbsoluteCanvasSize.
	Layout.measureText(text, fontFace, textSize, wrapWidth, richText, lineHeight) -> Vector2
	Layout.layoutText(spec) -> TextLayout, the line-by-line result the painter draws from.
	Layout.parseRichText(text) -> spans?, nil when Roblox would reject the markup and show it raw.

	How it works: properties are read once into plain nodes, then sizes are resolved top-down on demand. A node is
	resolved in width-then-height order so that wrapped text knows its width before its height is asked for.
	Everything is computed in the parent's unscaled units; UIScale is folded in when a node is placed.

	Coordinates follow Roblox: (0, 0) is the corner below the topbar inset, so a ScreenGui that ignores the
	inset starts at (0, -58).
]]

local Datatypes = require("./Datatypes")
local FontMetrics = require("./FontMetrics")

local Vector2 = Datatypes.Vector2

local Layout = {}

--- Height of the topbar inset in pixels.
Layout.TOPBAR = 58
--- Left edge of the free part of the topbar, right of the Roblox and chat buttons.
Layout.TOPBAR_FREE_X = 164

local INF = math.huge
local EPSILON = 0.01

-- Text ----------------------------------------------------------------------------------------------------------

export type TextStyle = {
	family: string,
	weight: number,
	style: string,
	size: number,
	color: string?,
	transparency: number?,
	underline: boolean?,
	strike: boolean?,
	upper: boolean?,
	smallCaps: boolean?,
	stroke: { [string]: string }?,
	mark: { [string]: string }?,
}

export type Run = {
	text: string,
	x: number,
	width: number,
	style: TextStyle,
	css: string,
	weight: number,
	italic: boolean,
	--- Font size in CSS pixels, and the baseline below the top of a line of this run's size.
	em: number,
	ascent: number,
	--- True for glyphs the font lacks; the painter centres a system glyph in `width`.
	missing: boolean,
}

--- `baseline` is measured from the top of the line; LineHeight above 1 is split evenly above and below the glyphs.
export type Line = { y: number, height: number, width: number, baseline: number, runs: { Run } }

export type TextLayout = {
	lines: { Line },
	width: number,
	height: number,
	--- False when text was cut, hidden or split inside a word.
	fits: boolean,
	size: number,
	substituted: string?,
}

export type TextSpec = {
	text: string,
	family: string,
	weight: number,
	style: string,
	size: number,
	richText: boolean?,
	lineHeight: number?,
	--- Wrap at this width; nil keeps every paragraph on one line.
	wrapWidth: number?,
	--- Box used for truncation, for dropping wrapped lines that do not fit, and for TextScaled.
	boxWidth: number?,
	boxHeight: number?,
	truncate: string?,
	scaled: boolean?,
	minSize: number?,
	maxSize: number?,
	maxGraphemes: number?,
}

type Span = { text: string, style: TextStyle }

local WEIGHTS: { [string]: number } = {
	thin = 100,
	extralight = 200,
	light = 300,
	regular = 400,
	medium = 500,
	semibold = 600,
	bold = 700,
	extrabold = 800,
	heavy = 900,
}

local ENTITIES = { lt = "<", gt = ">", amp = "&", quot = '"', apos = "'" }

local function parseAttributes(source: string): { [string]: string }?
	local attributes = {}
	local position = 1
	while true do
		position = string.match(source, "^%s*()", position) :: any
		if position > #source then
			return attributes
		end
		local name, quote, after = string.match(source, "^([%w_]+)%s*=%s*([\"'])()", position)
		if not name then
			return nil
		end
		local close = string.find(source, quote, after :: any, true)
		if not close then
			return nil
		end
		attributes[string.lower(name)] = string.sub(source, after :: any, close - 1)
		position = close + 1
	end
end

local STYLE_TAGS: { [string]: (style: any, attributes: { [string]: string }) -> () } = {
	b = function(style)
		style.weight = 700
	end,
	i = function(style)
		style.style = "Italic"
	end,
	u = function(style)
		style.underline = true
	end,
	s = function(style)
		style.strike = true
	end,
	uppercase = function(style)
		style.upper = true
	end,
	smallcaps = function(style)
		style.smallCaps = true
	end,
	stroke = function(style, attributes)
		style.stroke = attributes
	end,
	mark = function(style, attributes)
		style.mark = attributes
	end,
	font = function(style, attributes)
		if attributes.color then
			style.color = attributes.color
		end
		if attributes.size then
			style.size = math.clamp(tonumber(attributes.size) or style.size, 1, 100)
		end
		if attributes.face then
			style.family = attributes.face
		end
		if attributes.family then
			style.family = attributes.family
		end
		if attributes.weight then
			style.weight = tonumber(attributes.weight)
				or WEIGHTS[string.lower(attributes.weight)]
				or style.weight
		end
		if attributes.transparency then
			style.transparency = tonumber(attributes.transparency)
		end
	end,
}
STYLE_TAGS.uc = STYLE_TAGS.uppercase
STYLE_TAGS.sc = STYLE_TAGS.smallcaps

local function decodeEntities(text: string): string
	return (string.gsub(text, "&(%a+);", ENTITIES))
end

local function parseSpans(text: string, base: TextStyle): { Span }?
	local spans: { Span } = {}
	local stack: { { tag: string, style: TextStyle } } = { { tag = "", style = base } }
	local position = 1
	while position <= #text do
		local style = stack[#stack].style
		local open = string.find(text, "<", position, true)
		local stop = if open then open - 1 else #text
		if stop >= position then
			table.insert(spans, { text = decodeEntities(string.sub(text, position, stop)), style = style })
		end
		if not open then
			break
		end

		if string.sub(text, open, open + 3) == "<!--" then
			local _, close = string.find(text, "-->", open + 4, true)
			if not close then
				return nil
			end
			position = close + 1
			continue
		end

		local close = string.find(text, ">", open, true)
		if not close then
			return nil
		end
		local body = string.sub(text, open + 1, close - 1)
		position = close + 1
		local closing = string.match(body, "^/%s*(%w+)%s*$")
		if closing then
			if #stack == 1 or stack[#stack].tag ~= string.lower(closing) then
				return nil
			end
			table.remove(stack)
			continue
		end

		local name, rest = string.match(body, "^(%w+)(.*)$")
		if not name then
			return nil
		end
		name = string.lower(name)
		if name == "br" and string.match(rest, "^%s*/$") then
			table.insert(spans, { text = "\n", style = style })
			continue
		end
		local apply = STYLE_TAGS[name]
		local attributes = parseAttributes(rest)
		if not apply or not attributes then
			return nil
		end
		local nextStyle: any = table.clone(style)
		apply(nextStyle, attributes)
		table.insert(stack, { tag = name, style = nextStyle })
	end
	if #stack > 1 then
		return nil
	end
	return spans
end

--- Splits markup into styled spans. Returns nil for markup Roblox rejects (it then shows the raw text).
function Layout.parseRichText(text: string, base: TextStyle?): { Span }?
	return parseSpans(
		text,
		base or { family = FontMetrics.DEFAULT_FAMILY, weight = 400, style = "Normal", size = 14 }
	)
end

type Glyphs = {
	count: number,
	chars: { string },
	--- Prefix sums of advances: the width of i..j is sums[j + 1] - sums[i].
	sums: { number },
	styles: { TextStyle },
	faces: { FontMetrics.Face },
	sizes: { number },
	missing: { boolean },
	substituted: string?,
}

local glyphCache: { [string]: Glyphs } = {}
local glyphCacheSize = 0

local function shape(spec: TextSpec, size: number): Glyphs
	local key =
		`{spec.family}|{spec.weight}|{spec.style}|{size}|{if spec.richText then 1 else 0}|{spec.maxGraphemes or -1}|{spec.text}`
	local cached = glyphCache[key]
	if cached then
		return cached
	end

	local base: TextStyle = { family = spec.family, weight = spec.weight, style = spec.style, size = size }
	local spans = if spec.richText then parseSpans(spec.text, base) else nil
	if not spans then
		spans = { { text = spec.text, style = base } }
	end

	local glyphs: Glyphs = {
		count = 0,
		chars = {},
		sums = { 0 },
		styles = {},
		faces = {},
		sizes = {},
		missing = {},
		substituted = nil,
	}
	local count, total = 0, 0
	local limit = if spec.maxGraphemes and spec.maxGraphemes >= 0 then spec.maxGraphemes else INF
	for _, span in spans :: { Span } do
		local style = span.style
		local face = FontMetrics.resolve(style.family, style.weight, style.style)
		if face.substituted then
			glyphs.substituted = FontMetrics.familyName(style.family)
		end
		local text = string.gsub(span.text, "\r\n?", "\n")
		if style.upper then
			text = string.upper(text)
		end
		if not utf8.len(text) then
			text = string.gsub(text, "[\128-\255]", "?")
		end
		for _, codepoint in utf8.codes(text) do
			if count >= limit then
				break
			end
			local glyphSize = style.size
			local char = utf8.char(codepoint)
			if style.smallCaps and string.match(char, "%l") then
				char = string.upper(char)
				codepoint = string.byte(char)
				glyphSize *= 0.8
			end
			local advance, known = 0, true
			if codepoint == 9 then
				advance = select(1, FontMetrics.advance(face, 32)) * 4
			elseif codepoint ~= 10 then
				advance, known = FontMetrics.advance(face, codepoint)
			end
			count += 1
			total += advance * glyphSize
			glyphs.chars[count] = char
			glyphs.sums[count + 1] = total
			glyphs.styles[count] = style
			glyphs.faces[count] = face
			glyphs.sizes[count] = glyphSize
			glyphs.missing[count] = not known
		end
	end
	glyphs.count = count

	if glyphCacheSize > 4000 then
		table.clear(glyphCache)
		glyphCacheSize = 0
	end
	glyphCache[key] = glyphs
	glyphCacheSize += 1
	return glyphs
end

type Break = { first: number, last: number }

--- Greedy line breaking at whitespace; a word wider than the line is split between characters.
local function breakLines(glyphs: Glyphs, width: number): ({ Break }, boolean)
	local chars, sums = glyphs.chars, glyphs.sums
	local lines: { Break } = {}
	local splitWord = false
	local start = 1
	local index = 1
	local lastSpace: number? = nil
	while index <= glyphs.count do
		local char = chars[index]
		if char == "\n" then
			table.insert(lines, { first = start, last = index - 1 })
			start = index + 1
			lastSpace = nil
		elseif char == " " or char == "\t" then
			lastSpace = index
		elseif index > start and sums[index + 1] - sums[start] > width + EPSILON then
			local last
			if lastSpace then
				last = lastSpace
				start, index = start, lastSpace
			else
				splitWord = true
				last = index - 1
				index -= 1
			end
			local nextStart = last + 1
			while last >= start and (chars[last] == " " or chars[last] == "\t") do
				last -= 1
			end
			table.insert(lines, { first = start, last = last })
			start = nextStart
			lastSpace = nil
		end
		index += 1
	end
	table.insert(lines, { first = start, last = glyphs.count })
	return lines, splitWord
end

local function lineSize(glyphs: Glyphs, line: Break, fallback: number): number
	local size = 0
	for index = line.first, line.last do
		size = math.max(size, glyphs.styles[index].size)
	end
	return if size > 0 then size else fallback
end

local function boundsOf(glyphs: Glyphs, lines: { Break }, size: number, lineHeight: number): (number, number)
	local width, height = 0, 0
	for _, line in lines do
		if line.last >= line.first then
			width = math.max(width, glyphs.sums[line.last + 1] - glyphs.sums[line.first])
		end
		height += lineSize(glyphs, line, size) * lineHeight
	end
	return math.ceil(width - EPSILON), math.ceil(height - EPSILON)
end

local function makeRun(glyphs: Glyphs, first: number, last: number, x: number): Run
	local face, size = glyphs.faces[first], glyphs.sizes[first]
	return {
		text = table.concat(glyphs.chars, "", first, last),
		x = x,
		width = glyphs.sums[last + 1] - glyphs.sums[first],
		style = glyphs.styles[first],
		css = face.css,
		weight = face.weight,
		italic = face.style == "Italic",
		em = face.emPerSize * size,
		ascent = face.ascentPerSize * size,
		missing = glyphs.missing[first],
	}
end

local function makeRuns(glyphs: Glyphs, line: Break): { Run }
	local runs = {}
	local first = line.first
	for index = line.first, line.last do
		local following = index + 1
		if
			following > line.last
			or glyphs.styles[following] ~= glyphs.styles[first]
			or glyphs.sizes[following] ~= glyphs.sizes[first]
			or glyphs.missing[following] ~= glyphs.missing[first]
			or (glyphs.missing[following] and glyphs.sums[following + 1] > glyphs.sums[following])
		then
			table.insert(runs, makeRun(glyphs, first, index, glyphs.sums[first] - glyphs.sums[line.first]))
			first = following
		end
	end
	return runs
end

--- Cuts a line so that it and an ellipsis fit into `width`. AtEnd prefers a word boundary, SplitWord does not.
local function truncateLine(glyphs: Glyphs, line: Break, width: number, mode: string): (Break, Run)
	local anchor = math.max(1, math.min(line.last, glyphs.count))
	local face, size, style = glyphs.faces[anchor], glyphs.sizes[anchor], glyphs.styles[anchor]
	local advance, known = FontMetrics.advance(face, 0x2026)
	local ellipsis = advance * size
	local last = line.last
	while
		last >= line.first
		and glyphs.sums[last + 1] - glyphs.sums[line.first] + ellipsis > width + EPSILON
	do
		last -= 1
	end
	if mode == "AtEnd" and last < line.last and glyphs.chars[last + 1] ~= " " then
		local word = last
		while word >= line.first and glyphs.chars[word] ~= " " do
			word -= 1
		end
		if word >= line.first then
			last = word
		end
	end
	while last >= line.first and glyphs.chars[last] == " " do
		last -= 1
	end
	local x = if last >= line.first then glyphs.sums[last + 1] - glyphs.sums[line.first] else 0
	return { first = line.first, last = last }, {
		text = "…",
		x = x,
		width = ellipsis,
		style = style,
		css = face.css,
		weight = face.weight,
		italic = face.style == "Italic",
		em = face.emPerSize * size,
		ascent = face.ascentPerSize * size,
		missing = not known,
	}
end

local function scaledSize(spec: TextSpec): number
	local low = math.clamp(math.floor(spec.minSize or 1), 1, 100)
	local high = math.clamp(math.floor(spec.maxSize or 100), low, 100)
	local width, height = spec.boxWidth or INF, spec.boxHeight or INF
	local lineHeight = spec.lineHeight or 1
	local best = low
	while low <= high do
		local size = (low + high) // 2
		local glyphs = shape(spec, size)
		local lines, split = breakLines(glyphs, width)
		local w, h = boundsOf(glyphs, lines, size, lineHeight)
		if not split and w <= math.ceil(width) and h <= height + EPSILON then
			best = size
			low = size + 1
		else
			high = size - 1
		end
	end
	return best
end

--- Breaks, truncates and measures text the way a TextLabel with these properties would.
function Layout.layoutText(spec: TextSpec): TextLayout
	local lineHeight = spec.lineHeight or 1
	local size = spec.size
	local wrapWidth = spec.wrapWidth or INF
	if spec.scaled then
		size = scaledSize(spec)
		wrapWidth = spec.boxWidth or INF
	end

	local glyphs = shape(spec, size)
	local lines, splitWord = breakLines(glyphs, wrapWidth)
	local fits = not splitWord
	local boxWidth, boxHeight = spec.boxWidth or INF, spec.boxHeight or INF
	local truncate = spec.truncate or "None"

	-- Wrapped lines that do not fit vertically are not drawn at all.
	local hidden = false
	if wrapWidth < INF then
		local height = 0
		for index, line in lines do
			height += lineSize(glyphs, line, size) * lineHeight
			if height > boxHeight + 0.5 then
				hidden = true
				fits = false
				lines = table.move(lines, 1, index - 1, 1, {})
				break
			end
		end
	end

	local result: { Line } = {}
	local y, width = 0, 0
	for index, line in lines do
		local height = lineSize(glyphs, line, size) * lineHeight
		local lineWidth = if line.last >= line.first
			then glyphs.sums[line.last + 1] - glyphs.sums[line.first]
			else 0
		local ellipsis: Run? = nil
		if lineWidth > boxWidth + 0.5 then
			fits = false
		end
		if truncate ~= "None" and (lineWidth > boxWidth + 0.5 or (hidden and index == #lines)) then
			line, ellipsis = truncateLine(glyphs, line, boxWidth, truncate)
			lineWidth = (ellipsis :: Run).x + (ellipsis :: Run).width
		end
		local runs = makeRuns(glyphs, line)
		if ellipsis then
			table.insert(runs, ellipsis)
		end
		local ascent = 0
		for _, run in runs do
			ascent = math.max(ascent, run.ascent)
		end
		local baseline = (height - height / lineHeight) / 2 + ascent
		table.insert(result, { y = y, height = height, width = lineWidth, baseline = baseline, runs = runs })
		width = math.max(width, lineWidth)
		y += height
	end
	if y > boxHeight + 0.5 then
		fits = false
	end

	return {
		lines = result,
		width = math.ceil(width - EPSILON),
		height = math.ceil(y - EPSILON),
		fits = fits,
		size = size,
		substituted = glyphs.substituted,
	}
end

local function measure(spec: TextSpec, wrapWidth: number): (number, number)
	local glyphs = shape(spec, spec.size)
	local lines = breakLines(glyphs, wrapWidth)
	return boundsOf(glyphs, lines, spec.size, spec.lineHeight or 1)
end

--- TextBounds for the given text. A nil wrapWidth means no wrapping.
function Layout.measureText(
	text: string,
	fontFace: any,
	textSize: number,
	wrapWidth: number?,
	richText: boolean?,
	lineHeight: number?
): any
	local width, height = measure({
		text = text,
		family = fontFace.Family,
		weight = fontFace.Weight.Value,
		style = fontFace.Style.Name,
		size = textSize,
		richText = richText,
		lineHeight = lineHeight,
	}, wrapWidth or INF)
	return Vector2.new(width, height)
end

--- A place a caret can stand at: before the byte `position`, on a line, in the units of the spec.
export type CaretStop = { position: number, line: number, x: number, y: number, height: number }

--- Every place a caret can stand at in this text, in order: before each character and at the end. For text
--- without rich text. xAlignment is "Left", "Center" or "Right".
function Layout.caretStops(spec: TextSpec, xAlignment: string?): { CaretStop }
	local glyphs = shape(spec, spec.size)
	local lines = breakLines(glyphs, spec.wrapWidth or INF)
	local part = if xAlignment == "Center" then 0.5 elseif xAlignment == "Right" then 1 else 0
	local stops: { CaretStop } = {}
	local position, y = 1, 0
	for index, line in lines do
		local following = lines[index + 1]
		local height = lineSize(glyphs, line, spec.size) * (spec.lineHeight or 1)
		local width = if line.last >= line.first
			then glyphs.sums[line.last + 1] - glyphs.sums[line.first]
			else 0
		local left = if spec.boxWidth then (spec.boxWidth - width) * part else 0
		-- Up to the line break or the spaces that wrapping leaves out, or up to the end of the text.
		for at = line.first, if following then following.first - 1 else glyphs.count + 1 do
			local x = math.min((glyphs.sums[at] or 0) - glyphs.sums[line.first], width)
			table.insert(stops, { position = position, line = index, x = left + x, y = y, height = height })
			position += #(glyphs.chars[at] or "")
		end
		y += height
	end
	return stops
end

-- Node tree -----------------------------------------------------------------------------------------------------

type Dim = { s: number, o: number }

type Padding = { l: Dim, r: Dim, t: Dim, b: Dim }

type Node = {
	inst: any,
	name: string,
	visible: boolean,
	sx: number,
	ox: number,
	sy: number,
	oy: number,
	px: number,
	pox: number,
	py: number,
	poy: number,
	ax: number,
	ay: number,
	autoX: boolean,
	autoY: boolean,
	sizeConstraint: string,
	rotation: number,
	order: number,
	scale: number,
	minW: number,
	minH: number,
	maxW: number,
	maxH: number,
	aspect: { ratio: number, type: string, dominant: string }?,
	padding: Padding?,
	flex: { grow: number, shrink: number, align: string }?,
	--- GuiObject children in tree order, including those below Folders.
	children: { Node },
	--- The visible children arranged by `layout`, sorted. Empty without a layout.
	items: { Node },
	layout: any?,
	text: any?,
	scroll: any?,
	--- Size cache: resolved size per parent size and forced size.
	memo: { [string]: { number } },
}

local GUI, TEXT, SCROLL, MODIFIER, OTHER = "gui", "text", "scroll", "modifier", "other"
local kinds: { [string]: string } = {}

local function kindOf(inst: any): string
	local class = inst.ClassName
	local kind = kinds[class]
	if not kind then
		if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
			kind = TEXT
		elseif inst:IsA("ScrollingFrame") then
			kind = SCROLL
		elseif inst:IsA("GuiObject") then
			kind = GUI
		elseif string.sub(class, 1, 2) == "UI" then
			kind = MODIFIER
		else
			kind = OTHER
		end
		kinds[class] = kind
	end
	return kind
end

local function dim(udim: any): Dim
	return { s = udim.Scale, o = udim.Offset }
end

local function readText(inst: any): any
	local text, placeholder = inst.Text, false
	if inst.ClassName == "TextBox" and text == "" then
		text, placeholder = inst.PlaceholderText, true
	end
	local font = inst.FontFace
	local graphemes = inst.MaxVisibleGraphemes
	return {
		text = text,
		placeholder = placeholder,
		family = font.Family,
		weight = font.Weight.Value,
		style = font.Style.Name,
		size = math.clamp(inst.TextSize, 1, 100),
		richText = inst.RichText and not placeholder,
		lineHeight = math.clamp(inst.LineHeight, 1, 3),
		wrapped = inst.TextWrapped,
		scaled = inst.TextScaled,
		truncate = inst.TextTruncate.Name,
		-- Measuring ignores MaxVisibleGraphemes so that typewriter effects do not reflow.
		graphemes = graphemes,
		minSize = nil,
		maxSize = nil,
	}
end

local buildNode: (inst: any) -> Node

local LAYOUTS = { UIListLayout = true, UIGridLayout = true, UIPageLayout = true, UITableLayout = true }

local function readLayout(inst: any): any
	local class = inst.ClassName
	if class == "UITableLayout" then
		error("Harness: UITableLayout not implemented", 0)
	end
	local layout: any = {
		inst = inst,
		class = class,
		horizontal = inst.FillDirection.Name == "Horizontal",
		sort = inst.SortOrder.Name,
		alignX = inst.HorizontalAlignment.Name,
		alignY = inst.VerticalAlignment.Name,
	}
	if class == "UIListLayout" then
		layout.gap = dim(inst.Padding)
		layout.wraps = inst.Wraps
		layout.flexX = inst.HorizontalFlex.Name
		layout.flexY = inst.VerticalFlex.Name
		layout.itemAlign = inst.ItemLineAlignment.Name
	elseif class == "UIGridLayout" then
		local cell, pad = inst.CellSize, inst.CellPadding
		layout.cellX, layout.cellY = dim(cell.X), dim(cell.Y)
		layout.gapX, layout.gapY = dim(pad.X), dim(pad.Y)
		layout.maxCells = inst.FillDirectionMaxCells
		layout.corner = inst.StartCorner.Name
	else
		layout.gap = dim(inst.Padding)
		layout.current = inst.CurrentPage
	end
	return layout
end

local FLEX_MODES: { [string]: { number } } =
	{ None = { 0, 0 }, Grow = { 1, 0 }, Shrink = { 0, 1 }, Fill = { 1, 1 } }

local function readModifier(node: Node, inst: any)
	local class = inst.ClassName
	if LAYOUTS[class] then
		-- Roblox honours the first layout object only.
		node.layout = node.layout or readLayout(inst)
	elseif class == "UIPadding" then
		node.padding = {
			l = dim(inst.PaddingLeft),
			r = dim(inst.PaddingRight),
			t = dim(inst.PaddingTop),
			b = dim(inst.PaddingBottom),
		}
	elseif class == "UIScale" then
		node.scale = math.max(inst.Scale, 0)
	elseif class == "UISizeConstraint" then
		local minSize, maxSize = inst.MinSize, inst.MaxSize
		node.minW, node.minH, node.maxW, node.maxH = minSize.X, minSize.Y, maxSize.X, maxSize.Y
	elseif class == "UIAspectRatioConstraint" then
		node.aspect =
			{ ratio = inst.AspectRatio, type = inst.AspectType.Name, dominant = inst.DominantAxis.Name }
	elseif class == "UITextSizeConstraint" then
		if node.text then
			node.text.minSize, node.text.maxSize = inst.MinTextSize, inst.MaxTextSize
		end
	elseif class == "UIFlexItem" then
		local mode = FLEX_MODES[inst.FlexMode.Name]
		node.flex = {
			grow = if mode then mode[1] else inst.GrowRatio,
			shrink = if mode then mode[2] else inst.ShrinkRatio,
			align = inst.ItemLineAlignment.Name,
		}
	end
end

local function readChildren(node: Node, inst: any, direct: boolean)
	for _, child in inst:GetChildren() do
		local kind = kindOf(child)
		if kind == MODIFIER then
			if direct then
				readModifier(node, child)
			end
		elseif kind == OTHER then
			-- GuiObjects below a Folder are positioned against the nearest GuiObject but ignored by its layout.
			if child.ClassName == "Folder" or child.ClassName == "Configuration" then
				readChildren(node, child, false)
			end
		else
			local childNode = buildNode(child)
			table.insert(node.children, childNode)
			if direct and childNode.visible then
				table.insert(node.items, childNode)
			end
		end
	end
end

local function sortItems(node: Node)
	if not node.layout then
		table.clear(node.items)
		return
	end
	local position: { [Node]: number } = {}
	for index, item in node.items do
		position[item] = index
	end
	local byName = node.layout.sort == "Name"
	table.sort(node.items, function(a, b)
		if byName then
			if a.name ~= b.name then
				return a.name < b.name
			end
		elseif a.order ~= b.order then
			return a.order < b.order
		end
		return position[a] < position[b]
	end)
end

local function emptyNode(inst: any): Node
	return {
		inst = inst,
		name = inst.Name,
		visible = true,
		sx = 0,
		ox = 0,
		sy = 0,
		oy = 0,
		px = 0,
		pox = 0,
		py = 0,
		poy = 0,
		ax = 0,
		ay = 0,
		autoX = false,
		autoY = false,
		sizeConstraint = "RelativeXY",
		rotation = 0,
		order = 0,
		scale = 1,
		minW = 0,
		minH = 0,
		maxW = INF,
		maxH = INF,
		aspect = nil,
		padding = nil,
		flex = nil,
		children = {},
		items = {},
		layout = nil,
		text = nil,
		scroll = nil,
		memo = {},
	}
end

function buildNode(inst: any): Node
	local node = emptyNode(inst)
	local size, position, anchor = inst.Size, inst.Position, inst.AnchorPoint
	local auto = inst.AutomaticSize.Name
	node.visible = inst.Visible
	node.sx, node.ox, node.sy, node.oy = size.X.Scale, size.X.Offset, size.Y.Scale, size.Y.Offset
	node.px, node.pox = position.X.Scale, position.X.Offset
	node.py, node.poy = position.Y.Scale, position.Y.Offset
	node.ax, node.ay = anchor.X, anchor.Y
	node.autoX = auto == "X" or auto == "XY"
	node.autoY = auto == "Y" or auto == "XY"
	node.sizeConstraint = inst.SizeConstraint.Name
	node.rotation = inst.Rotation
	node.order = inst.LayoutOrder

	local kind = kindOf(inst)
	if kind == TEXT then
		node.text = readText(inst)
	elseif kind == SCROLL then
		local canvas, canvasAuto = inst.CanvasSize, inst.AutomaticCanvasSize.Name
		local direction = inst.ScrollingDirection.Name
		node.scroll = {
			sx = canvas.X.Scale,
			ox = canvas.X.Offset,
			sy = canvas.Y.Scale,
			oy = canvas.Y.Offset,
			autoX = canvasAuto == "X" or canvasAuto == "XY",
			autoY = canvasAuto == "Y" or canvasAuto == "XY",
			position = inst.CanvasPosition,
			thickness = inst.ScrollBarThickness,
			insetX = inst.HorizontalScrollBarInset.Name,
			insetY = inst.VerticalScrollBarInset.Name,
			left = inst.VerticalScrollBarPosition.Name == "Left",
			scrollsX = inst.ScrollingEnabled and direction ~= "Y",
			scrollsY = inst.ScrollingEnabled and direction ~= "X",
		}
	end
	readChildren(node, inst, true)
	sortItems(node)
	return node
end

-- Sizing --------------------------------------------------------------------------------------------------------

type Item = { node: Node, x: number, y: number, w: number, h: number }

type Arrangement = { items: { Item }, w: number, h: number, cellW: number?, cellH: number?, cells: any? }

--- Left, right, top and bottom padding. Scale is relative to the padded object; an indefinite size counts as zero.
local function paddingOf(node: Node, w: number, h: number): (number, number, number, number)
	local padding = node.padding
	if not padding then
		return 0, 0, 0, 0
	end
	return padding.l.s * w + padding.l.o,
		padding.r.s * w + padding.r.o,
		padding.t.s * h + padding.t.o,
		padding.b.s * h + padding.b.o
end

local arrange: (node: Node, w: number, h: number, indefX: boolean, indefY: boolean) -> Arrangement

--- Content size of a node, padding included, on an axis whose own size is not known yet.
local function contentSize(
	node: Node,
	w: number,
	h: number,
	indefX: boolean,
	indefY: boolean
): (number, number)
	local l, r, t, b = paddingOf(node, if indefX then 0 else w, if indefY then 0 else h)
	local innerW = if indefX then 0 else math.max(w - l - r, 0)
	local innerH = if indefY then 0 else math.max(h - t - b, 0)
	local contentW, contentH = 0, 0

	local text = node.text
	if text and not text.scaled then
		local wrap = INF
		if text.wrapped then
			wrap = if indefX then node.maxW - l - r else innerW
		end
		contentW, contentH = measure(text, wrap)
	end

	if #node.children > 0 then
		local arrangement = arrange(node, innerW, innerH, indefX, indefY)
		contentW = math.max(contentW, arrangement.w)
		contentH = math.max(contentH, arrangement.h)
	end
	return contentW + l + r, contentH + t + b
end

--- Resolves a node's own (unscaled) size inside a parent area. `forceW`/`forceH` come from flex and grid layouts.
local function resolveSize(
	node: Node,
	parentW: number,
	parentH: number,
	forceW: number?,
	forceH: number?
): (number, number)
	local key = `{parentW},{parentH},{forceW or "-"},{forceH or "-"}`
	local cached = node.memo[key]
	if cached then
		return cached[1], cached[2]
	end

	local relX, relY = parentW, parentH
	if node.sizeConstraint == "RelativeXX" then
		relY = parentW
	elseif node.sizeConstraint == "RelativeYY" then
		relX = parentH
	end
	local w = math.max(node.sx * relX + node.ox, 0)
	local h = math.max(node.sy * relY + node.oy, 0)

	-- UISizeConstraint: the minimum wins over a smaller maximum.
	if forceW then
		w = forceW
	else
		if node.autoX then
			w = math.max(w, (contentSize(node, w, h, true, node.autoY)))
		end
		w = math.max(math.min(w, node.maxW), node.minW)
	end
	if forceH then
		h = forceH
	else
		if node.autoY then
			h = math.max(h, (select(2, contentSize(node, w, h, false, true))))
		end
		h = math.max(math.min(h, node.maxH), node.minH)
	end

	local aspect = node.aspect
	if aspect and aspect.ratio > 0 then
		local boxW, boxH = w, h
		if aspect.type == "ScaleWithParentSize" then
			boxW, boxH = parentW, parentH
			if aspect.dominant == "Width" then
				boxW = math.min(w, parentW)
			else
				boxH = math.min(h, parentH)
			end
		end
		if boxW / aspect.ratio <= boxH then
			w, h = boxW, boxW / aspect.ratio
		else
			w, h = boxH * aspect.ratio, boxH
		end
	end

	node.memo[key] = { w, h }
	return w, h
end

--- Size a node takes up in its parent, own UIScale included. Forced sizes are given in the same units.
local function outerSize(
	node: Node,
	parentW: number,
	parentH: number,
	forceW: number?,
	forceH: number?
): (number, number)
	local scale = node.scale
	if scale == 1 or scale == 0 then
		local w, h = resolveSize(node, parentW, parentH, forceW, forceH)
		return w * scale, h * scale
	end
	local w, h = resolveSize(
		node,
		parentW,
		parentH,
		if forceW then forceW / scale else nil,
		if forceH then forceH / scale else nil
	)
	return w * scale, h * scale
end

local function alignOffset(align: string, free: number): number
	if align == "Center" then
		return free / 2
	elseif align == "Right" or align == "Bottom" or align == "End" then
		return free
	end
	return 0
end

--- Leading offset and extra gap for the Space* flex alignments, or nil when `flex` is not one of them.
local function distribute(flex: string, free: number, count: number): (number?, number)
	if free <= 0 then
		return nil, 0
	elseif flex == "SpaceBetween" then
		if count < 2 then
			return nil, 0
		end
		return 0, free / (count - 1)
	elseif flex == "SpaceAround" then
		return free / count / 2, free / count
	elseif flex == "SpaceEvenly" then
		return free / (count + 1), free / (count + 1)
	end
	return nil, 0
end

type FlexItem = {
	node: Node,
	main: number,
	cross: number,
	grow: number,
	shrink: number,
	min: number,
	max: number,
	align: string,
	--- Cross size imposed by stretching.
	forced: number?,
}

local function flexLine(line: { FlexItem }, free: number): boolean
	local growing = free > 0
	local open: { [FlexItem]: boolean } = {}
	for _, item in line do
		if (if growing then item.grow else item.shrink * item.main) > 0 then
			open[item] = true
		end
	end
	if not next(open) or free == 0 then
		return false
	end
	local base: { [FlexItem]: number } = {}
	for item in open do
		base[item] = item.main
	end
	-- Clamped items drop out and leave their share to the others.
	while next(open) and math.abs(free) > EPSILON do
		local total = 0
		for item in open do
			total += if growing then item.grow else item.shrink * base[item]
		end
		local used, clamped = 0, {}
		for item in open do
			local share = free * (if growing then item.grow else item.shrink * base[item]) / total
			local wanted = base[item] + share
			local actual = math.max(math.min(wanted, item.max), item.min, 0)
			item.main = actual
			if actual ~= wanted then
				used += actual - base[item]
				table.insert(clamped, item)
			end
		end
		if #clamped == 0 then
			break
		end
		for _, item in clamped do
			open[item] = nil
		end
		free -= used
	end
	return true
end

local function arrangeList(node: Node, w: number, h: number, indefX: boolean, indefY: boolean): Arrangement
	local layout = node.layout
	local horizontal = layout.horizontal
	local mainSize, crossSize = if horizontal then w else h, if horizontal then h else w
	local indefMain, indefCross = if horizontal then indefX else indefY, if horizontal then indefY else indefX
	local mainFlex, crossFlex = layout.flexX, layout.flexY
	local mainAlign, crossAlign = layout.alignX, layout.alignY
	if not horizontal then
		mainFlex, crossFlex = crossFlex, mainFlex
		mainAlign, crossAlign = crossAlign, mainAlign
	end
	local gap = layout.gap.s * mainSize + layout.gap.o

	local function sizeOf(child: Node, main: number?, cross: number?): (number, number)
		if horizontal then
			return outerSize(child, w, h, main, cross)
		end
		local cw, ch = outerSize(child, w, h, cross, main)
		return ch, cw
	end

	local function clampCross(child: Node, cross: number): number
		local low = (if horizontal then child.minH else child.minW) * child.scale
		local high = (if horizontal then child.maxH else child.maxW) * child.scale
		return math.max(math.min(cross, high), low)
	end

	local wrapAt = INF
	if layout.wraps then
		wrapAt = mainSize
		if indefMain then
			local l, r, t, b = paddingOf(node, 0, 0)
			wrapAt = if horizontal then node.maxW - l - r else node.maxH - t - b
		end
	end

	local stretchLines = crossFlex == "Fill"
	local lines: { { FlexItem } } = {}
	local line: { FlexItem } = {}
	local used = 0
	for _, child in node.items do
		local flex = child.flex
		local default = if mainFlex == "Fill" then 1 else 0
		local align = if flex and flex.align ~= "Automatic" then flex.align else layout.itemAlign
		if align == "Automatic" then
			align = if crossFlex ~= "None" then "Stretch" else crossAlign
		end
		local item: FlexItem = {
			node = child,
			main = 0,
			cross = 0,
			grow = if flex then flex.grow else default,
			shrink = if flex then flex.shrink else default,
			min = (if horizontal then child.minW else child.minH) * child.scale,
			max = (if horizontal then child.maxW else child.maxH) * child.scale,
			align = align,
			forced = nil,
		}
		if align == "Stretch" and stretchLines and not layout.wraps and not indefCross then
			item.forced = clampCross(child, crossSize)
		end
		item.main, item.cross = sizeOf(child, nil, item.forced)
		if #line > 0 and used + gap + item.main > wrapAt + EPSILON then
			table.insert(lines, line)
			line, used = {}, 0
		end
		used += item.main + (if #line > 0 then gap else 0)
		table.insert(line, item)
	end
	if #line > 0 then
		table.insert(lines, line)
	end

	local lineMain: { number }, lineCross: { number } = {}, {}
	local contentMain, contentCross = 0, 0
	for index, current in lines do
		-- Items stretch to the largest one in the line, which can change their main size (wrapped text).
		local cross = 0
		for _, item in current do
			cross = math.max(cross, item.cross)
		end
		local total = gap * (#current - 1)
		for _, item in current do
			if item.align == "Stretch" and not item.forced and item.cross ~= cross then
				item.forced = clampCross(item.node, cross)
				item.main, item.cross = sizeOf(item.node, nil, item.forced)
			end
			total += item.main
		end
		-- Flex on the main axis can change cross sizes for the same reason.
		if not indefMain and flexLine(current, mainSize - total) then
			total = gap * (#current - 1)
			cross = 0
			for _, item in current do
				local forced = if stretchLines then item.forced else nil
				item.cross = select(2, sizeOf(item.node, item.main, forced))
				cross = math.max(cross, item.cross)
				total += item.main
			end
			for _, item in current do
				if item.align == "Stretch" then
					item.cross = clampCross(item.node, cross)
				end
			end
		end
		lineMain[index], lineCross[index] = total, cross
		contentMain = math.max(contentMain, total)
		contentCross += cross + (if index > 1 then gap else 0)
	end

	if stretchLines and not indefCross and #lines > 0 then
		local free = crossSize - contentCross
		if free > 0 or not layout.wraps then
			for index, current in lines do
				lineCross[index] = math.max(lineCross[index] + free / #lines, 0)
				for _, item in current do
					if item.align == "Stretch" then
						item.cross = clampCross(item.node, lineCross[index])
					end
				end
			end
			contentCross = crossSize
		end
	end

	local arrangement: Arrangement = { items = {}, w = 0, h = 0 }
	local freeCross = if indefCross then 0 else crossSize - contentCross
	local lead, extra = distribute(crossFlex, freeCross, #lines)
	local crossAt = lead or alignOffset(crossAlign, freeCross)
	for index, current in lines do
		local free = if indefMain then 0 else mainSize - lineMain[index]
		local mainLead, mainExtra = distribute(mainFlex, free, #current)
		local mainAt = mainLead or alignOffset(mainAlign, free)
		for _, item in current do
			local offset = crossAt + alignOffset(item.align, lineCross[index] - item.cross)
			table.insert(
				arrangement.items,
				if horizontal
					then { node = item.node, x = mainAt, y = offset, w = item.main, h = item.cross }
					else { node = item.node, x = offset, y = mainAt, w = item.cross, h = item.main }
			)
			mainAt += item.main + gap + mainExtra
		end
		crossAt += lineCross[index] + gap + extra
	end

	arrangement.w = if horizontal then contentMain else contentCross
	arrangement.h = if horizontal then contentCross else contentMain
	return arrangement
end

local function arrangeGrid(node: Node, w: number, h: number, indefX: boolean, indefY: boolean): Arrangement
	local layout = node.layout
	local cellW, cellH = layout.cellX.s * w + layout.cellX.o, layout.cellY.s * h + layout.cellY.o
	local gapX, gapY = layout.gapX.s * w + layout.gapX.o, layout.gapY.s * h + layout.gapY.o
	local horizontal = layout.horizontal
	local count = #node.items

	local limit = if horizontal then w else h
	local cell, gap = if horizontal then cellW else cellH, if horizontal then gapX else gapY
	local perLine
	if if horizontal then indefX else indefY then
		perLine = if layout.maxCells > 0 then layout.maxCells else math.max(count, 1)
		local l, r, t, b = paddingOf(node, 0, 0)
		local maximum = if horizontal then node.maxW - l - r else node.maxH - t - b
		if maximum < INF and cell + gap > 0 then
			perLine = math.min(perLine, math.max(math.floor((maximum + gap) / (cell + gap) + EPSILON), 1))
		end
	else
		perLine = if cell + gap > 0
			then math.max(math.floor((limit + gap) / (cell + gap) + EPSILON), 1)
			else 1
		if layout.maxCells > 0 then
			perLine = math.min(perLine, layout.maxCells)
		end
	end

	local inLine = math.min(perLine, count)
	local lineCount = math.ceil(count / perLine)
	local columns = if horizontal then inLine else lineCount
	local rows = if horizontal then lineCount else inLine
	local arrangement: Arrangement = {
		items = {},
		w = math.max(columns * cellW + (columns - 1) * gapX, 0),
		h = math.max(rows * cellH + (rows - 1) * gapY, 0),
		cellW = cellW,
		cellH = cellH,
		cells = Vector2.new(columns, rows),
	}
	local freeX, freeY = if indefX then 0 else w - arrangement.w, if indefY then 0 else h - arrangement.h
	local startX, startY = alignOffset(layout.alignX, freeX), alignOffset(layout.alignY, freeY)
	local fromRight = string.find(layout.corner, "Right") ~= nil
	local fromBottom = string.find(layout.corner, "Bottom") ~= nil
	for index, child in node.items do
		local along, across = (index - 1) % perLine, (index - 1) // perLine
		local column, row = if horizontal then along else across, if horizontal then across else along
		if fromRight then
			column = columns - 1 - column
		end
		if fromBottom then
			row = rows - 1 - row
		end
		-- Size constraints on an item override the cell.
		local itemW = math.max(math.min(cellW, child.maxW), child.minW)
		local itemH = math.max(math.min(cellH, child.maxH), child.minH)
		local cw, ch = outerSize(child, cellW, cellH, itemW * child.scale, itemH * child.scale)
		table.insert(arrangement.items, {
			node = child,
			x = startX + column * (cellW + gapX),
			y = startY + row * (cellH + gapY),
			w = cw,
			h = ch,
		})
	end
	return arrangement
end

local function arrangePages(node: Node, w: number, h: number): Arrangement
	local layout = node.layout
	local horizontal = layout.horizontal
	local current = 1
	for index, child in node.items do
		if child.inst == layout.current then
			current = index
		end
	end
	local arrangement: Arrangement = { items = {}, w = 0, h = 0 }
	local size = if horizontal then w else h
	local gap = layout.gap.s * size + layout.gap.o
	for index, child in node.items do
		local cw, ch = outerSize(child, w, h)
		local x, y = alignOffset(layout.alignX, w - cw), alignOffset(layout.alignY, h - ch)
		if horizontal then
			x += (index - current) * (size + gap)
		else
			y += (index - current) * (size + gap)
		end
		table.insert(arrangement.items, { node = child, x = x, y = y, w = cw, h = ch })
		arrangement.w, arrangement.h = math.max(arrangement.w, cw), math.max(arrangement.h, ch)
	end
	return arrangement
end

--- Positions the children inside the padded area and reports how far the visible ones reach.
function arrange(node: Node, w: number, h: number, indefX: boolean, indefY: boolean): Arrangement
	local layout = node.layout
	local arrangement: Arrangement
	if not layout then
		arrangement = { items = {}, w = 0, h = 0 }
	elseif layout.class == "UIListLayout" then
		arrangement = arrangeList(node, w, h, indefX, indefY)
	elseif layout.class == "UIGridLayout" then
		arrangement = arrangeGrid(node, w, h, indefX, indefY)
	else
		arrangement = arrangePages(node, w, h)
	end

	if #arrangement.items < #node.children then
		local placed: { [Node]: boolean } = {}
		for _, item in arrangement.items do
			placed[item.node] = true
		end
		for _, child in node.children do
			if not placed[child] then
				local cw, ch = outerSize(child, w, h)
				local x = child.px * w + child.pox - child.ax * cw
				local y = child.py * h + child.poy - child.ay * ch
				table.insert(arrangement.items, { node = child, x = x, y = y, w = cw, h = ch })
				if not layout and child.visible then
					arrangement.w = math.max(arrangement.w, x + cw)
					arrangement.h = math.max(arrangement.h, y + ch)
				end
			end
		end
	end
	return arrangement
end

-- Placement -----------------------------------------------------------------------------------------------------

type Output = {
	set: (inst: any, position: any, size: any) -> (),
	setReadonly: (inst: any, property: string, value: any) -> (),
}

--- Window (visible area) and canvas size of a ScrollingFrame, in local units.
local function scrollMetrics(
	node: Node,
	w: number,
	h: number
): (number, number, number, number, boolean, boolean)
	local scroll = node.scroll
	local barX, barY = scroll.insetX == "Always", scroll.insetY == "Always"
	local windowW, windowH, canvasW, canvasH = w, h, w, h
	-- Two passes settle the case where one bar's inset makes the other bar necessary.
	for _ = 1, 3 do
		windowW = math.max(w - (if barY then scroll.thickness else 0), 0)
		windowH = math.max(h - (if barX then scroll.thickness else 0), 0)
		canvasW, canvasH = scroll.sx * windowW + scroll.ox, scroll.sy * windowH + scroll.oy
		if scroll.autoX or scroll.autoY then
			local baseW, baseH = math.max(windowW, canvasW), math.max(windowH, canvasH)
			if scroll.autoX then
				canvasW = math.max(canvasW, (contentSize(node, baseW, baseH, true, scroll.autoY)))
			end
			if scroll.autoY then
				canvasH = math.max(
					canvasH,
					(select(2, contentSize(node, math.max(windowW, canvasW), baseH, false, true)))
				)
			end
		end
		canvasW, canvasH = math.max(canvasW, windowW), math.max(canvasH, windowH)
		local needX = scroll.scrollsX and canvasW > windowW + EPSILON and scroll.thickness > 0
		local needY = scroll.scrollsY and canvasH > windowH + EPSILON and scroll.thickness > 0
		local nextX = barX or (scroll.insetX == "ScrollBar" and needX)
		local nextY = barY or (scroll.insetY == "ScrollBar" and needY)
		if nextX == barX and nextY == barY then
			break
		end
		barX, barY = nextX, nextY
	end
	return windowW, windowH, canvasW, canvasH, barX, barY
end

--- Text properties of a TextLabel, TextButton or TextBox as a TextSpec, for a text area in the same units.
function Layout.textSpec(text: any, areaW: number, areaH: number): TextSpec
	return {
		text = text.text,
		family = text.family,
		weight = text.weight,
		style = text.style,
		size = text.size,
		richText = text.richText,
		lineHeight = text.lineHeight,
		wrapWidth = if text.wrapped then areaW else nil,
		boxWidth = areaW,
		boxHeight = areaH,
		truncate = text.truncate,
		scaled = text.scaled,
		minSize = text.minSize,
		maxSize = text.maxSize,
		maxGraphemes = text.graphemes,
	}
end

local function place(
	output: Output,
	node: Node,
	x: number,
	y: number,
	w: number,
	h: number,
	scale: number,
	rotation: number
)
	local inst = node.inst
	rotation += node.rotation
	output.set(inst, Vector2.new(x, y), Vector2.new(w * scale, h * scale))
	output.setReadonly(inst, "AbsoluteRotation", rotation)

	local areaW, areaH = w, h
	local originX, originY = x, y
	local scroll = node.scroll
	if scroll then
		local windowW, windowH, canvasW, canvasH, _, barY = scrollMetrics(node, w, h)
		local maxX, maxY = math.max(canvasW - windowW, 0) * scale, math.max(canvasH - windowH, 0) * scale
		local position = scroll.position
		local clampedX, clampedY = math.clamp(position.X, 0, maxX), math.clamp(position.Y, 0, maxY)
		output.setReadonly(inst, "AbsoluteWindowSize", Vector2.new(windowW * scale, windowH * scale))
		output.setReadonly(inst, "AbsoluteCanvasSize", Vector2.new(canvasW * scale, canvasH * scale))
		if clampedX ~= position.X or clampedY ~= position.Y then
			output.setReadonly(inst, "CanvasPosition", Vector2.new(clampedX, clampedY))
		end
		areaW, areaH = canvasW, canvasH
		originX -= clampedX
		originY -= clampedY
		if scroll.left and barY then
			originX += scroll.thickness * scale
		end
	end

	local l, r, t, b = paddingOf(node, areaW, areaH)
	local innerW, innerH = math.max(areaW - l - r, 0), math.max(areaH - t - b, 0)

	local text = node.text
	if text then
		local spec = Layout.textSpec(text, innerW, innerH)
		local result = Layout.layoutText(spec)
		output.setReadonly(inst, "TextBounds", Vector2.new(result.width * scale, result.height * scale))
		output.setReadonly(inst, "TextFits", result.fits)
	end

	local layout = node.layout
	if #node.children == 0 then
		if layout then
			output.setReadonly(layout.inst, "AbsoluteContentSize", Vector2.new(0, 0))
		end
		return
	end
	local arrangement = arrange(node, innerW, innerH, false, false)
	if layout then
		output.setReadonly(
			layout.inst,
			"AbsoluteContentSize",
			Vector2.new(arrangement.w * scale, arrangement.h * scale)
		)
		if arrangement.cells then
			output.setReadonly(layout.inst, "AbsoluteCellCount", arrangement.cells)
			output.setReadonly(
				layout.inst,
				"AbsoluteCellSize",
				Vector2.new((arrangement.cellW :: number) * scale, (arrangement.cellH :: number) * scale)
			)
		end
	end
	for _, item in arrangement.items do
		local child = item.node
		local own = child.scale
		-- item.w includes the child's UIScale; place() wants the unscaled size and the accumulated scale.
		local cw, ch = if own > 0 then item.w / own else 0, if own > 0 then item.h / own else 0
		if layout then
			-- Roblox ignores the rotation of what a layout places, though not of what is inside of that.
			child.rotation = 0
		end
		place(
			output,
			child,
			originX + (l + item.x) * scale,
			originY + (t + item.y) * scale,
			cw,
			ch,
			scale * own,
			rotation
		)
	end
end

--- Area of a LayerCollector in Roblox's screen coordinates.
local function collectorRect(inst: any, viewport: any): (number, number, number, number)
	local class = inst.ClassName
	if class == "BillboardGui" then
		local size = inst.Size
		return 0, 0, size.X.Offset, size.Y.Offset
	elseif class == "SurfaceGui" then
		local size = inst.CanvasSize
		return 0, 0, size.X, size.Y
	elseif class ~= "ScreenGui" then
		return 0, -Layout.TOPBAR, viewport.X, viewport.Y
	end
	local insets = inst.ScreenInsets.Name
	if insets == "CoreUISafeInsets" and inst.IgnoreGuiInset then
		insets = "DeviceSafeInsets"
	end
	if insets == "CoreUISafeInsets" then
		return 0, 0, viewport.X, viewport.Y - Layout.TOPBAR
	elseif insets == "TopbarSafeInsets" then
		return Layout.TOPBAR_FREE_X, -Layout.TOPBAR, viewport.X - Layout.TOPBAR_FREE_X, Layout.TOPBAR
	end
	return 0, -Layout.TOPBAR, viewport.X, viewport.Y
end

function Layout.compute(
	rootLayerCollectors: { any },
	viewport: any,
	set: (inst: any, position: any, size: any) -> (),
	setReadonly: (inst: any, property: string, value: any) -> ()
)
	local output: Output = { set = set, setReadonly = setReadonly }
	for _, collector in rootLayerCollectors do
		local node = emptyNode(collector)
		readChildren(node, collector, true)
		sortItems(node)
		local x, y, w, h = collectorRect(collector, viewport)
		-- A UIScale below the collector scales its contents, not the collector itself.
		local scale = if node.scale > 0 then node.scale else 1
		place(output, node, x, y, w / scale, h / scale, scale, 0)
	end
end

return Layout
