--!strict
--- What can be posted to Discord, and how each looks there.

export type Kind = {
	--- The switch of Config.Discord that it depends on.
	Setting: string,
	Title: string,
	--- Of the line at its side, as a number.
	Color: number,
	--- What is above the reason, unless that is "Reason".
	ReasonName: string?,
	--- When there is no room for all, those with less are left out first.
	Weight: number,
	--- Whether a link to this server is of any use, since whom it is about is still here.
	HasServer: boolean?,
}

local RED, ORANGE, YELLOW, GREEN = 0xE5484D, 0xF76B15, 0xFFC53D, 0x46A758
local BLUE, TEAL, PURPLE, PINK, GRAY = 0x3E63DD, 0x12A594, 0x8E4EC6, 0xD6409F, 0x8B8D98

local Kinds: { [string]: Kind } = {
	Ban = { Setting = "Bans", Title = "Banned", Color = RED, Weight = 5 },
	Unban = { Setting = "Bans", Title = "Unbanned", Color = GREEN, Weight = 5 },
	Kick = { Setting = "Kicks", Title = "Kicked", Color = ORANGE, Weight = 4 },
	Warning = { Setting = "Warnings", Title = "Warned", Color = YELLOW, Weight = 3 },
	Finding = {
		Setting = "AntiCheat",
		Title = "May be cheating",
		ReasonName = "Signs, by points",
		Color = PURPLE,
		Weight = 2,
		HasServer = true,
	},
	AntiCheatKick = {
		Setting = "AntiCheat",
		Title = "Kicked by the anti-cheat",
		ReasonName = "Signs",
		Color = PINK,
		Weight = 4,
	},
	AntiCheatBan = {
		Setting = "AntiCheat",
		Title = "Banned by the anti-cheat",
		ReasonName = "Signs",
		Color = PINK,
		Weight = 5,
	},
	Report = { Setting = "Reports", Title = "Reported", Color = BLUE, Weight = 3, HasServer = true },
	StaffJoined = {
		Setting = "StaffJoins",
		Title = "Staff joined",
		Color = TEAL,
		Weight = 1,
		HasServer = true,
	},
	Shutdown = { Setting = "Shutdowns", Title = "Server shut down", Color = GRAY, Weight = 4 },
	Settings = { Setting = "SettingChanges", Title = "Settings changed", Color = GRAY, Weight = 5 },
}

return Kinds
