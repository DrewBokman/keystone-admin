--!strict
--[[
	Error messages that nothing in an experience causes. The script Body on each player's device looks for them, and only
	sends the number of one that it found. See docs/ANTICHEAT.md.

	These are names of functions that only exist in programs which put code into Roblox from outside. Code that was made
	for one of those and uses what another one doesn't have fails with such a message. It only counts when no script of
	the experience is behind it, so a mistake in one of those never does.

	Config.AntiCheat.ConsoleSignatures adds more. There can be 12 in all, and the numbers are in the order of the list.
]]

local Settings = require(script.Parent.Parent.Settings)

local Signatures = {}

Signatures.MAX = 12

local OWN = {
	"hookfunction",
	"hookmetamethod",
	"getrawmetatable",
	"setreadonly",
	"getnamecallmethod",
	"firetouchinterest",
	"fireproximityprompt",
	"getconnections",
}

--- The list for devices: lower case, with single spaces. Those of the owner come first, so that they always fit.
function Signatures.Get(): { string }
	local list: { string } = {}
	for _, texts in { Settings.AntiCheat.ConsoleSignatures, OWN } do
		for _, text in texts do
			local normal = string.gsub(string.lower(text), "%s+", " ")
			if #list < Signatures.MAX and not table.find(list, normal) then
				table.insert(list, normal)
			end
		end
	end
	return list
end

return Signatures
