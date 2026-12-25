--!strict
--[[
	What commands can change and Undo can put back, such as the effects of a player, the light or the lock of the server.

	Whatever has something like that describes it here once, next to where it is kept:

		States.Define("Lock", {
			Of = "server",
			Noun = "the lock of the server",
			Read = function()
				return { Lock = lock }
			end,
			Put = function(_, _, before)
				lock = before
				return true
			end,
		})

	A command that changes it only names it: Undo = { "Lock" }. It is read before the command runs and after, and only
	what is different then is remembered.
]]

--- Several things that belong together, by their name. Each is put back by itself, so that somebody else's change of one
--- doesn't keep the others. What isn't there is nil.
export type Values = { [any]: any }

export type Options = {
	--- Whose it is, which decides what the functions get as their key: a Player who is here, the ID of a user, that of
	--- the user who runs the command, or 0 for the whole server.
	Of: "player" | "user" | "self" | "server",
	--- What it is now, or nil while that isn't known. May not yield, and may not return a table that is changed later.
	Read: (key: any) -> Values?,
	--- Puts one of them back to what it was. Returns whether that worked, why not, and the value that stands for the old
	--- one from now on if that had to be made anew. Why not is one of those in Answer, or a sentence. A sentence when it
	--- worked is what there is to know about it. May yield, but only before it changes anything. Rights are checked by Undo.
	Put: (key: any, part: any, before: any, after: any, by: Player) -> (boolean, string?, any?),
	--- Whether two values are the same. They are when they are equal, unless this says otherwise.
	Same: ((first: any, second: any) -> boolean)?,
	--- What it is called when somebody else has changed it since, such as "the lock of the server". Only for what isn't of
	--- a player.
	Noun: string?,
	--- Those with a lower number are put back first. 0 if left out.
	Order: number?,
	--- For what also changes by itself, such as health. Then Put finds out what is left to do.
	Loose: boolean?,
	--- A command that has to be allowed as well, when undoing does the same as that one.
	Needs: string?,
	--- Called once after several were put back together, to tell devices of all of them at once.
	Flush: (() -> ())?,
	--- Called with a value that was kept for undoing and that nobody can get back any more.
	Drop: ((value: any) -> ())?,
}

export type State = Options & { Name: string }

local States = {}

local byName: { [string]: State } = {}

function States.Define(name: string, options: Options)
	assert(not byName[name], `The state "{name}" already exists`)
	local state = table.clone(options) :: any
	state.Name = name
	byName[name] = state
end

function States.Find(name: string): State?
	return byName[name]
end

--[[
	Defines a show that commands start for everyone, such as a tornado, under the name that its own module gives it. Undoing
	ends it. Get returns something that stands for the one that is on now, or nil, and stop ends it at once.

	What a show does to people is up to the state "Body", which watches for as long as this one lasts.
]]
function States.DefineShow(name: string, get: () -> any, stop: () -> any)
	States.Define(name, {
		Of = "server",
		Noun = "the show",
		-- Or it would throw people again who were just put back.
		Order = -10,
		Read = function()
			return { [name] = get() }
		end,
		Put = function(_, _, before)
			if before ~= nil then
				return false, "A show that was ended can't go on."
			end
			stop()
			return true
		end,
	})
end

return States
