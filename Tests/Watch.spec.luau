--[[
	What staff use to watch players: track, esp, inspect, trace, hitboxes and xray, with a real
	server and client. Preview/scenarios/watch.luau has pictures of it.
]]

local Harness = require("./Harness")
local Instances = require("./Harness/Instances")

local CFrame, Vector3 = Harness.types.CFrame, Harness.types.Vector3
local test = Harness.test

local OWNER, HELPER, BOB, CLEO = 1, 4, 30, 31

local function expect(actual, expected, what: string)
	assert(actual == expected, `{what} is {tostring(actual)}, not {tostring(expected)}`)
end

local function create(world, className, properties)
	local instance = Instances.new(world, className).proxy
	for name, value in properties do
		if name ~= "Parent" then
			instance[name] = value
		end
	end
	instance.Parent = properties.Parent or world.game.Workspace
	return instance
end

--- Helga, a helper with a running client who looks at Bob and Cleo from 30 studs away, on a floor
--- whose top is at 0. Characters stand with their root part at 3.
local function start(options)
	options = options or {}
	options.configure = function(config)
		config.Limits.CommandBurst = 1000
		if options.showInvisible then
			config.Moderation.HideInvisibleStaff = false
		end
		for _, role in config.Roles do
			if role.Id == "helper" then
				role.Members.Users = { HELPER }
			end
		end
	end
	options.creatorId = OWNER
	local world = Harness.new(options)
	create(world, "Part", {
		Name = "Floor",
		Anchored = true,
		Size = Vector3.new(2000, 2, 2000),
		Position = Vector3.new(0, -1, 0),
	})
	if options.streaming then
		Instances.record(world.game.Workspace).props.StreamingEnabled = true
	end
	world:bootServer()
	local helga = world:addPlayer({ Name = "Helga", UserId = HELPER })
	local bob = world:addPlayer({ Name = "Bob", UserId = BOB, DisplayName = "Bobby" })
	local cleo = world:addPlayer({ Name = "Cleo", UserId = CLEO })
	local client = world:bootClient(helga)
	world:run(1)
	helga.Character:PivotTo(CFrame.new(0, 3, 0))
	bob.Character:PivotTo(CFrame.new(0, 3, -30))
	cleo.Character:PivotTo(CFrame.new(10, 3, -40))
	client:run(function()
		world.game.Workspace.CurrentCamera.CFrame = CFrame.new(0, 6, 12)
	end)
	return world, helga, client, bob, cleo
end

local function run(world, player, text)
	local response = world:invokeRemote(player, world.game.ReplicatedStorage.Keystone.Request, "run", text)
	local result = response.Results[#response.Results]
	world:run(0.6)
	return result.Ok, result.Message
end

local function succeed(world, player, text, expected)
	local ok, message = run(world, player, text)
	assert(ok, `"{text}" failed: {message}`)
	if expected then
		expect(message, expected, `the answer to "{text}"`)
	end
end

local function refuse(world, player, text, fragment)
	local ok, message = run(world, player, text)
	assert(not ok and string.find(message, fragment, 1, true), `"{text}" answered "{message}"`)
end

local function query(world, player, name, params)
	return world:invokeRemote(
		player,
		world.game.ReplicatedStorage.Keystone.Request,
		"query",
		{ Name = name, Params = params or {} }
	)
end

local function respawn(world, player)
	world:await(function()
		player:LoadCharacterAsync()
	end)
	world:run(0.5)
end

--- How often each player was sent something for an effect while it runs.
local function countSent(world)
	local counts = {}
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.arguments[1] == "effectData" then
			counts[entry.player] = (counts[entry.player] or 0) + 1
		end
	end
	return counts
end

--- What is marked on a client's screen, by the name in the label, plus counts of the pieces.
local function readMarks(world, client)
	return client:run(function()
		local gui = client:gui():FindFirstChild("KeystoneMarks")
		if not gui then
			return nil
		end
		local marks = { Labels = {}, Boxes = 0, Lines = 0, Outlines = {} }
		for _, child in gui:GetChildren() do
			if not child.Visible then
				continue
			elseif child.Name == "Label" then
				marks.Labels[child.Title:FindFirstChild("Name").Text] = {
					Range = child.Title.Range.Text,
					Detail = child.Detail.Visible and child.Detail.Text or "",
					Note = child.Note.Visible and child.Note.Text or "",
					Health = child.Health.Visible and child.Health.Frame.Size.X.Scale or nil,
					Points = not child.Title.Dot.Visible,
					From = child.AbsolutePosition,
					To = child.AbsolutePosition + child.AbsoluteSize,
				}
			elseif child.Name == "Box" then
				marks.Boxes += 1
			elseif child.Name == "Line" then
				marks.Lines += 1
			end
		end
		for _, highlight in world.game.Workspace.KeystoneMarks:GetChildren() do
			marks.Outlines[highlight.Adornee] = true
		end
		return marks
	end)
end

local function namesOf(marks)
	local names = {}
	for name in marks.Labels do
		table.insert(names, name)
	end
	table.sort(names)
	return table.concat(names, " ")
end

------------------------------------------------------------------------------------------ track and esp

test("track marks players through respawns until they leave", function()
	local world, helga, client, bob = start()
	succeed(world, helga, "track bob", "Tracking Bobby. Use untrack to stop.")
	local marks = readMarks(world, client)
	expect(namesOf(marks), "Bobby", "who is marked")
	expect(marks.Labels.Bobby.Range, "30 studs", "the distance")
	expect(marks.Labels.Bobby.Detail, "@Bob", "the second line")
	expect(marks.Boxes + marks.Lines, 0, "boxes and lines")
	assert(marks.Outlines[bob.Character], "Bob has no outline")

	respawn(world, bob)
	assert(readMarks(world, client).Outlines[bob.Character], "Bob has no outline after a respawn")
	world:removePlayer(bob)
	world:run(0.5)
	expect(namesOf(readMarks(world, client)), "", "who is marked after leaving")
	succeed(world, helga, "untrack")
	expect(readMarks(world, client), nil, "the layer afterwards")
	expect(world.game.Workspace:FindFirstChild("KeystoneMarks"), nil, "the folder afterwards")
	refuse(world, helga, "untrack", "You aren't tracking anyone")
	refuse(world, helga, "track me", "You can't track yourself")
	world:assertNoErrors()
end)

test("track points at people out of view", function()
	local world, helga, client, bob, cleo = start()
	bob.Character:PivotTo(CFrame.new(-500, 3, -10))
	cleo.Character:PivotTo(CFrame.new(20, 3, 100))
	succeed(world, helga, "track all")
	local marks = readMarks(world, client)
	local size = client.side.viewport
	local left, behind = marks.Labels.Bobby, marks.Labels.Cleo
	assert(left.Points and left.From.X < 20, "Bob's label should be at the left edge")
	assert(behind.Points, "Cleo is behind and should be pointed at")
	-- Positions start below the top bar.
	assert(behind.To.Y > size.Y - 58 - 40, "what is behind should be at the bottom")

	succeed(world, helga, "untrack")
	succeed(world, helga, "esp all")
	expect(namesOf(readMarks(world, client)), "", "whom esp shows out of view")
	world:assertNoErrors()
end)

test("esp has four styles", function()
	local world, helga, client, bob = start()
	bob.Character.Humanoid.Health = 25
	local sword = create(world, "Tool", { Name = "Sword" })
	sword.Parent = bob.Character

	succeed(world, helga, "esp", "ESP is on for Bobby and Cleo, and whoever joins. Use unesp to stop.")
	local marks = readMarks(world, client)
	expect(namesOf(marks), "Bobby Cleo", "who is shown")
	expect(marks.Labels.Bobby.Detail, "@Bob  Sword", "the second line")
	expect(marks.Labels.Bobby.Health, 0.25, "the health")
	expect(marks.Boxes, 2, "boxes")
	expect(marks.Lines, 2, "lines")
	assert(marks.Outlines[bob.Character])

	succeed(world, helga, "esp bob box")
	marks = readMarks(world, client)
	expect(namesOf(marks), "Bobby", "who has a box")
	expect(marks.Boxes, 1, "boxes")
	expect(marks.Lines, 0, "lines")
	expect(next(marks.Outlines), nil, "outlines")

	succeed(world, helga, "esp bob outline")
	marks = readMarks(world, client)
	expect(marks.Boxes, 0, "boxes with outlines")
	assert(marks.Outlines[bob.Character])

	succeed(world, helga, "esp bob names")
	marks = readMarks(world, client)
	expect(marks.Labels.Bobby.Health, nil, "the health with names only")
	expect(marks.Boxes, 0, "boxes with names only")
	expect(next(marks.Outlines), nil, "outlines with names only")
	refuse(world, helga, "esp bob rainbow", "needs to be one of")
	world:assertNoErrors()
end)

test("esp for everyone goes on with people who join, and for some people doesn't", function()
	local world, helga, client = start()
	succeed(world, helga, "esp all names")
	local dan = world:addPlayer({ Name = "Dan", UserId = 40 })
	dan.Character:PivotTo(CFrame.new(-10, 3, -30))
	world:run(1)
	expect(namesOf(readMarks(world, client)), "Bobby Cleo Dan", "who is shown")
	world:removePlayer(dan)
	world:run(0.5)
	expect(namesOf(readMarks(world, client)), "Bobby Cleo", "who is shown after Dan left")

	succeed(world, helga, "esp bob,cleo names")
	dan = world:addPlayer({ Name = "Dan", UserId = 40 })
	dan.Character:PivotTo(CFrame.new(-10, 3, -30))
	world:run(1)
	expect(namesOf(readMarks(world, client)), "Bobby Cleo", "who is shown of those that were named")
	world:assertNoErrors()
end)

test("esp and track share labels and end on their own", function()
	local world, helga, client, bob = start()
	succeed(world, helga, "track bob")
	succeed(world, helga, "esp all box")
	local gui = client:gui().KeystoneMarks
	local labels = 0
	for _, child in gui:GetChildren() do
		labels += if child.Name == "Label" then 1 else 0
	end
	expect(labels, 2, "labels for two people")
	succeed(world, helga, "unesp")
	local marks = readMarks(world, client)
	expect(namesOf(marks), "Bobby", "who is still tracked")
	expect(marks.Boxes, 0, "boxes that are left")
	assert(marks.Outlines[bob.Character], "tracking should go on")
	succeed(world, helga, "untrack")
	expect(readMarks(world, client), nil, "the layer afterwards")
	world:assertNoErrors()
end)

test("labels don't cover each other in a crowd", function()
	local world, helga, client = start({ maxPlayers = 60 })
	for index = 1, 36 do
		local player = world:addPlayer({ Name = `Guest{index}`, UserId = 100 + index })
		player.Character:PivotTo(CFrame.new(index % 6 * 2, 3, -40 - index // 6 * 2))
	end
	succeed(world, helga, "esp")
	world:run(2)
	local shown = {}
	local hidden = 0
	for name, label in readMarks(world, client).Labels do
		hidden += tonumber(string.match(label.Range, "%+(%d+)$") or "0")
		for other, box in shown do
			local apart = label.From.X >= box.To.X
				or box.From.X >= label.To.X
				or label.From.Y >= box.To.Y
				or box.From.Y >= label.To.Y
			assert(apart, `the labels of {name} and {other} overlap`)
		end
		shown[name] = label
	end
	local count = 0
	for _ in shown do
		count += 1
	end
	assert(count >= 5 and hidden > 0, `{count} labels and {hidden} hidden`)
	expect(count + hidden, 38, "everyone, shown or counted")
	expect(readMarks(world, client).Boxes, 38, "boxes")
	expect(readMarks(world, client).Lines, 10, "lines, for the nearest only")
	world:assertNoErrors()
end)

test("with streaming, only the viewer hears where far away people roughly are", function()
	local world, helga, client, bob, cleo = start({ streaming = true })
	world:bootClient(cleo)
	bob.Character:PivotTo(CFrame.new(0.4, 3.3, -400.2))
	-- What it looks like when a character isn't streamed in.
	client:set(bob, "Character", nil)
	succeed(world, helga, "esp bob")
	local marks = readMarks(world, client)
	expect(marks.Labels.Bobby.Range, "~400 studs", "the distance")
	expect(next(marks.Outlines), nil, "outlines of what isn't there")
	local counts = countSent(world)
	assert(counts.Helga >= 1 and counts.Helga <= 2, `sent {counts.Helga} times in under a second`)
	expect(counts.Cleo, nil, "what Cleo got")
	for _, entry in world.traffic do
		if entry.arguments[1] == "effectData" then
			local sent = entry.arguments[2].Data
			expect(#sent, 1, "how many positions were sent")
			expect(sent[1].Position, Vector3.new(0, 3, -400), "the position")
		end
	end

	succeed(world, helga, "unesp")
	local after = countSent(world).Helga
	world:run(5)
	expect(countSent(world).Helga, after, "what is sent afterwards")
	world:assertNoErrors()
end)

test("without streaming no positions are sent", function()
	local world, helga = start()
	succeed(world, helga, "esp")
	world:run(3)
	expect(next(countSent(world)), nil, "who was sent something")
end)

-------------------------------------------------------------------------------------- who gets to see it

test("nobody else can tell that they are watched", function()
	local world, helga, _, bob = start({ streaming = true })
	world:bootClient(bob)
	for _, line in { "track bob", "esp", "inspect bob", "trace bob", "hitboxes", "xray" } do
		succeed(world, helga, line)
	end
	for _, player in { helga, bob } do
		for name in player:GetAttributes() do
			assert(not string.find(name, "^Keystone_"), `{player.Name} has the attribute {name}`)
		end
	end
	for _, entry in world.traffic do
		if entry.direction == "client" and entry.player == "Bob" then
			local kind = entry.arguments[1]
			assert(kind ~= "effect" and kind ~= "effectData", `Bob was sent "{kind}"`)
		end
	end
	world:assertNoErrors()
end)

test("people without the permission get nothing", function()
	local world, _, _, bob = start()
	for _, line in { "track cleo", "esp", "inspect cleo", "trace cleo", "hitboxes", "xray" } do
		refuse(world, bob, line, "There is no command")
	end
	local answer = query(world, bob, "inspect", { UserId = CLEO })
	assert(not answer.Ok and answer.Data == nil, "Bob got an answer")
end)

test("losing the role ends everything", function()
	local world, helga, client, bob = start({ streaming = true })
	local owner = world:addPlayer({ Name = "Olga", UserId = OWNER })
	world:run(1)
	succeed(world, owner, "setrole cleo helper")
	local cleo = world.game.Players.Cleo
	local other = world:bootClient(cleo)
	world:run(1)
	local wall = create(world, "Part", { Name = "Wall", Anchored = true, Position = Vector3.new(50, 5, 0) })
	for _, line in { "track bob", "esp", "inspect bob", "trace bob", "hitboxes", "xray" } do
		succeed(world, cleo, line)
		succeed(world, helga, line)
	end
	succeed(world, owner, "removerole cleo")
	world:run(0.5)
	other:run(function()
		for _, name in { "KeystoneMarks", "KeystoneInspect", "KeystoneTrace" } do
			expect(other:gui():FindFirstChild(name), nil, name)
		end
		expect(wall.LocalTransparencyModifier, 0, "how see-through the wall is")
	end)
	local answer = query(world, cleo, "inspect")
	assert(not answer.Ok, "Cleo still gets answers")
	local before = countSent(world).Cleo
	world:run(3)
	expect(countSent(world).Cleo, before, "what Cleo is still sent")
	-- Helga had the same going and keeps it.
	assert(readMarks(world, client).Labels.Bobby, "Helga lost her marks")
	assert(bob)
	world:assertNoErrors()
end)

test("a viewer who leaves takes everything along", function()
	local world, helga, _, bob = start({ streaming = true })
	for _, line in { "track bob", "esp", "inspect bob", "trace bob", "hitboxes", "xray" } do
		succeed(world, helga, line)
	end
	local paths = world:require(world.game.ServerScriptService.Keystone.Features.Watch.Server.Paths)
	assert(paths.IsRecording(bob), "Bob should be recorded")
	world:removePlayer(helga)
	world:run(0.5)
	assert(not paths.IsRecording(bob), "Bob is still recorded")
	local before = #world.traffic
	world:run(5)
	expect(#world.traffic, before, "messages afterwards")
	world:assertNoErrors()
end)

--------------------------------------------------------------------------------------------- inspect

local function readCard(client)
	return client:run(function()
		local gui = client:gui():FindFirstChild("KeystoneInspect")
		if not gui then
			return nil
		end
		local rows = {}
		for _, row in gui.Card.Body.Content:GetChildren() do
			local value = row:FindFirstChild("Value")
			if value then
				rows[row.Name] = value.Text
			end
		end
		return rows
	end)
end

test("inspect shows what the server measures", function()
	local world, helga, client, bob = start()
	local owner = world:addPlayer({ Name = "Olga", UserId = OWNER })
	world:run(0.5)
	succeed(world, owner, "speed bob 32 && god bob && warn bob Loud")
	succeed(world, helga, "inspect bob", "Inspecting Bobby. Use uninspect to stop.")
	-- Ten studs per second, ten studs up.
	for step = 1, 30 do
		bob.Character:PivotTo(CFrame.new(step, 13, -30))
		world:run(0.1)
	end
	local rows = readCard(client)
	local speed = tonumber(string.match(rows.Speed, "^[%d%.]+"))
	assert(speed > 8 and speed < 12, `the speed is {rows.Speed}`)
	expect(rows["Over ground"], "10 studs", "the height")
	expect(rows["Walk speed"], "32", "the walk speed")
	expect(rows.Health, "Unlimited", "the health")
	expect(rows.Warnings, "1", "the warnings")
	expect(rows.Tool, "None", "the tool")
	assert(string.find(rows.Effects, "God", 1, true), `the effects are {rows.Effects}`)

	respawn(world, bob)
	bob.Character.Humanoid.Health = 0
	world:run(1)
	expect(readCard(client).Health, "No living character", "the health of someone dead")

	-- The cross runs the command, so the server knows.
	client:click(client:gui().KeystoneInspect.Card.Body.Content.Header.Close)
	world:run(1)
	expect(readCard(client), nil, "the card afterwards")
	refuse(world, helga, "uninspect", "You aren't inspecting anyone")
	expect(next(query(world, helga, "inspect").Data), nil, "the answer afterwards")
	world:assertNoErrors()
end)

test("inspect asks at most a few times per second and ends with the target", function()
	local world, helga, client, bob = start()
	succeed(world, helga, "inspect bob")
	local before = #world.traffic
	world:run(5)
	local asked = #world.traffic - before
	assert(asked >= 6 and asked <= 11, `asked {asked} times in 5 seconds`)
	world:removePlayer(bob)
	world:run(0.5)
	expect(readCard(client), nil, "the card after Bob left")
	local last = world.traffic[#world.traffic]
	assert(last, "Helga should be told")
	refuse(world, helga, "uninspect", "You aren't inspecting anyone")
	world:assertNoErrors()
end)

----------------------------------------------------------------------------------------------- trace

--- Lines of the path on a client, counted by colour token.
local function readPath(world, client)
	return client:run(function()
		local lines = world.game.Workspace:FindFirstChild("KeystoneTrace")
		if not lines then
			return nil
		end
		local theme = client:require(world.game.ReplicatedStorage.Keystone.Client.Theme)
		local counts = {}
		for _, line in Instances.record(lines).lines or {} do
			for _, name in { "Success", "SyntaxPlayer", "Warning", "Danger" } do
				if theme.color(name):get() == line.color then
					counts[name] = (counts[name] or 0) + 1
				end
			end
		end
		return counts
	end)
end

--- Moves in even steps, one every tenth of a second.
local function walk(world, player, from, to, steps)
	for step = 1, steps do
		player.Character:PivotTo(CFrame.new(from:Lerp(to, step / steps)))
		world:run(0.1)
	end
end

test("trace tells walking, flying, speeding and passing walls apart", function()
	local world, helga, client, bob = start()
	succeed(world, helga, "trace bob", "Tracing Bobby. Use untrace to stop.")
	local a = Vector3.new(0, 3, -30)
	walk(world, bob, a, a + Vector3.new(15, 0, 0), 10)
	world:run(1)
	local path = readPath(world, client)
	assert((path.Success or 0) >= 8, `{path.Success} pieces on the ground`)
	expect(path.SyntaxPlayer or path.Warning or path.Danger, nil, "anything else")

	bob.Character:PivotTo(CFrame.new(15, 12, -30))
	walk(world, bob, Vector3.new(15, 12, -30), Vector3.new(30, 12, -30), 10)
	world:run(1)
	assert(readPath(world, client).SyntaxPlayer >= 8, "flying should show")

	bob.Character:PivotTo(CFrame.new(200, 3, -30))
	world:run(1)
	expect(readPath(world, client).Warning, 1, "teleports")

	create(world, "Part", {
		Name = "Wall",
		Anchored = true,
		Size = Vector3.new(1, 20, 20),
		Position = Vector3.new(205, 10, -30),
	})
	walk(world, bob, Vector3.new(200, 3, -30), Vector3.new(210, 3, -30), 8)
	world:run(1)
	expect(readPath(world, client).Danger, 1, "walls passed")

	-- A new character doesn't get there from where the last one was.
	respawn(world, bob)
	world:run(1)
	path = readPath(world, client)
	expect(path.Warning, 1, "teleports after a respawn")
	expect(path.Danger, 1, "walls passed after a respawn")
	succeed(world, helga, "untrace")
	expect(readPath(world, client), nil, "the path afterwards")
	expect(client:gui():FindFirstChild("KeystoneTrace"), nil, "the card afterwards")
	world:assertNoErrors()
end)

test("trace forgets old pieces and stops recording", function()
	local world, helga, client, bob = start()
	local owner = world:addPlayer({ Name = "Olga", UserId = OWNER })
	world:run(0.5)
	local paths = world:require(world.game.ServerScriptService.Keystone.Features.Watch.Server.Paths)
	succeed(world, helga, "trace bob 5")
	succeed(world, owner, "trace bob 60")
	walk(world, bob, Vector3.new(0, 3, -30), Vector3.new(10, 3, -30), 10)
	world:run(1)
	assert((readPath(world, client).Success or 0) > 5, "there should be a path")
	world:run(6)
	expect(next(readPath(world, client)), nil, "what is left after its time")

	succeed(world, helga, "untrace")
	assert(paths.IsRecording(bob), "Olga still follows Bob")
	succeed(world, owner, "untrace")
	assert(not paths.IsRecording(bob), "nobody follows Bob any more")

	succeed(world, helga, "trace bob")
	succeed(world, helga, "trace cleo")
	assert(not paths.IsRecording(bob), "Helga follows Cleo now")
	world:removePlayer(world.game.Players.Cleo)
	world:run(0.5)
	expect(readPath(world, client), nil, "the path after Cleo left")
	refuse(world, helga, "trace bob 4", "can't be lower than 5")
	refuse(world, helga, "trace bob 121", "can't be higher than 120")
	world:assertNoErrors()
end)

-------------------------------------------------------------------------------------------- hitboxes

--- Boxes by body part, for one character.
local function readBoxes(world, client, character)
	return client:run(function()
		local folder = world.game.Workspace:FindFirstChild("KeystoneHitboxes")
		if not folder then
			return nil
		end
		local boxes = {}
		for _, box in folder:GetChildren() do
			if box.Visible and box.Adornee and box.Adornee.Parent == character then
				boxes[box.Adornee.Name] = box
			end
		end
		return boxes
	end)
end

test("hitboxes show real sizes and point out enlarged parts", function()
	local world, helga, client, bob, cleo = start()
	succeed(world, helga, "hitboxes")
	world:run(1)
	local boxes = readBoxes(world, client, bob.Character)
	assert(boxes.Head and boxes.HumanoidRootPart and boxes.LeftFoot, "every part should have a box")
	expect(boxes.Head.Size, bob.Character.Head.Size, "the size of the head")
	expect(namesOf(readMarks(world, client)), "", "who is pointed out")

	bob.Character.HumanoidRootPart.Size = Vector3.new(12, 12, 12)
	world:run(2)
	local marks = readMarks(world, client)
	expect(namesOf(marks), "Bobby", "who is pointed out")
	expect(marks.Labels.Bobby.Note, "HumanoidRootPart 12 x 12 x 12", "the note")

	-- Only on this device, as an experience's own client script could do.
	client:set(cleo.Character.Head, "Size", Vector3.new(5, 5, 5))
	world:run(1)
	marks = readMarks(world, client)
	expect(marks.Labels.Cleo.Note, "Head 5 x 5 x 5, server 1.2 x 1.2 x 1.2", "the note about Cleo")

	respawn(world, bob)
	world:run(2)
	expect(readMarks(world, client).Labels.Bobby, nil, "the label after a respawn")
	assert(readBoxes(world, client, bob.Character).Head, "the new character should have boxes")
	succeed(world, helga, "unhitboxes")
	expect(world.game.Workspace:FindFirstChild("KeystoneHitboxes"), nil, "the boxes afterwards")
	expect(readMarks(world, client), nil, "the labels afterwards")
	world:assertNoErrors()
end)

test("a scaled character isn't enlarged, and boxes stop far away", function()
	local world, helga, client, bob = start()
	local owner = world:addPlayer({ Name = "Olga", UserId = OWNER })
	world:run(0.5)
	succeed(world, owner, "size bob 3")
	succeed(world, helga, "hitboxes bob")
	world:run(1)
	expect(namesOf(readMarks(world, client)), "", "who is pointed out")
	bob.Character:PivotTo(CFrame.new(0, 3, -900))
	world:run(1)
	expect(next(readBoxes(world, client, bob.Character)), nil, "boxes far away")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------------ xray

test("xray fades the map for one person and puts everything back", function()
	local world, helga, client, bob = start()
	local model = create(world, "Model", { Name = "House" })
	local wall = create(world, "Part", { Name = "Wall", Transparency = 0.25, Parent = model })
	local poster = create(world, "Decal", { Name = "Poster", Parent = wall })
	local special = create(world, "Part", { Name = "Special" })
	client:set(special, "LocalTransparencyModifier", 0.5)
	local function modifier(instance)
		return client:run(function()
			return math.round(instance.LocalTransparencyModifier * 100) / 100
		end)
	end

	succeed(world, helga, "xray", "You can see through the map. Use unxray to stop.")
	expect(modifier(wall), 0.7, "the wall")
	expect(modifier(poster), 0.7, "the poster")
	expect(modifier(special), 0.7, "the special part")
	expect(modifier(bob.Character.Head), 0, "Bob's head")
	expect(modifier(helga.Character.Head), 0, "Helga's own head")
	expect(wall.LocalTransparencyModifier, 0, "the wall for others")
	expect(wall.Transparency, 0.25, "the wall's own transparency")

	-- Streamed in or built later.
	local late = create(world, "Part", { Name = "Late", Parent = model })
	world:run(0.2)
	expect(modifier(late), 0.7, "a part added later")
	respawn(world, bob)
	expect(modifier(bob.Character.Head), 0, "the head of a new character")

	succeed(world, helga, "xray 0.9")
	expect(modifier(wall), 0.9, "the wall after changing it")
	-- The experience changes one itself meanwhile.
	client:set(late, "LocalTransparencyModifier", 0.3)
	succeed(world, helga, "unxray")
	expect(modifier(wall), 0, "the wall afterwards")
	expect(modifier(poster), 0, "the poster afterwards")
	expect(modifier(special), 0.5, "the special part afterwards")
	expect(modifier(late), 0.3, "what the experience changed")

	local after = create(world, "Part", { Name = "After" })
	world:run(0.2)
	expect(modifier(after), 0, "a part added afterwards")
	refuse(world, helga, "unxray", "Xray isn't on")
	refuse(world, helga, "xray 0", "can't be lower than 0.1")
	world:assertNoErrors()
end)

test("xray lets go of parts that are removed, and of bodies that arrive piece by piece", function()
	local world, helga, client = start()
	succeed(world, helga, "xray")
	local part = create(world, "Part", { Name = "Moving" })
	local npc = create(world, "Model", { Name = "Shopkeeper" })
	local body = create(world, "Part", { Name = "Body", Parent = npc })
	world:run(0.2)
	local function modifier(instance)
		return client:run(function()
			return instance.LocalTransparencyModifier
		end)
	end
	assert(modifier(part) > 0 and modifier(body) > 0)
	create(world, "Humanoid", { Parent = npc })
	world:run(0.2)
	expect(modifier(body), 0, "the body once it is one")
	part.Parent = world.game.ReplicatedStorage
	world:run(0.2)
	expect(modifier(part), 0, "a part that was taken away")
	world:assertNoErrors()
end)

------------------------------------------------------------------------------------------- placement

test("labels move up, turn around at the top and are counted when there is no room", function()
	local world, _, client = start()
	local placement = client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Overlay.Placement)
	local area = { Left = 0, Top = 0, Right = 500, Bottom = 500 }
	local function at(x, y, atEdge)
		return { X = x, Y = y, Width = 100, Height = 20, AtEdge = atEdge }
	end
	local places = placement.solve({ at(200, 300), at(210, 305), at(400, 300) }, area, {})
	expect(places[1].Y, 300, "the first")
	expect(places[2].Y, 278, "the second")
	expect(places[3].Y, 300, "one that is not in the way")

	places = placement.solve({ at(200, 20), at(200, 20), at(-50, 900) }, area, {})
	expect(places[2].Y, 42, "one below, where the screen ends above")
	expect(places[3].X, 50, "the left edge")
	expect(places[3].Y, 500, "the bottom edge")

	local crowd = {}
	for index = 1, 12 do
		crowd[index] = at(200, 400)
	end
	places = placement.solve(crowd, area, {})
	local shown, more = 0, 0
	for _, place in places do
		shown += if place.Hidden then 0 else 1
		more += place.More
	end
	assert(shown < 12 and shown > 3, `{shown} are shown`)
	expect(shown + more, 12, "everyone")

	local card = { Left = 0, Top = 100, Right = 150, Bottom = 450 }
	places = placement.solve({ at(50, 200, true), at(100, 200) }, area, { card })
	expect(places[1].Y, 98, "a pointer next to a card")
	expect(places[2].Y, 200, "a label of someone behind a card")
end)

test("a crowd of labels finds places in time, wherever it stands", function()
	local world, _, client = start()
	local placement = client:require(world.game.ReplicatedStorage.Keystone.Client.Effects.Overlay.Placement)
	local area = { Left = 8, Top = 8, Right = 1272, Bottom = 712 }
	local random = world:env().Random.new(1)
	local reads = 0
	for _ = 1, 40 do
		local items = {}
		for index = 1, 40 do
			-- Sizes and places that rounding is hard on, most of them at the top of the screen.
			local item = {
				Y = random:NextNumber(0, 60),
				Height = random:NextNumber(20, 40),
				Width = random:NextNumber(60, 120),
				AtEdge = index % 2 == 0,
			}
			items[index] = setmetatable({}, {
				__index = function(_, key)
					reads += 1
					assert(reads < 2e6, "it goes on forever")
					return if key == "X" then 640 + index else item[key]
				end,
			})
		end
		reads = 0
		local places = placement.solve(items, area, {})
		for index, place in places do
			for other = 1, index - 1 do
				local covers = not place.Hidden
					and not places[other].Hidden
					and place.Y - items[index].Height < places[other].Y
					and places[other].Y - items[other].Height < place.Y
				assert(not covers, "two labels cover each other")
			end
		end
	end
	world:assertNoErrors()
end)

---------------------------------------------------------------------------------------- invisible staff

--- Helga with Olga, who owns the experience and stands 20 studs in front of her.
local function startWithOwner(options)
	local world, helga, client, bob, cleo = start(options)
	local olga = world:addPlayer({ Name = "Olga", UserId = OWNER })
	world:run(1)
	olga.Character:PivotTo(CFrame.new(-10, 3, -20))
	world:run(0.5)
	return world, helga, client, olga, bob, cleo
end

test("staff who turn invisible disappear from the marks of lower ranks, and come back", function()
	local world, helga, client, olga = startWithOwner({ streaming = true })
	for _, line in { "esp", "track all", "hitboxes" } do
		succeed(world, helga, line)
	end
	expect(namesOf(readMarks(world, client)), "Bobby Cleo Olga", "who is shown at first")
	assert(readBoxes(world, client, olga.Character).Head, "Olga should have boxes at first")

	succeed(world, olga, "invisible")
	expect(namesOf(readMarks(world, client)), "Bobby Cleo", "who is shown while Olga is invisible")
	expect(next(readBoxes(world, client, olga.Character)), nil, "the boxes of Olga")
	-- Not in what is sent either.
	local from = #world.traffic
	world:run(3)
	for index = from + 1, #world.traffic do
		local entry = world.traffic[index]
		if entry.player == "Helga" and entry.arguments[1] == "effectData" then
			for _, item in entry.arguments[2].Data do
				assert(type(item) ~= "table" or item.UserId ~= OWNER, "Helga was sent where Olga is")
			end
		end
	end
	respawn(world, olga)
	expect(namesOf(readMarks(world, client)), "Bobby Cleo", "who is shown after Olga respawned")

	succeed(world, olga, "visible")
	expect(namesOf(readMarks(world, client)), "Bobby Cleo Olga", "who is shown at the end")
	world:assertNoErrors()
end)

test("nothing leads lower ranks to invisible staff", function()
	local world, helga, client, olga = startWithOwner()
	succeed(world, helga, "inspect olga")
	succeed(world, helga, "trace olga")
	succeed(world, helga, "view olga")
	succeed(world, olga, "invisible")
	expect(client:gui():FindFirstChild("KeystoneInspect"), nil, "the card")
	expect(client:gui():FindFirstChild("KeystoneTrace"), nil, "the path")
	assert(not query(world, helga, "inspect").Data.Body, "Helga still gets answers")
	refuse(world, helga, "unview", "You aren't viewing anyone.")

	refuse(world, helga, "inspect olga", "You can't inspect Olga right now.")
	refuse(world, helga, "trace olga", "You can't trace Olga right now.")
	refuse(world, helga, "view olga", "You can't view Olga right now.")
	refuse(world, helga, "goto olga", "Nobody can be taken to Olga right now.")
	succeed(world, helga, "esp", "ESP is on for Bobby and Cleo, and whoever joins. Use unesp to stop.")
	succeed(world, helga, "esp olga")
	expect(namesOf(readMarks(world, client) or { Labels = {} }), "", "who is shown when Olga is named")
	world:assertNoErrors()
end)

test("no selector and no coordinates tell lower ranks where invisible staff are", function()
	local world, helga, _, olga, bob, cleo = startWithOwner()
	succeed(world, olga, "setrole helga moderator")
	bob.Character:PivotTo(CFrame.new(500, 3, 0))
	olga.Character:PivotTo(CFrame.new(520, 3, 0))
	helga.Character:PivotTo(CFrame.new(540, 3, 0))
	cleo.Character:PivotTo(CFrame.new(900, 3, 0))
	--- Who somebody is shown by a selector.
	local function found(player, selector)
		local before = #world.traffic
		local ok, message = run(world, player, `whois {selector}`)
		for index = before + 1, #world.traffic do
			local entry = world.traffic[index]
			if entry.player == player.Name and entry.arguments[1] == "listing" then
				return entry.arguments[2].Title
			end
		end
		assert(not ok, "nothing was shown")
		return message
	end
	expect(found(bob, "nearest"), "Olga", "who is nearest at first")
	succeed(world, helga, "coords olga", "Olga is at 520 3 0.")

	succeed(world, olga, "invisible")
	expect(found(bob, "nearest"), "Helga", "who is nearest")
	expect(found(bob, "radius:30"), 'Nobody matches "radius:30".', "who is close by")
	expect(found(bob, "radius:50"), "Helga", "who is a little further away")
	expect(found(helga, "nearest"), "Bobby", "who is nearest to staff with a lower role")
	refuse(world, helga, "coords olga", "You can't see where Olga is right now.")
	refuse(world, helga, "coords nearest,-bob", "Nobody matches")
	-- Not by the reason either, for commands that act on people.
	refuse(world, helga, "kick radius:30", 'Nobody matches "radius:30".')
	olga.Character:PivotTo(CFrame.new(5000, 3, 0))
	expect(found(bob, "farthest"), "Cleo", "who is farthest away")

	-- Themselves, and whoever is above them, still find them.
	succeed(world, olga, "coords", "You are at 5000 3 0.")
	succeed(world, olga, "invisible helga")
	succeed(world, olga, "coords helga", "Helga is at 540 3 0.")
	expect(found(olga, "radius:4470,-cleo"), "Helga", "who the owner finds")
	world:assertNoErrors()
end)

test("invisible people are still found by the same and higher ranks", function()
	local world, helga, client, olga, _, cleo = startWithOwner()
	succeed(world, olga, "setrole cleo helper")
	succeed(world, olga, "invisible bob")
	succeed(world, olga, "invisible cleo")
	world:bootClient(olga)
	succeed(world, helga, "esp")
	expect(namesOf(readMarks(world, client)), "Bobby Cleo Olga", "who Helga sees")
	succeed(world, helga, "inspect cleo")
	succeed(world, olga, "goto cleo")

	-- A higher role hides Cleo at once.
	succeed(world, olga, "setrole cleo moderator")
	expect(namesOf(readMarks(world, client)), "Bobby Olga", "who Helga sees after the promotion")
	expect(client:gui():FindFirstChild("KeystoneInspect"), nil, "the card about Cleo")
	assert(cleo)
	world:assertNoErrors()
end)

test("Config can let everyone find invisible staff", function()
	local world, helga, client, olga = startWithOwner({ showInvisible = true })
	succeed(world, olga, "invisible")
	succeed(world, helga, "esp")
	expect(namesOf(readMarks(world, client)), "Bobby Cleo Olga", "who is shown")
	succeed(world, helga, "inspect olga")
	succeed(world, helga, "view olga")
	succeed(world, helga, "goto olga")
	world:assertNoErrors()
end)

Harness.finish()
