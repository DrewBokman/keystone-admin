--!strict
--- What the parts of the anti-cheat tell each other.

--- Kinds of signs. Each has its own cap, so that no single one is enough for a kick.
export type Family =
	"Movement"
	| "Hits"
	| "Tools"
	| "Traffic"
	| "Decoys"
	| "Developer"
	| "Liveness"
	| "Client"
	| "Console"

--- How far a check may go. Each mode includes those before it, see Config.AntiCheat.
export type Mode = "off" | "watch" | "notice" | "correct" | "kick"

--- A key of Checks.All.
export type CheckId = string

export type Check = {
	--- Shown to staff.
	Name: string,
	Family: Family,
	--- Points for one incident of strength 1.
	Weight: number,
	--- Whether it acts right away, instead of learning first what is normal in the place.
	ArmedFromStart: boolean,
	--- Used when Config.AntiCheat.Checks doesn't say otherwise.
	Mode: Mode,
	--- The strictest mode it may ever have.
	MaxMode: Mode,
	--- The strictest mode until Checks.LiveTested says that it has been tried in Roblox. Nil when the check
	--- doesn't depend on such a test.
	UntilTested: Mode?,
	--- What happened, in Keystone's words. Each %d is one of the incident's Numbers, in order.
	Explain: string,
}

export type Incident = {
	Player: Player,
	Check: CheckId,
	--- From 0.25 to 2, where 1 is a clear case.
	Strength: number,
	--- For the check's Explain. Measured by the server, and never text from a client.
	Numbers: { number },
	--- When it began, by os.clock.
	At: number,
	--- How far over normal it was, for checks whose places can have a normal of their own. For Speed it is the
	--- measured speed divided by the server's WalkSpeed: 1.5 for 24 studs per second where 16 is set.
	Band: number?,
	--- Instead of the check's Weight, for the few whose incidents differ: Report and Blocked.
	Points: number?,
	--- The name that a developer gave a Report, from a server script. Shown instead of Explain.
	Label: string?,
}

--- What somebody may do while it lasts. Fields that are left out stay as strict as for everyone.
export type Limits = {
	--- Studs per second, over ground.
	Speed: number?,
	--- Studs above the last support.
	Rise: number?,
	--- May stay in the air.
	FreeAir: boolean?,
	--- Seconds that somebody may stay in the air or go up in it before they have to stand on something for half as long, for
	--- what holds them up only for a while, such as a jetpack. Keystone's own only.
	Hover: number?,
	--- Studs per second at which they may go up at most. As high as Rise or FreeAir says if left out. Keystone's own only.
	Climb: number?,
	--- May go through walls.
	Walls: boolean?,
	--- May do all of this. Speed then still holds when it is given.
	Any: boolean?,
}

--- Shown to a kicked player and saved with the kick. K-10 is the score, K-11 a decoy, K-12 a client that stopped
--- answering.
export type Code = "K-10" | "K-11" | "K-12"

--- Where a check stands in this place, for staff.
export type CheckStatus = {
	Check: CheckId,
	--- The mode it has now, with every limit applied.
	Mode: Mode,
	Armed: boolean,
	--- Players it has learned from, and how many it needs.
	Teachers: number,
	TeachersNeeded: number,
	--- Incidents in this server in the last 24 hours, counted or not.
	Incidents: number,
	Suspended: boolean,
	--- Why it can't act, when that isn't because it is still learning.
	Reason: string?,
	--- What only the owner can answer, such as whether a speed belongs to the game.
	Question: string?,
}

--- One line of the setup report. The Id says what it is about, whatever the words are: "learning", or "question" and
--- "suspended" with the ID of the check after a space. Missing for what nothing else shows.
export type Finding = { Kind: "ok" | "note" | "problem", Text: string, Id: string? }

--- One of the scripts on a player's device that answer for it: 1 is Link, 2 Body, 3 Engine and 4 Face. They are in
--- src/Fragments.
export type Slot = number

--- "unstarted" when nothing answered for 10 minutes after joining, and "quiet" when nothing does while the player isn't
--- active, such as on a phone in the background.
export type BeatStatus =
	"off"
	| "starting"
	| "unstarted"
	| "healthy"
	| "quiet"
	| "degraded"
	| "suspicious"
	| "silent"
	| "panic"

export type BeatState = {
	--- "off" when nothing runs on the player's device.
	Status: BeatStatus,
	--- What each script did last, in Keystone's words.
	Slots: { [Slot]: string },
	--- What else staff should know, or nil.
	Note: string?,
}

return {}
