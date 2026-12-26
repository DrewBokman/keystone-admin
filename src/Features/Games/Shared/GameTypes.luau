--!strict
--[[
	What the server and the devices of those who play agree on about games: hide and seek, tag, races and zombies.

	A device gets the whole View when it starts and Updates after that. It only shows what is in there. Who was tagged,
	found or passed a checkpoint is decided on the server alone.
]]

--- "ready" is before it counts: hiding, running away, or standing at the start line.
export type Phase = "ready" | "play" | "over"

--- One person on the scoreboard. A changed one is sent as a whole.
export type Row = {
	UserId: number,
	Name: string,
	--- One of GameTypes.Roles.
	Role: string,
	--- Seconds in tag and for the living, people found by a seeker or caught by a zombie, checkpoints passed in a race.
	Score: number,
	--- Server time since which the score goes up by one a second, if it does.
	Since: number?,
	--- 1 for whoever is ahead. Only races have it all along, the others get it at the end.
	Place: number?,
	--- Seconds that a race took, or that somebody stayed hidden or alive.
	Time: number?,
}

--- Something that somebody did best, for the end: "Longest alive", "Bob" and "2:14".
export type Honor = { Label: string, Name: string, Value: string }

export type Result = {
	Title: string,
	Detail: string,
	--- User IDs, the best one first. At most three.
	Winners: { number },
	Honors: { Honor }?,
}

export type View = {
	Id: number,
	--- "hideandseek", "tag", "race" or "zombies".
	Kind: string,
	Title: string,
	--- How it is played: "classic", "freeze" or "infection" for tag.
	Mode: string,
	Phase: Phase,
	--- Server times at which this phase began and ends.
	At: number,
	Ends: number,
	--- Where it is played, and studs around that. 0 is the whole map.
	Middle: Vector3,
	Radius: number,
	Rows: { Row },
	--- The checkpoints of a race, the first of which is the start line.
	Points: { Vector3 }?,
	Laps: number,
	Result: Result?,
}

--- Large words in the middle of the screen of one person.
export type Call = { Text: string, Detail: string?, Tone: "good" | "bad" | "plain" }

export type Update = {
	--- Fields of the View with new values. Nothing is ever taken away from it.
	Set: { [string]: any }?,
	Rows: { Row }?,
	--- User IDs of those who left.
	Gone: { number }?,
	Call: Call?,
	--- A short line for everybody, such as who tagged whom.
	Note: string?,
	--- Places near which somebody hides, for seekers.
	Hints: { Vector3 }?,
	--- How near the nearest zombie is to whoever gets this, from 0 for far away to 4 for about to be caught.
	Danger: number?,
}

--- What an invitation says.
export type Invitation = {
	Id: number,
	Title: string,
	About: string,
	From: string,
	--- Server time.
	Ends: number,
	Joined: number,
	--- How many have to join.
	Least: number,
	HasJoined: boolean,
	--- Whether this person may start it without waiting.
	CanStart: boolean,
	--- Whether the game is on already.
	IsLate: boolean,
}

local GameTypes = {}

--- Words for what somebody is, and the theme colour that stands for it.
GameTypes.Roles = {
	it = { Label = "It", Color = "Danger" },
	free = { Label = "Free", Color = "Success" },
	frozen = { Label = "Frozen", Color = "Series1" },
	infected = { Label = "Infected", Color = "Danger" },
	seeker = { Label = "Seeker", Color = "Danger" },
	hider = { Label = "Hiding", Color = "Success" },
	found = { Label = "Found", Color = "Faint" },
	racer = { Label = "Racing", Color = "Accent" },
	alive = { Label = "Alive", Color = "Success" },
	zombie = { Label = "Zombie", Color = "Danger" },
	finished = { Label = "Finished", Color = "Success" },
} :: { [string]: { Label: string, Color: string } }

--- Seconds that somebody can be outside before they are brought back.
GameTypes.OUTSIDE_SECONDS = 8
--- Studs around a checkpoint in which somebody passes it, to each side and up and down.
GameTypes.GATE, GameTypes.GATE_HEIGHT = 10, 14
--- Studs within which a seeker can find somebody with a click.
GameTypes.FIND_REACH = 16

--- The number of the checkpoint that comes after so many were passed, and how many there are to pass. One lap goes from the
--- first to the last. More are a circuit, which ends at the first.
function GameTypes.NextPoint(passed: number, points: number): number
	return (passed + 1) % points + 1
end

function GameTypes.CountPasses(points: number, laps: number): number
	return if laps > 1 then points * laps else points - 1
end

return GameTypes
