--!strict
--[[
	What the server and the Settings page tell each other, with requests of the kind "settings". The server's side
	is Features/Settings/Server/Configure.luau. docs/ARCHITECTURE.md explains the levels.
]]

local OptionRules = require("./OptionRules")

--- "all", or a place ID as text.
export type Where = string

--- One value in a table, since that itself can be nil: the setting has none, such as no accent colour.
export type Box = { V: any }

--- What is saved for a setting at one level.
export type Cell = {
	V: any,
	--- Number of the change that wrote it.
	R: number,
	At: number,
	By: number,
	--- Why it has no effect. The next lower level counts then.
	Unused: string?,
}

--- Place counts before All, and that before Config. Cells that are Unused don't count.
export type Value = {
	Config: Box,
	--- False when Config.luau leaves it out, so that Config is what Keystone comes with.
	IsSet: boolean,
	All: Cell?,
	Place: Cell?,
	--- Something to know about it right now, such as that it does nothing with the other settings as they are.
	Hint: string?,
	--- Something other than these counts in this place, and why.
	Instead: { V: any, Text: string }?,
}

--- One setting, for the page. Server/Settings/Schema.luau has them all.
export type Option = {
	Path: string,
	Group: string,
	--- Heading within the group.
	Section: string?,
	Label: string,
	Explain: string,
	Rule: OptionRules.Rule,
	Default: any,
	--- The setting can have no value, and what that is called.
	None: string?,
	--- Of the buttons of a number.
	Step: number?,
	--- It can't be changed in the game, and why.
	Lock: string?,
	--- A switch that can only be turned off in the game, and why.
	OnlyOff: string?,
	--- When a change counts, as a sentence. Nil: at once, everywhere.
	When: string?,
	--- More words that find it.
	Keywords: string?,
	--- Text above it, for all that come after it under the same heading.
	Intro: string?,
}

export type Group = { Id: string, Label: string, Icon: string, Explain: string }

export type Role = {
	Id: string,
	--- The lowest level that has it.
	From: "config" | "all" | "place",
	--- The level it was deleted at. Its people don't have it any more.
	Gone: ("all" | "place")?,
	--- Everyone who has no other role has this one.
	IsDefault: boolean?,
	--- People who have it through ;setrole.
	Given: number,
	--- For the Seen of a change to Roles.<Id>.Exists, which isn't in Values. A role that isn't in the list has 0.
	Seen: Seen,
}

export type Command = {
	Name: string,
	Aliases: { string },
	Category: string,
	Description: string,
	Dangerous: boolean,
	--- Its own, without any changes.
	Permission: string,
	Cooldown: number,
}

--- What only changes when a command is added. Sent when the page doesn't have this Id.
export type Outline = {
	Id: number,
	Groups: { Group },
	Options: { Option },
	--- By field, such as "Level" or "Members.Users". The paths are Roles.<Id>.<field> and Commands.<name>.<field>.
	RoleFields: { [string]: Option },
	CommandFields: { [string]: Option },
	Commands: { Command },
	--- Permissions that aren't those of a command, in words.
	Permissions: { { Id: string, Text: string } },
}

export type PastItem = { Path: string, In: Where, Old: Box?, New: Box?, IsLong: boolean? }
export type Past = { Id: string, Rev: number, At: number, By: number, Items: { PastItem } }

export type Snapshot = {
	--- Which version of what is saved this is.
	Stamp: string,
	Outline: Outline?,
	Place: { Id: string, Name: string },
	--- ready    can be changed
	--- loading  what is saved isn't known yet
	--- safe     Config.InGameSettings.IgnoreSaved is on, so things can only be put back
	--- blocked  what is saved can't be changed by this server
	State: "ready" | "loading" | "safe" | "blocked",
	--- A sentence, for every State but "ready".
	Obstacle: string?,
	--- Sentences for the top of the page.
	Notes: { string },
	--- Every option, every field of every role, and the fields of commands that something changes.
	Values: { [string]: Value },
	Roles: { Role },
	--- Id of roles that are in use somewhere, also in other places and by people with ;setrole.
	RoleIds: { [string]: boolean },
	--- Saved, but nothing here knows it.
	Unused: { { Path: string, In: Where, Text: string } },
	--- Newest first.
	Past: { Past },
	--- How many values other places have of their own.
	Others: { [Where]: number },
	Size: { Used: number, Max: number },
}

--- R of both cells of a setting, 0 for none.
export type Seen = { All: number, Place: number }

export type Change = {
	Path: string,
	--- Only when the level is fixed, which it is for putting something back. Otherwise To decides.
	In: Where?,
	--- Removes what is saved there.
	Reset: boolean?,
	--- Nil without Reset: no value.
	Value: any,
	--- As it was when somebody began to change this.
	Seen: Seen,
}

export type Line = {
	--- danger  has to be confirmed
	Kind: "gain" | "lose" | "note" | "danger",
	--- The Id of a role that it is about.
	Role: string?,
	Text: string,
	--- Names of commands.
	Names: { string }?,
	--- How many more there are.
	More: number?,
}

export type Review = {
	Stamp: string,
	CanSave: boolean,
	Problems: { { Path: string?, Text: string } },
	Conflicts: { { Path: string, In: Where, Cell: Cell? } },
	Lines: { Line },
	Changes: {
		{
			Path: string,
			In: Where,
			Old: Box?,
			New: Box?,
			--- For what the server added.
			Why: string?,
			Note: string?,
			When: string?,
		}
	},
	--- Other places whose own value stays, and for what.
	Keeps: { { Place: Where, Paths: { string } } },
	NeedsConfirm: boolean,
}

--- How something is going, for its color.
export type Tone = "good" | "neutral" | "warning" | "bad"

--- What is known in this server about posting to Discord. Never says anything about the address.
export type Discord = {
	State: string,
	Tone: Tone,
	Title: string,
	Text: string,
	--- What to do first, one after another.
	Steps: { string }?,
	--- Something to know about how it is set up.
	Note: string?,
	--- Nothing but tests is posted from there.
	IsStudio: boolean,
	--- What came of the test that was asked for.
	Answer: string?,
}

export type Request = {
	Changes: { Change },
	To: "place" | "all",
	--- Places whose own values of the same settings go as well.
	Others: { Where }?,
}

return {}
