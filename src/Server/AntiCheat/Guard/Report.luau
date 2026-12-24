--!strict
--- Hands in what Guard finds. Guard also refuses requests when the anti-cheat is off, but nobody gets points then.

local Players = game:GetService("Players")

local AntiCheat = script.Parent.Parent
local Score = require(AntiCheat.Score)
local Settings = require(AntiCheat.Parent.Settings)
local Traffic = require(AntiCheat.Traffic)

--- Strength is from 0.25 to 2, and the numbers fill the check's Explain. Nothing is handed in about people who may
--- use Dex: trying out a remote with it looks exactly like cheating.
local function report(player: Player, check: string, strength: number, numbers: { number })
	if Settings.AntiCheat.Enabled and player.Parent == Players and not Traffic.MayUseDex(player) then
		Score.Add({
			Player = player,
			Check = check,
			Strength = strength,
			Numbers = numbers,
			At = os.clock(),
		})
	end
end

return report
