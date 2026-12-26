--!strict
--[[
	The active theme, as states. Everything the interface draws takes its look from here, so all
	of it follows when the theme changes, with a crossfade.

		New(scope, "TextLabel", {
			TextColor3 = Theme.color("Secondary"),
			FontFace = Theme.font("Medium"),
			TextSize = Theme.textSize("Small"),
		})

	Themes/Graphite.luau lists every token. Asking for one that doesn't exist is an error.

	Components let a theme replace them by being made with Theme.component:

		return Theme.component("Button", function(scope, options) ... end)

	When a theme brings its own Button, that is called instead, with the original as a third
	argument to build on. Overrides changes when a theme with components comes or goes, and the
	shell is then built again.
]]

local Client = script.Parent
local Core = Client.Core
local Device = require(Core.Device)
local Graphite = require(Client.Parent.Themes.Graphite)
local Motion = require(script.Motion)
local Scope = require(Core.Scope)
local State = require(Core.State)
local Warn = require(Core.Warn)

--- Values by group and name, with every colour a Color3.
export type Tokens = { [string]: { [string]: any } }

export type Component = (scope: Scope.Scope, options: any, original: any) -> any

--- A theme with everything filled in, as Theme/Library.luau makes it.
export type Resolved = {
	--- Its file name, which is what commands and the config call it.
	Id: string,
	Name: string,
	Tokens: Tokens,
	Components: { [string]: Component },
}

local Theme = {}

--- Pixels that spacing goes in steps of.
Theme.STEP = 4

--- Smallest side of anything meant for a finger.
Theme.TOUCH_TARGET = 44

--- Multiplies text, controls and the space between them. What the player chose in Keystone, on
--- top of what they asked Roblox for. Lasts for the session.
Theme.Scale = State.value(1)

--- Text is never smaller than this, whatever the scale.
local MIN_TEXT_SIZE = 12

--- Colours and measures take this long to change with the theme.
local CROSSFADE: Motion.Preset = { Speed = 16, Bounce = 0 }

--- An accent from the config is shifted until it stands out this much from the background.
local MIN_ACCENT_CONTRAST = 3

--- Lives as long as the client.
local scope = Scope.new()

--- What tokens are set to, and what is drawn, which may still be on its way there.
local wanted: { [string]: { [string]: State.State<any> } } = {}
local shown: { [string]: { [string]: State.State<any> } } = {}
local springs: { [string]: { [string]: Motion.Spring<any> } } = {}

--- Reads a colour written as "#RRGGBB". Anything else gives nil.
function Theme.hex(text: string): Color3?
	return if string.match(text, "^#%x%x%x%x%x%x$") then Color3.fromHex(text) else nil
end

local function luminance(color: Color3): number
	local function linear(channel: number): number
		return if channel <= 0.04045 then channel / 12.92 else ((channel + 0.055) / 1.055) ^ 2.4
	end
	return 0.2126 * linear(color.R) + 0.7152 * linear(color.G) + 0.0722 * linear(color.B)
end

--- How far apart two colours are in brightness, from 1 to 21. Small text needs 4.5.
function Theme.contrast(a: Color3, b: Color3): number
	local lighter, darker = luminance(a), luminance(b)
	if lighter < darker then
		lighter, darker = darker, lighter
	end
	return (lighter + 0.05) / (darker + 0.05)
end

--- Moves a colour towards the text colour until it can be seen on the background.
local function makeVisible(color: Color3, background: Color3, text: Color3, contrast: number?): Color3
	local result = color
	for step = 1, 10 do
		if Theme.contrast(result, background) >= (contrast or MIN_ACCENT_CONTRAST) then
			break
		end
		result = color:Lerp(text, step / 10)
	end
	return result
end

--- A colour from elsewhere, such as that of a team, so that it can be seen on a surface. It changes no more than it has to.
--- For small text ask for a contrast of 4.5.
function Theme.visible(color: Color3, contrast: number?): Color3
	return makeVisible(color, Theme.color("Base"):get(), Theme.color("Text"):get(), contrast)
end

--- The value of a token as it is drawn, whether it is a colour, a number or anything else.
function Theme.token(group: string, name: string): State.State<any>
	local tokens = shown[group] or error(`There is no theme token group "{group}"`, 2)
	return tokens[name] or error(`There is no theme token {group}.{name}`, 2)
end

function Theme.color(name: string): State.State<Color3>
	return Theme.token("Colors", name)
end

function Theme.font(name: string): State.State<Font>
	return Theme.token("Fonts", name)
end

local textSizes: { [string]: State.State<number> } = {}
--- A text size, adjusted to what the player asked Roblox for.
function Theme.textSize(name: string): State.State<number>
	local size = textSizes[name]
	if not size then
		size = State.computed(
			scope,
			{ Theme.token("TextSizes", name), Device.TextScale, Theme.Scale },
			function(base, asked, chosen)
				return math.max(MIN_TEXT_SIZE, math.round(base * asked * chosen))
			end
		)
		textSizes[name] = size
	end
	return size
end

local radii: { [string]: State.State<UDim> } = {}
--- A corner radius. "Round" makes a circle or a pill.
function Theme.radius(name: string): State.State<UDim>
	local radius = radii[name]
	if not radius then
		radius = if name == "Round"
			then State.value(UDim.new(1, 0))
			else State.computed(scope, { Theme.token("Radii", name) }, function(pixels: number)
				return UDim.new(0, pixels)
			end)
		radii[name] = radius
	end
	return radius
end

local spaces: { [number]: State.State<UDim> } = {}
--- A distance between things, in steps of 4 pixels, adjusted to how dense the theme is.
function Theme.space(steps: number): State.State<UDim>
	local space = spaces[steps]
	if not space then
		space = State.computed(
			scope,
			{ wanted.Density.Space, Theme.Scale },
			function(density: number, scale: number)
				return UDim.new(0, math.round(steps * Theme.STEP * density * scale))
			end
		)
		spaces[steps] = space
	end
	return space
end

local KINDS = { success = "Success", error = "Danger", warning = "Warning" }
--- The colour that stands for a kind of message.
function Theme.kind(kind: string): State.State<Color3>
	return Theme.color(KINDS[kind] or "Secondary")
end

local function fill(resolved: Tokens, accent: Color3?): Tokens
	local colors = table.clone(resolved.Colors)
	if accent then
		colors.Accent = makeVisible(accent, colors.Base, colors.Text)
	end
	colors.Selected = colors.Selected or colors.Base:Lerp(colors.Accent, resolved.Surface.Selected)
	local tokens = table.clone(resolved)
	tokens.Colors = colors
	return tokens
end

--- Token values as written in a theme file, with colours read.
function Theme.read(tokens: Tokens): Tokens
	local result: Tokens = {}
	for group, values in tokens do
		result[group] = {}
		for name, value in values do
			result[group][name] = if type(value) == "string" then Theme.hex(value) or value else value
		end
	end
	return result
end

--- What themes are filled up with.
Theme.Defaults = Theme.read(Graphite.Tokens :: any)

for group, values in fill(Theme.Defaults, nil) do
	wanted[group], shown[group], springs[group] = {}, {}, {}
	for name, value in values do
		wanted[group][name] = State.value(value)
		local animated = typeof(value) == "Color3" or group == "Radii" or group == "Surface"
		if animated and (type(value) == "number" or typeof(value) == "Color3") then
			local spring = Motion.spring(scope, value, CROSSFADE)
			springs[group][name] = spring
			shown[group][name] = spring.Value
		else
			shown[group][name] = wanted[group][name]
		end
	end
end

--- Height of buttons, fields and rows: 32 pixels, more for a gamepad on a television, and
--- enough for a finger on touch screens.
Theme.Control = State.computed(
	scope,
	{ Device.Input, wanted.Density.Controls, Theme.Scale },
	function(input: string, density: number, scale: number)
		local height = if input == "touch" then Theme.TOUCH_TARGET elseif input == "gamepad" then 40 else 32
		height = math.round(height * density * scale)
		return if input == "touch" then math.max(height, Theme.TOUCH_TARGET) else height
	end
)

--- Whether the experience has turned on blur behind surfaces, and of the scene behind dialogs.
Theme.BlurAllowed = State.value(false)
Theme.SceneBlurAllowed = State.value(false)

--- File name of the active theme.
Theme.Current = State.value("Graphite")

--- Components the active theme replaces. The same table for as long as they stay the same.
Theme.Overrides = State.value({} :: { [string]: Component })

--- Names of all components, and the fields that what they return must have. An empty list
--- means they return an instance.
local components: { [string]: { string } } = {}

--- Changes to a theme. The accent replaces the theme's own one.
function Theme.apply(theme: Resolved, accent: Color3?, instantly: boolean?)
	State.batch(function()
		for group, values in fill(theme.Tokens, accent) do
			for name, value in values do
				wanted[group][name]:set(value)
				local spring = springs[group][name]
				if spring and instantly then
					spring:Jump(value)
				elseif spring then
					spring:To(value)
				end
			end
		end
	end)
	Motion.Character.Speed = theme.Tokens.Motion.Speed
	Motion.Character.Bounce = theme.Tokens.Motion.Bounce

	Theme.Current:set(theme.Id)
	if next(theme.Components) or next(Theme.Overrides:get()) then
		Theme.Overrides:set(theme.Components)
	end
end

--- Warns about components that the active theme replaces although they don't exist. Only makes sense where every
--- component could be, so for staff.
function Theme.reportUnknown()
	for name in Theme.Overrides:get() do
		if not components[name] then
			Warn(`Theme "{Theme.Current:get()}" replaces a component called "{name}", which doesn't exist.`)
		end
	end
end

local function isUsable(result: any, fields: { string }): boolean
	if #fields == 0 then
		return typeof(result) == "Instance"
	end
	for _, field in fields do
		if type(result) ~= "table" or result[field] == nil then
			return false
		end
	end
	return true
end

--- Problems already reported, so that a broken component is mentioned once and not per button.
local reported: { [string]: boolean } = {}

--- Makes a component that themes can replace. The fields are what its result has to have when
--- it returns a table rather than an instance.
function Theme.component<O, R>(
	name: string,
	original: (scope: Scope.Scope, options: O) -> R,
	fields: { string }?
): (scope: Scope.Scope, options: O) -> R
	components[name] = fields or {}
	return function(parent, options)
		local override = Theme.Overrides:get()[name]
		if not override then
			return original(parent, options)
		end
		local own = parent:Child()
		local ok, result = pcall(override, own, options, original)
		if ok and isUsable(result, components[name]) then
			return result
		end
		own:Destroy()
		local problem = if ok then "it didn't return what the original does" else tostring(result)
		local key = `{Theme.Current:get()} {name} {problem}`
		if not reported[key] then
			reported[key] = true
			Warn(`Theme "{Theme.Current:get()}": {name} failed, using the default one: {problem}`)
		end
		return original(parent, options)
	end
end

return Theme
