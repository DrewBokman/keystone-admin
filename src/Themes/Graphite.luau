--!strict
--[[
	The default theme, and the complete list of tokens. Every other theme falls back to this one,
	so keep the file and don't remove anything from it. docs/THEMES.md explains how to make one.

	Colours are "#RRGGBB" or a Color3.
]]

local SANS = "rbxasset://fonts/families/BuilderSans.json"
local MONO = "rbxasset://fonts/families/RobotoMono.json"

return {
	Name = "Graphite",
	Tokens = {
		Colors = {
			-- Surfaces, from a window's background to a pressed row.
			Base = "#171A1D",
			Raised = "#1F2428",
			Hover = "#282E33",
			Pressed = "#30373D",
			Line = "#333A40",
			Text = "#ECEFF1",
			Secondary = "#AEB7BE",
			--- Decoration and disabled text only. Too dim for text anyone has to read.
			Faint = "#6E7881",
			--- Focus, selection and command names. Config.Interface.Accent replaces it.
			Accent = "#5EC2B7",
			--- The main button of a view, and the labels on it and on a dangerous one.
			Primary = "#ECEFF1",
			OnPrimary = "#171A1D",
			OnDanger = "#171A1D",
			Success = "#6CC788",
			Warning = "#F2B84B",
			Danger = "#E5736B",
			--- A role whose own colour can't be used.
			Role = "#AEB7BE",
			--- Behind dialogs, and the shadow under floating surfaces.
			Backdrop = "#0A0C0D",
			Shadow = "#0A0C0D",
			--- The buttons in the top bar, which sit next to Roblox's own.
			Launcher = "#121215",
			OnLauncher = "#F7F7F8",
			--- What the command line understood. Command names use the accent.
			SyntaxPlayer = "#A9C7F5",
			SyntaxSelector = "#C9B6F2",
			SyntaxValue = "#F0C987",
			SyntaxText = "#ECEFF1",
			SyntaxInvalid = "#E5736B",
			SyntaxGhost = "#7D878F",
			--- Kinds of things in a chart, in this order. Neighbours can be told apart without seeing red or green.
			Series1 = "#338CED",
			Series2 = "#E76624",
			Series3 = "#00A888",
			Series4 = "#D28E05",
			Series5 = "#E24D8B",
			Series6 = "#9887EF",
		},
		Fonts = {
			Regular = Font.new(SANS, Enum.FontWeight.Regular),
			Medium = Font.new(SANS, Enum.FontWeight.Medium),
			SemiBold = Font.new(SANS, Enum.FontWeight.SemiBold),
			Bold = Font.new(SANS, Enum.FontWeight.Bold),
			--- Command text.
			Mono = Font.new(MONO, Enum.FontWeight.Regular),
			MonoMedium = Font.new(MONO, Enum.FontWeight.Medium),
		},
		--- Never below 12. Roblox sizes text by line height, so these look smaller than in CSS.
		TextSizes = { Tiny = 12, Small = 14, Body = 16, Title = 20, Display = 28 },
		--- Pixels. Surface is for windows, Control for buttons and rows, Chip for small parts.
		Radii = { Surface = 12, Control = 8, Chip = 6, Launcher = 22 },
		--- Thickness in pixels.
		Strokes = { Line = 1, Focus = 2 },
		--- Multiplies the space between things, and the height of buttons and rows. Touch targets
		--- never go below 44 pixels.
		Density = { Space = 1, Controls = 1 },
		Surface = {
			--- Transparency of floating surfaces, without and with the blur behind them.
			Solid = 0.04,
			Blurred = 0.2,
			Blur = true,
			--- "Light", "Medium" or "Heavy".
			BlurStrength = "Heavy",
			--- Multiplies the blurred background. White leaves it alone.
			BlurTint = "#FFFFFF",
			--- Transparency and size of the shadow.
			Shadow = 0.6,
			ShadowSize = 28,
			--- How much a dialog darkens and softens the game behind it.
			Backdrop = 0.5,
			SceneBlur = 14,
			--- How much of the accent is mixed into the background of what is selected.
			Selected = 0.28,
		},
		--- Multiplies the speed and bounce of every animation.
		Motion = { Speed = 1, Bounce = 1 },
	},
}
