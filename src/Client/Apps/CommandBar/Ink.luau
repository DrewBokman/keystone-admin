--!strict
--[[
	The colours of the command line. Each word gets the one of its meaning and changes over when
	that becomes clear. What was completed starts in the colour it was suggested in.

		local ink = Ink(scope)
		ink.Write(text, spans, ghost, completed)
		New(scope, "TextLabel", { RichText = true, Text = ink.Text })
]]

local Client = script.Parent.Parent.Parent
local Autocomplete = require(Client.Parent.Shared.Autocomplete)
local Motion = require(Client.Theme.Motion)
local Rich = require(script.Parent.Rich)
local Scope = require(Client.Core.Scope)
local State = require(Client.Core.State)
local Theme = require(Client.Theme)

export type Ink = {
	Text: State.State<string>,
	Write: (text: string, spans: { Autocomplete.Span }, ghost: string?, completed: boolean) -> (),
}

--- A stretch of text that changes from one colour to that of a token.
type Run = { Start: number, Finish: number, From: Color3, To: State.State<Color3> }

local COLORS: { [string]: string } = {
	prefix = "Secondary",
	chain = "Secondary",
	command = "Accent",
	unknown = "SyntaxInvalid",
	player = "SyntaxPlayer",
	selector = "SyntaxSelector",
	value = "SyntaxValue",
	text = "SyntaxText",
	invalid = "SyntaxInvalid",
}
local GHOST = "SyntaxGhost"

local CHANGE: Motion.Preset = { Speed = 24, Bounce = 0 }

--- How many bytes two texts have in common at the start, and after that at the end.
local function common(a: string, b: string): (number, number)
	local shortest = math.min(#a, #b)
	local first = 0
	while first < shortest and string.byte(a, first + 1) == string.byte(b, first + 1) do
		first += 1
	end
	local last = 0
	while last < shortest - first and string.byte(a, #a - last) == string.byte(b, #b - last) do
		last += 1
	end
	return first, last
end

return function(scope: Scope.Scope): Ink
	local text, ghost = "", nil :: string?
	local runs: { Run } = {}
	local changed = Motion.fade(scope, 1, CHANGE)
	local written = State.value("")

	local function colorOf(run: Run): Color3
		return run.From:Lerp(run.To:get(), math.clamp(changed.Value:get(), 0, 1))
	end

	local function draw()
		local parts: { string } = {}
		for _, run in runs do
			table.insert(parts, Rich.color(string.sub(text, run.Start, run.Finish), colorOf(run)))
		end
		if ghost then
			table.insert(parts, Rich.color(ghost, Theme.color(GHOST):get()))
		end
		written:set(table.concat(parts))
	end

	scope:Add(changed.Value:onChange(draw))
	local followed: { [string]: boolean } = { [GHOST] = true }
	for _, name in COLORS do
		followed[name] = true
	end
	for name in followed do
		scope:Add(Theme.color(name):onChange(draw))
	end

	return {
		Text = written,
		Write = function(newText, spans, newGhost, completed)
			local first, last = common(text, newText)
			local moves = false
			local before = runs
			--- The colour that a byte of the new text already had.
			local function earlier(byte: number): Color3?
				if byte > first and byte <= #newText - last then
					return if completed then Theme.color(GHOST):get() else nil
				end
				local old = if byte > first then byte - #newText + #text else byte
				for _, run in before do
					if old >= run.Start and old <= run.Finish then
						return colorOf(run)
					end
				end
				return nil
			end

			local new: { Run } = {}
			for _, span in spans do
				local to = Theme.color(COLORS[span.Kind])
				local function add(start: number, finish: number)
					if finish >= start then
						local from = earlier(start) or to:get()
						moves = moves or from ~= to:get()
						table.insert(new, { Start = start, Finish = finish, From = from, To = to })
					end
				end
				-- The new part of a word that was partly typed changes on its own.
				local split = if completed
						and first >= span.Start
						and first < span.Finish
					then first
					else span.Finish
				add(span.Start, split)
				add(split + 1, span.Finish)
			end
			runs, text, ghost = new, newText, newGhost
			if moves then
				changed:Jump(0)
				changed:To(1)
			end
			draw()
		end,
	}
end
