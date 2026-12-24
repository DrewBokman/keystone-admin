--!nonstrict
-- Dex's settings. Read when needed, as they can change at any time.

return {
	Explorer = {
		Sorting = true,
		TeleportToOffset = Vector3.zero,
		ClickToSelect = false,
		AutoUpdateSearch = true,
		PartSelectionBox = true,
		GuiSelectionBox = true,
		CopyPathUseGetChildren = true,
	},
	Properties = {
		MaxConflictCheck = 50,
		ShowDeprecated = false,
		ShowHidden = false,
		NumberRounding = 3,
		ShowAttributes = false,
		MaxAttributes = 50,
	},
	-- What the script editor does by itself. See Shared/CodeEditor.
	ScriptEditor = {
		SuggestWhileTyping = true,
		InlineSuggestions = true,
		AutoEnd = true,
		AutoCloseBrackets = true,
		AutoCloseQuotes = true,
		IndentGuides = true,
	},
}
