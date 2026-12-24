--!strict
--- What the page about code shows.

local Keystone = script.Parent.Parent.Parent
local Code = require(Keystone.Server.Code)
local CodeLimits = require(Keystone.Shared.CodeLimits)
local Cut = require(Keystone.Shared.Cut)
local Filter = require(Keystone.Server.Filter)
local Names = require(Keystone.Server.Names)
local Queries = require(Keystone.Server.Queries)
local Rights = require(script.Parent.Rights)
local Runs = require(script.Parent.Runs)
local Scripts = require(script.Parent.Scripts)
local Settings = require(Keystone.Server.Settings)
local Store = require(Keystone.Server.Store)
local Syntax = require(script.Parent.Syntax)

--- What a run is called in a list: its script, or its first line that isn't empty or a comment.
local function titleOf(run: Runs.Run): string
	if run.Script then
		return run.Script
	end
	local first: string? = nil
	for line in string.gmatch(run.Source, "[^\n]+") do
		local text = string.match(line, "%S.*")
		if text and string.sub(text, 1, 2) ~= "--" then
			return Cut(text, 80)
		end
		first = first or text
	end
	return Cut(first or "", 80)
end

local function describeRun(run: Runs.Run): any
	return {
		Id = run.Id,
		Script = run.Script,
		Title = titleOf(run),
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
	IsOn = Code.IsOn,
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
	IsOn = Code.IsOn,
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
	ByName, At, Revision and Length each. Only those that the player may read, see Rights.
]]
Queries.Define("codescripts", {
	Permission = Rights.SEE,
	IsOn = Code.IsOn,
	Read = function(player)
		local all = Scripts.GetAll(player)
		local ids: { number } = {}
		local descriptions: { string } = {}
		for _, entry in all do
			table.insert(ids, entry.By)
			if entry.Description ~= "" then
				table.insert(descriptions, entry.Description)
			end
		end
		local names = Names.Of(ids)
		local shown = Filter.Saved(player, descriptions)
		local list = {}
		for index, entry in all do
			list[index] = {
				Name = entry.Name,
				Description = if entry.Description == ""
					then ""
					else shown[entry.Description] or Filter.HIDDEN,
				Where = entry.Where,
				Limits = entry.Limits,
				By = entry.By,
				ByName = names[entry.By],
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
	IsOn = Code.IsOn,
	Read = function(player, params)
		if type(params.Name) ~= "string" or #params.Name > CodeLimits.MAX_NAME then
			return {}
		end
		for _, entry in Scripts.GetAll(player) do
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
	IsOn = Code.IsOn,
	Read = function(player, params)
		if type(params.Source) ~= "string" or not Rights.MayRunAny(player) then
			return {}
		end
		return { Mistake = Syntax.Check(player, params.Source) }
	end,
})

return {}
