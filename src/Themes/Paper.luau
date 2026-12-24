--!strict
--- A light theme. Shares everything but its colours and lighting with Graphite.

return {
	Name = "Paper",
	Extends = "Graphite",
	Tokens = {
		Colors = {
			Base = "#F6F7F7",
			Raised = "#FFFFFF",
			Hover = "#E7EAEB",
			Pressed = "#DADFE1",
			Line = "#D0D6D9",
			Text = "#1A1F22",
			Secondary = "#4A545B",
			Faint = "#8A949B",
			Accent = "#0C7269",
			Primary = "#1F2528",
			OnPrimary = "#FFFFFF",
			OnDanger = "#FFFFFF",
			Success = "#1F7A41",
			Warning = "#8F5B00",
			Danger = "#B4382E",
			Role = "#4A545B",
			Backdrop = "#23292D",
			Shadow = "#1A1F22",
			SyntaxPlayer = "#1F56A8",
			SyntaxSelector = "#6B3FB0",
			SyntaxValue = "#8A4B00",
			SyntaxText = "#1A1F22",
			SyntaxInvalid = "#B4382E",
			SyntaxGhost = "#6B757C",
			Series1 = "#257DE0",
			Series2 = "#D9591A",
			Series3 = "#009A7C",
			Series4 = "#B87E00",
			Series5 = "#D94F86",
			Series6 = "#6A4CE2",
		},
		Surface = {
			-- Light surfaces need less of a shadow, and look dirty when too much shows through.
			Solid = 0.03,
			Blurred = 0.16,
			Shadow = 0.78,
			Backdrop = 0.35,
			Selected = 0.14,
		},
	},
}
