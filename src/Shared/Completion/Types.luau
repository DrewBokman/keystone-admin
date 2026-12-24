--!strict
--- Types of the completion modules. Shared/Autocomplete.luau exports the ones the interface uses.

local Types = require(script.Parent.Parent.Types)

--- Someone in the server. Role is a role ID from the catalog, nil while it isn't known.
export type Person = { UserId: number, Name: string, DisplayName: string, Team: string?, Role: string? }

--- A line that the player pinned. Runs says that nothing is missing in it.
export type Pin = { Line: string, Detail: string, Runs: boolean, Dangerous: boolean }

--- Who and what is in the server. Treat it as immutable: make a new table when anything in it
--- changes, because what is prepared from it is kept for as long as the table lives.
export type World = { Me: Person, People: { Person }, Teams: { { Name: string, Color: string? } } }

export type Request = {
	Text: string,
	--- TextBox.CursorPosition: the byte the caret is in front of. -1 stands for the end.
	Cursor: number,
	--- Immutable for the same reason as World.
	Catalog: Types.Catalog,
	World: World,
	--- How recently or often commands were used, by command name. Higher comes first.
	Usage: { [string]: number }?,
	--- Suggested before everything else while nothing is typed.
	Pins: { Pin }?,
}

export type SuggestionKind = "command" | "pin" | "player" | "selector" | "team" | "option" | "value" | "hint"

export type Suggestion = {
	Label: string,
	Detail: string?,
	--- A "hint" only explains what to type. Accepting it changes nothing.
	Kind: SuggestionKind,
	--- Replaces the bytes from ReplaceStart to ReplaceFinish. Quotes are already in place.
	Insert: string,
	ReplaceStart: number,
	ReplaceFinish: number,
	--- Byte positions in Label to emphasise. Whole characters, in order.
	Matches: { number },
	UserId: number?,
	--- Hex colour of the role, team or value.
	Color: string?,
	Dangerous: boolean?,
	--- Another part of the same word can follow, as after "role:", so no space is added.
	KeepOpen: boolean,
	--- Another argument can follow, so accepting this moves on to it.
	Continues: boolean,
	--- How many bytes of Insert the caret goes after, when it has to stay inside a longer word.
	Caret: number?,
	--- Heading for a run of suggestions. Only set while no command has been typed.
	Group: string?,
	--- A whole line that is ready to run, so choosing it can run it right away.
	Runs: boolean?,
}

export type SpanKind =
	"prefix"
	| "command"
	| "unknown"
	| "player"
	| "selector"
	| "value"
	| "text"
	| "chain"
	| "invalid"

export type Span = { Start: number, Finish: number, Kind: SpanKind }

--- What a command will do if it is run as typed.
export type Outcome = {
	Command: Types.CatalogCommand,
	--- Everyone the first player argument stands for, as far as the client can tell.
	People: { Person },
	--- The other arguments, worded for people. Includes defaults of those left out.
	Values: { { Name: string, Text: string } },
	--- Targets only the server can work out, such as "One random player". Adds to People.
	Vague: string?,
}

export type Completion = {
	--- Best first.
	Suggestions: { Suggestion },
	--- Drawn dim right after the text. Only given while the caret is at the end.
	Ghost: string?,
	--- Every byte of the text, in order and without gaps. Whitespace counts as "text", and so
	--- does a word that is still being typed and could become valid.
	Spans: { Span },
	--- The command around the caret, and which of its arguments the caret is in.
	Command: Types.CatalogCommand?,
	ArgIndex: number?,
	--- The pieces to list instead of the argument the caret is in, when it has some, and the one the caret is in.
	Pieces: { { Index: number, Spec: Types.ArgSpec } }?,
	PieceIndex: number?,
	--- The first thing that keeps the line from running. Nil when Ready.
	Problem: string?,
	Ready: boolean,
	Outcome: Outcome?,
}

--- What a completed or checked argument means. Used between the completion modules.
export type Check = {
	Problem: string?,
	--- The value worded for people.
	Text: string,
	--- For player arguments.
	People: { Person }?,
	Vague: string?,
	--- Nothing is wrong yet, there is only something missing.
	IsUnfinished: boolean?,
	--- Parts of the value to colour, as positions in it. The whole value is one part without this.
	Parts: { Span }?,
}

--- Where a suggestion is going to be used.
export type Place = {
	Word: Word,
	Catalog: Types.Catalog,
	World: World,
	--- Another argument can follow this one.
	Continues: boolean,
}

--- The word the caret is in, or an empty one between words.
export type Word = {
	--- Bytes of the line that belong to the word. Finish is Start - 1 when it is empty.
	Start: number,
	Finish: number,
	--- The word with quotes and escapes resolved, and how many of its bytes are before the caret.
	Value: string,
	Offset: number,
	Quoted: boolean,
	--- The closing quote is missing.
	Open: boolean,
	--- Position of the caret in the line.
	Caret: number,
}

return {}
