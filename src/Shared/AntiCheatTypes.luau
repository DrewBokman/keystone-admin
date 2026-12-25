--!strict
--[[
	What the server sends to staff about the anti-cheat. Plain data only, and only for people with a permission.

	All texts are finished sentences or parts of them, made by the server. The interface shows them as they are.
	How each query is asked for stands in Server/Commands/AntiCheat.luau.
]]

local Types = require(script.Parent.Types)

--- A kind of signs, for labels and the length of bars.
export type Family = { Id: string, Name: string, Cap: number }

--- "good" is as it should be, "busy" is under way, "warning" needs somebody and "off" does nothing.
export type Tone = "good" | "busy" | "warning" | "off"

export type Check = {
	Id: string,
	Name: string,
	--- What it looks for.
	About: string,
	Family: string,
	Mode: string,
	--- What it would be without a change in game.
	DefaultMode: string,
	--- The modes that it may be given now, from harmless to strict.
	Modes: { string },
	--- Whether its mode or state was changed in game.
	IsChanged: boolean,
	Tone: Tone,
	--- Where it stands, in a few words.
	State: string,
	--- More about that, or nil.
	Detail: string?,
	--- From 0 to 1 while it learns, else nil.
	Progress: number?,
	--- In this server in the last 24 hours.
	Incidents: number,
	IsSuspended: boolean,
	--- Unix time, missing when it isn't suspended or stays so until somebody looks.
	SuspendedUntil: number?,
	--- Something only the owner can answer, with ;acanswer and one of the two Answers.
	Question: string?,
	--- With a question: those in this server about whom it found something, by name.
	Players: { string }?,
}

--- One line of the setup report. The Id is there when something else in the overview is about the same: "learning", or
--- "question" and "suspended" with the ID of the check after a space.
export type Finding = { Kind: string, Text: string, Id: string? }

export type Overview = {
	--- False when Config turns it all off. Everything else is empty then.
	IsOn: boolean,
	CanConfigure: boolean,
	--- Whether this person is told about what is found, or nil when they may not be.
	Alerts: boolean?,
	--- Sorted by family, then by name.
	Checks: { Check },
	Families: { Family },
	--- How many checks stand where.
	Acting: number,
	Learning: number,
	Questions: number,
	Suspended: number,
	--- In this server in the last 24 hours.
	IncidentsToday: number,
	NoticesToday: number,
	RemovedToday: number,
	--- The scripts on players' devices. Nil when Config turns them off.
	Devices: Devices?,
	--- Worth knowing about how the whole is set up.
	Notes: { string },
	--- Problems first. Nil for those who may not configure it, and while the first report is being made.
	Setup: { Finding }?,
}

--- How many players' devices answer.
export type Devices = {
	--- False when ;acmode client turned it off in this place.
	IsOn: boolean,
	--- Whether the reader may turn it on and off.
	CanSwitch: boolean,
	--- Devices that are asked, those that answer, and those that just began.
	Total: number,
	Answering: number,
	Starting: number,
	--- In a sentence: "12 of 14 devices answer. 1 hasn't started yet."
	Text: string,
}

--- What is known about one player's device.
export type Device = {
	Tone: "good" | "neutral" | "warning",
	--- In a sentence or two.
	Text: string,
	--- What each of the scripts there does.
	Scripts: { { Name: string, Text: string } },
}

export type Trend = "up" | "steady" | "down"

--- Somebody in the list.
export type Person = {
	UserId: number,
	Name: string,
	DisplayName: string,
	IsHere: boolean,
	--- Points, as whole numbers.
	Total: number,
	--- By the Id of the family, without those that have none.
	Families: { [string]: number },
	Trend: Trend,
	--- The total over the last minutes, oldest first, one for every HistoryStep seconds. Can be empty.
	History: { number },
	--- Incidents in the last 10 minutes, also those that didn't count.
	Seen: number,
	--- What was found last, and when in Unix time.
	Latest: string?,
	LatestAt: number?,
	--- From 0 to 1: how near they are to a notice, and to being removed. The second is nil when no score can lead
	--- to that here.
	Notice: number,
	Removal: number?,
	--- How often they were put back, and held.
	Back: number,
	Held: number,
	--- Unix time until which they were allowed everything with ;allow.
	AllowedUntil: number?,
	--- Whether the reader may clear or allow them.
	CanManage: boolean,
}

export type People = {
	IsOn: boolean,
	--- The highest score first.
	People: { Person },
	--- How many more have something, but too little to be listed.
	Others: number,
	Families: { Family },
	NoticeAt: number,
	--- Points for a kick, or nil when a score can't lead to one here.
	KickAt: number?,
	HistoryStep: number,
}

--- One line of a person's timeline, for one incident or several that followed each other.
export type Event = {
	Id: number,
	Check: string,
	Name: string,
	Family: string,
	--- Unix time of the first and the last.
	From: number,
	Until: number,
	Times: number,
	--- What happened, in words, and its numbers where there are any. The clearest one of several.
	Text: string,
	Measured: number?,
	Possible: number?,
	--- What the numbers are in, such as "studs/s".
	Unit: string?,
	--- What the second number is: what is "possible", or what is "allowed" by a rule of the game.
	Limit: string?,
	--- How sure the clearest one is, from 0 to 1.
	Sure: number,
	--- Seconds in which what is left of the points halves.
	HalfLife: number,
	--- Whether somebody cleared it. Then nothing is left of it.
	IsCleared: boolean,
	--- What it gave, and what is left of that, with one decimal.
	Points: number,
	Left: number,
	--- Whether it counted, and in a few words why not.
	Counted: boolean,
	Why: string?,
	--- "back" when they were put back, "held", "refused" or "undone". Nil when nothing was done.
	Outcome: string?,
}

--- How far it is to something that happens at a number of points.
export type Distance = {
	Points: number,
	Needed: number,
	--- From 0 to 1.
	Share: number,
	--- What is missing, in words. Empty when nothing is.
	Missing: { string },
	--- Whether it can happen here at all.
	IsPossible: boolean,
}

export type Replay = {
	Id: number,
	--- Unix time.
	At: number,
	--- "found", "report" or "asked".
	Why: string,
	--- What was found, or why there is one.
	Text: string,
	--- How often something was found.
	Findings: number,
	--- For one from another server: the name of the place when it is another one, and whether that server still runs.
	Elsewhere: { Place: string?, IsRunning: boolean }?,
}

export type Details = {
	IsOn: boolean,
	--- Who it is about, also when nothing is known about them.
	UserId: number,
	--- A sentence to show instead of everything else, or nil.
	Problem: string?,
	Person: Person?,
	Families: { Family },
	HistoryStep: number,
	--- What happened last first, at most 20.
	Timeline: { Event },
	ToNotice: Distance?,
	--- Its Points are only those that count for a kick.
	ToRemoval: Distance?,
	--- When staff were told about them last, in Unix time.
	ToldAt: number?,
	--- Who cleared their points last, and when.
	Cleared: { By: string, At: number }?,
	--- Points of checks that are suspended or off, which do nothing.
	Frozen: number,
	--- What they may do right now and why, and what was found harmless.
	Allowed: { string },
	--- Why nothing is looked at for them, or nil.
	Exempt: string?,
	--- The last time the anti-cheat removed them, if that was within 30 days. Date in Unix time.
	LastRemoval: { Code: string, At: number }?,
	--- What is known about their device, or nil while nothing is asked there.
	Device: Device?,
	--- What can be played back, newest first. Nil for those who may not.
	Replays: { Replay }?,
}

--- The "anticheat" message, for those who follow one of these. Each is all of what its query returns, so it takes
--- the place of what was shown before. Those that didn't change are missing.
export type Update = { Overview: Overview?, People: People?, Details: Details? }

--- A toast about a player, with buttons that lead to them and to what is known about them. IsUrgent keeps it on the
--- screen until somebody does something about it.
export type Notice = Types.Toast & { UserId: number, IsUrgent: boolean }

return {}
