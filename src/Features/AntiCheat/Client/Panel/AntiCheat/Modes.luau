--!strict
--- How far a check goes, in words. The names are those that ;acmode takes.

local Modes = {}

export type Mode = { Label: string, About: string }

local MODES: { [string]: Mode } = {
	off = { Label = "Off", About = "It looks at nothing." },
	watch = { Label = "Only watch", About = "It notes what it sees, and nobody gets points for it." },
	notice = { Label = "Tell staff", About = "It gives points, and staff are told when there are enough." },
	correct = {
		Label = "Undo it",
		About = "It gives points, tells staff and undoes what happened, such as by putting somebody back.",
	},
	kick = { Label = "Kick", About = "It does all of that, and its points count towards a kick." },
}

--- A mode that is new to the interface is called what the server calls it.
function Modes.Describe(id: string): Mode
	return MODES[id] or { Label = id, About = "" }
end

return Modes
