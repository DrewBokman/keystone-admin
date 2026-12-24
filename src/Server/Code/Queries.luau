--!strict
--- What the page about code shows.

local Keystone = script.Parent.Parent.Parent
local Players = game:GetService("Players")
local Queries = require(Keystone.Server.Queries)
local Rights = require(script.Parent.Rights)
local Runs = require(script.Parent.Runs)
local Scripts = require(script.Parent.Scripts)
local Settings = require(Keystone.Server.Settings)
local Store = require(Keystone.Server.Store)
local Syntax = require(script.Parent.Syntax)

--- Names of people who saved a script, by user ID. False while one can't be looked up.
local names: { [number]: string | false } = {}

local function describeRun(run: Runs.Run): any
	return {
		Id = run.Id,
		Script = run.Script,
		-- The first line that has something on it.
		Title = run.Script or string.sub(string.match(run.Source, "%S[^\n]*") or "", 1, 80),
		Where = run.Where,
		Target = run.TargetName,
		TargetId = if run.Target then run.Target.UserId else nil,
		By = run.Starter.Name,
		ById = run.Starter.UserId,
		At = run.At,
		EndedAt = run.EndedAt,
		State = run.State,
		Reason = run.Reason,
		IsStopping = run.StopAsked ~= nil and not run.Over,
		Steps = run.Steps,
		Limits = run.Limits,
		Over = run.Over,
	}
end

--- Fills in names that aren't known yet. Yields.
local function findNames(ids: { number })
	for _, id in ids do
		if names[id] == nil and id > 0 then
			local player = Players:GetPlayerByUserId(id)
			if player then
				names[id] = player.Name
			else
				names[id] = false
				local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, id)
				names[id] = if ok then name else nil
			end
		end
	end
end

--[[
	Query "code": what is running and what the player may do.

	Returns:
		Runs       newest first, see describeRun. The last ended ones are included.
		Hidden     how many more are running that this player may not see
		Defaults   limits of new runs
		Maximum    what Config.luau doesn't let anyone go above. 0 is no maximum.
		MaxLength  characters of code
		Server, Clients, Write   whether they may run code there, and change saved scripts
		IsPersistent             whether saved scripts outlive this server
]]
Queries.Define("code", {
	Permission = Rights.SEE,
	Read = function(player)
		local runs, hidden = Runs.GetFor(player)
		local list = {}
		for index, run in runs do
			list[index] = describeRun(run)
		end
		return {
			Runs = list,
			Hidden = hidden,
			Defaults = Runs.GetDefaults(),
			Maximum = Settings.CodeExecution.Maximum,
			MaxLength = Settings.CodeExecution.MaxCodeLength,
			Server = Rights.MayRun(player, "server"),
			Clients = Rights.MayRun(player, "client"),
			Write = Rights.MayWrite(player),
			IsPersistent = Store.IsPersistent(),
		}
	end,
})

--- Query "coderun": one run with its code and output. Params: Id. Returns Run, or nothing in it when it is
--- gone.
Queries.Define("coderun", {
	Permission = Rights.SEE,
	Read = function(player, params)
		local run = if type(params.Id) == "number" then Runs.Find(params.Id) else nil
		if not run or not Runs.MaySee(player, run) then
			return {}
		end
		local described = describeRun(run)
		described.Source = run.Source
		described.Lines = run.Lines
		described.Omitted = run.Omitted
		return { Run = described }
	end,
})

--[[
	Query "codescripts": the saved scripts, sorted by name and without their code.

	Returns IsLoaded, and Scripts with Name, Description, Where, Limits (nil for the defaults), By,
	ByName, At, Revision and Length each. Empty for someone who may not run any code.
]]
Queries.Define("codescripts", {
	Permission = Rights.SEE,
	Read = function(player)
		if not Rights.MayRead(player) then
			return { IsLoaded = true, Scripts = {} }
		end
		local all = Scripts.GetAll()
		local ids = {}
		for _, entry in all do
			table.insert(ids, entry.By)
		end
		findNames(ids)
		local list = {}
		for index, entry in all do
			list[index] = {
				Name = entry.Name,
				Description = entry.Description,
				Where = entry.Where,
				Limits = entry.Limits,
				By = entry.By,
				ByName = if entry.By > 0 then names[entry.By] or `User {entry.By}` else "Someone",
				At = entry.At,
				Revision = entry.Revision,
				Length = #entry.Source,
			}
		end
		return { IsLoaded = Scripts.IsLoaded(), Scripts = list }
	end,
})

--- Query "codescript": the code of a saved script. Params: Name. Returns Script with Name, Source and
--- Revision, or nothing in it when it doesn't exist.
Queries.Define("codescript", {
	Permission = Rights.SEE,
	Read = function(player, params)
		if type(params.Name) ~= "string" or #params.Name > Scripts.MAX_NAME or not Rights.MayRead(player) then
			return {}
		end
		for _, entry in Scripts.GetAll() do
			if string.lower(entry.Name) == string.lower(params.Name) then
				return { Script = { Name = entry.Name, Source = entry.Source, Revision = entry.Revision } }
			end
		end
		return {}
	end,
})

--- Query "codecheck": the first mistake in some code. Params: Source. Returns Mistake with Line and Message,
--- Throttled when it was asked too soon after the last time, or nothing when it is fine.
Queries.Define("codecheck", {
	Permission = Rights.SEE,
	Read = function(player, params)
		if type(params.Source) ~= "string" or not Rights.MayRead(player) then
			return {}
		end
		return { Mistake = Syntax.Check(player, params.Source) }
	end,
})

return {}
