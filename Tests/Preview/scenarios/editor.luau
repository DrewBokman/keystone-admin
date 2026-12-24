--[[
	The code editor while someone writes: its caret, selection, suggestions and indent guides, on the Code page
	and in Dex, on a computer and on a phone, in a dark and in a light look.
]]
local Harness = require("../../Harness")
local session = require("../session")

local Enum, Vector2 = Harness.types.Enum, Harness.types.Vector2

local SOURCE = [[
-- Names every part that has none
local found = 0
for _, object in workspace:GetDescendants() do
    if object:IsA("BasePart") then
        if object.Name == "" then
            object.Name = `Part {found}`

            found += 1
        end
    end
end
print("Named", found, "日本 é")
]]

local function find(client, name, text)
	for _, object in client:gui():GetDescendants() do
		if object:IsA("GuiObject") and client:isVisible(object) then
			local isText = object:IsA("TextLabel") or object:IsA("TextButton")
			if (not name or object.Name == name) and (not text or (isText and object.Text == text)) then
				return object
			end
		end
	end
	return nil
end

local function start(harness, options)
	options.guessDefaults = true
	options.configure = function(config)
		config.CodeExecution.Enabled = true
		config.Interface.Theme = options.theme or config.Interface.Theme
	end
	local world, client, players = session(harness, options)
	local request = world:service("ReplicatedStorage"):WaitForChild("Keystone").Request
	local function run(line)
		world:run(1)
		local answer = world:invokeRemote(players.Builderman, request, "run", line)
		assert(answer.Results[#answer.Results].Ok, answer.Results[#answer.Results].Message)
	end
	return world, client, run
end

--- Writes in the editor that is open, and takes a picture of each thing it draws.
local function write(world, client, capture, prefix)
	local box = find(client, "CodeEditor"):FindFirstChild("Code", true)
	client:run(function()
		box.Text = SOURCE
		box:CaptureFocus()
	end)
	world:run(1)
	-- On the blank line in the innermost block
	client:placeCaret(box, string.find(SOURCE, "\n\n", 1, true) + 1)
	client:type(box, "            object:GetA")
	world:step()
	world:step()
	capture(client, `{prefix}suggestions`)
	client:tapKey(Enum.KeyCode.Tab)
	world:step()
	client:placeCaret(box, string.find(SOURCE, "object:IsA", 1, true), string.find(SOURCE, "}`", 1, true))
	world:run(0.1)
	capture(client, `{prefix}selection`)
end

--- Asks for suggestions in the editor before anything is written.
local function askInEmpty(world, client, capture)
	local box = find(client, "CodeEditor"):FindFirstChild("Code", true)
	client:run(function()
		box.Text = ""
		box:CaptureFocus()
	end)
	client:placeCaret(box, 1)
	client:pressKey(Enum.KeyCode.LeftControl)
	client:tapKey(Enum.KeyCode.Space)
	client:releaseKey(Enum.KeyCode.LeftControl)
	world:run(0.3)
	capture(client, "empty")
	client:tapKey(Enum.KeyCode.Escape)
	world:run(0.6)
end

local function page(name, options)
	return {
		name = name,
		viewport = options.viewport,
		platform = options.platform,
		run = function(harness, capture)
			local world, client, run = start(harness, options)
			run("scripts")
			world:run(2)
			if not find(client, "CodeEditor") then
				local new = find(client, "New code") or find(client, nil, "New code")
				client:click(new)
				world:run(1.5)
			end
			if not options.platform then
				askInEmpty(world, client, capture)
			end
			write(world, client, capture, "")
			client:run(function()
				find(client, "CodeEditor"):FindFirstChild("Code", true):ReleaseFocus()
			end)
			world:run(1)
			client:click(find(client, "Tools for the code"))
			world:run(1)
			capture(client, "tools")
			if not options.platform then
				client:click(find(client, nil, "Editor settings"):FindFirstAncestorWhichIsA("GuiButton"))
				world:run(1)
				local last = client:gui():FindFirstChild("DetailPane", true)
				for _, scroller in last:GetDescendants() do
					if
						scroller:IsA("ScrollingFrame")
						and scroller.Name == "Scroller"
						and client:isVisible(scroller)
					then
						scroller.CanvasPosition = Vector2.new(0, scroller.AbsoluteCanvasSize.Y)
					end
				end
				world:run(1)
				capture(client, "settings")
			end
		end,
	}
end

local function dex(name, options)
	return {
		name = name,
		viewport = options.viewport,
		platform = options.platform,
		run = function(harness, capture)
			local world, client, run = start(harness, options)
			run("savescript Greeting print('Hello')")
			run("dex")
			world:run(3)
			local function press(text)
				client:click(find(client, nil, text).AbsolutePosition + Vector2.new(4, 6))
				world:run(1)
			end
			if options.isLight then
				press("Dex")
				press("Theme")
				if find(client, nil, "Unload Dex") then
					press("Dex")
				end
			end
			press("Dex")
			press("Script Editor")
			if find(client, nil, "Unload Dex") then
				press("Dex")
			end
			write(world, client, capture, "")
			client:run(function()
				find(client, "CodeEditor"):FindFirstChild("Code", true):ReleaseFocus()
			end)
			world:run(0.6)
			if options.platform then
				press("…")
				capture(client, "menu")
				client:click(Vector2.new(5, 5))
				world:run(0.5)
			else
				press("Dex")
				press("Settings")
				press("Dex")
				local label = client:gui():FindFirstChild("Tip", true).Parent
				for _, object in label:GetDescendants() do
					if object:IsA("TextLabel") and object.Text == "Close quotes" then
						label = object
					end
				end
				label:FindFirstAncestorWhichIsA("ScrollingFrame").CanvasPosition = Vector2.new(0, 10000)
				world:run(0.2)
				client:hover(label)
				world:run(1)
				capture(client, "settings")
			end
			press("Dex")
			press("Console")
			if find(client, nil, "Unload Dex") then
				press("Dex")
			end
			local bar = find(client, "CommandBar")
			local box = bar:FindFirstChild("Code", true)
			client:run(function()
				box:CaptureFocus()
			end)
			client:type(box, "return workspace:GetChil")
			world:step()
			world:step()
			capture(client, "console")
		end,
	}
end

local PHONE = Vector2.new(390, 844)
return {
	page("editor-page", {}),
	page("editor-page-light", { theme = "Paper" }),
	page("editor-page-phone", { viewport = PHONE, platform = "touch" }),
	page("editor-page-phone-light", { viewport = PHONE, platform = "touch", theme = "Paper" }),
	dex("editor-dex", {}),
	dex("editor-dex-light", { isLight = true }),
	dex("editor-dex-phone", { viewport = PHONE, platform = "touch" }),
	dex("editor-dex-phone-light", { viewport = PHONE, platform = "touch", isLight = true }),
}
