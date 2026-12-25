--[[
	Types shared by the server and the client.

	Everything in a `Catalog*` type crosses the network, so those hold plain data only.
]]

--- One word of command input. Positions are byte offsets into the original text, inclusive.
export type Token = {
	Raw: string,
	--- The word with quotes and escapes resolved.
	Value: string,
	Start: number,
	Finish: number,
	Quoted: boolean,
	--- False while a quoted word is still missing its closing quote.
	Closed: boolean,
}

--- One command invocation inside a (possibly chained) line of input.
export type Segment = {
	Start: number,
	Finish: number,
	Tokens: { Token },
}

--- Which players an argument may resolve to.
--- "manage": only the caller and people ranked below them. "any": everyone.
export type TargetScope = "manage" | "any"

export type ArgSpec = {
	Name: string,
	--- A type registered in Server/Arguments.luau, e.g. "players", "number", "text".
	Type: string,
	Description: string?,
	Optional: boolean?,
	--- Used when the argument is left out. Parsed exactly like typed input, so it is written as text.
	Default: string?,
	--- Allowed values for the "option" type, and words that a "player" can be instead of a person.
	Options: { string }?,
	--- Other ways to write an option, in lower case, and which one is meant. For the "option" type.
	Also: { [string]: string }?,
	--- What an option is, in a few words that are shown next to it.
	Words: { [string]: string }?,
	Min: number?,
	Max: number?,
	--- For numbers: a sentence for whoever types something else or too much, such as where another value goes.
	Advice: string?,
	MaxLength: number?,
	--- Only for player arguments. Defaults to "manage".
	Scope: TargetScope?,
	--- What a text consists of when it is several with | between them, see Shared/Pieces. The first one is needed.
	Pieces: { ArgSpec }?,
	--- How many there have to be as soon as there is more than the first.
	LeastPieces: number?,
}

export type CatalogCommand = {
	Name: string,
	Aliases: { string },
	Category: string,
	Description: string,
	Args: { ArgSpec },
	--- The interface asks for confirmation before sending these.
	Dangerous: boolean,
	--- The same, but only when a selector such as "all" says who it is for.
	AsksForGroups: boolean,
	--- Names of the commands that it runs, if it was made out of others.
	Runs: { string }?,
}

export type CatalogRole = {
	Id: string,
	Name: string,
	Level: number,
	--- Hex colour, e.g. "#5EC2B7".
	Color: string,
}

--- What a client is told about itself when it connects or its role changes.
export type Catalog = {
	Role: CatalogRole,
	Roles: { CatalogRole },
	Commands: { CatalogCommand },
	--- Panel pages this player may open, keyed by query name.
	Queries: { [string]: boolean },
	--- Whether this player may change the settings of the experience. Missing when not.
	CanConfigure: boolean?,
	--- Whether there is a button for reporting players. Missing when not.
	CanReport: boolean?,
	--- Values that only the server knows, used by autocomplete. Keyed by argument type.
	Lists: { [string]: { string } },
	Interface: InterfaceSettings,
}

export type InterfaceSettings = {
	Prefix: string,
	CommandBarKey: string,
	PanelKey: string,
	--- The key that starts and stops flight, for those with a role.
	FlightKey: string?,
	--- Whether Ctrl+Z undoes the last command, for those with a role.
	UndoShortcut: boolean?,
	--- File name of the theme: the player's own choice or the experience's.
	Theme: string,
	--- How the player wants capes shown, "smooth" or "simple", or nil if they never chose.
	CapeStyle: string?,
	--- Hex colour that replaces the theme's accent.
	Accent: string?,
	--- Whether windows may blur what is behind them, and dialogs the whole scene.
	Blur: boolean,
	SceneBlur: boolean,
	MaxInputLength: number,
	--- For code, on top of the command it belongs to. Nil when nobody can run any.
	MaxCodeLength: number?,
	Sounds: SoundSettings,
	Shake: ShakeSettings,
}

export type ShakeSettings = {
	--- What the player chose, or "normal", and the most that the experience allows.
	Level: string,
	Most: string,
	--- How much of it this player gets, from 0 to 1. 0 turns it off.
	Scale: number,
}

export type SoundSettings = {
	--- How loud everything is for this player, from 0 to 1. 0 turns sounds off.
	Volume: number,
	--- What the player chose, or "full".
	Level: string,
	--- IDs of the experience's own sounds, by their name in SoundList. 0 is for none.
	Replace: { [string]: number },
}

export type MessageKind = "success" | "error" | "info" | "warning"

export type CommandResult = {
	Command: string?,
	Ok: boolean,
	Message: string?,
	--- IDs of the code that it started.
	Runs: { number }?,
	--- What "undo" takes behind a # to put back what the whole line did. Nil when nothing can be put back.
	Undo: number?,
}

--- Payloads the server sends through the Push remote, by kind.
export type Toast = {
	Kind: MessageKind,
	Title: string?,
	Text: string,
	Duration: number?,
	--- As in CommandResult, for commands that were typed in chat.
	Undo: number?,
}
--- Containers of modules that are on their way to this player, and those that are taken away again. See Server/Delivery.
export type PartsUpdate = { Names: { string }?, Drop: { string }? }
export type Announcement = {
	Title: string,
	Text: string,
	From: string?,
	Duration: number,
	--- The name of what is heard with it, "Announcement" if left out.
	Sound: string?,
}
--- What sounds from now on, from Server/Services/Sounds: where, and on whom it ends early, which comes first.
export type SoundUpdate = {
	Name: string,
	Places: { Vector3 | Player },
	Ends: { Player },
	--- When it was sent, on the clock of Workspace:GetServerTimeNow().
	At: number,
}
--- What shakes the camera of whoever is near, from Server/Services/ScreenShake.
export type ShakeUpdate = {
	Name: string,
	Places: { Vector3 },
	--- When it was sent, on the clock of Workspace:GetServerTimeNow().
	At: number,
}
--- Without Params the device has nothing to run for it and only has to know.
export type EffectUpdate = { Name: string, Enabled: boolean, Params: { [string]: any }? }
export type Listing = { Title: string, Rows: { { Label: string, Detail: string? } }, Empty: string? }
--- A poll as one player may see it. Counts are per option, for staff and once it is over.
export type PollUpdate = {
	Id: number,
	Question: string,
	Options: { string },
	From: string,
	--- When it ends, on the clock of Workspace:GetServerTimeNow().
	Ends: number,
	IsOver: boolean,
	--- Whether it has only just started.
	IsNew: boolean?,
	--- What this player voted for.
	Choice: number?,
	Counts: { number }?,
}
--- Opens the panel, on its first page when none is given. Report is the number of the one to show on the page of reports.
export type OpenRequest = { Page: string?, Tab: string?, Search: string?, Report: number? }

return {}
