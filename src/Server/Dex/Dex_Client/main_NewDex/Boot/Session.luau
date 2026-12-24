--!nonstrict
-- Closes this copy of Dex when it should: when the player unloads it, another copy opens, or the server says so

local Menu = require(script.Parent.Parent.Components.Menu)
local Server = require(script.Parent.Parent.Stores.Server)
local Sounds = require(script.Parent.Parent.Theme.Sounds)

--- dex is Dex's LocalScript. Returns unload(linger).
return function(
	scope,
	dex: LuaSourceContainer,
	playerGui: PlayerGui,
	isPortable: boolean
): (linger: number?) -> ()
	-- Closes Dex. linger keeps its script running that long after, for the goodbye's sounds.
	local function unload(linger: number?)
		if not scope:IsDestroyed() then
			Menu.close()
			scope:Destroy()
			if linger and linger > 0 then
				task.delay(linger, function()
					Sounds.clear()
					dex:Destroy()
				end)
			else
				Sounds.clear()
				dex:Destroy()
			end
		end
	end

	-- Two Dexes would get each other's updates
	scope:Connect(playerGui.ChildAdded, function(child)
		if child.Name == "Dex_Client" and child ~= dex.Parent then
			unload()
		end
	end)

	-- Someone or something removed the copy
	local container = dex.Parent :: Instance
	scope:Connect(container.AncestryChanged, function()
		if not container:IsDescendantOf(game) then
			unload()
		end
	end)

	-- The server closes Dex when it's taken away, and tells the player why. Portable Dex has no server.
	if not isPortable then
		local id = Server.sessionId()
		scope:Add(task.spawn(function()
			Server.listen(scope, "dexclose", function(closed)
				if closed == id then
					unload()
				end
			end)
		end))
	end

	return unload
end
