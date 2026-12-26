--!nonstrict
--[[
	Unsaved code in the Script Editor that a copy of Dex leaves for the next one, such as when the player is given
	Dex again. The server closes a copy before the next has arrived, so the code waits in attributes of the
	PlayerGui, which only this client sees, until an editor takes it.
]]

local Draft = {}

--- The attribute that holds the code. Its change signal tells an editor that already runs of a draft.
Draft.ATTRIBUTE = "Dex_DraftCode"
local NAME = "Dex_DraftName" -- The name the script was saved under, if it was
local REVISION = "Dex_DraftRevision" -- and the revision that the code is based on
local SAVED = "Dex_DraftSaved" -- The code as it was last saved, if it was

export type Draft = { Code: string, Name: string?, Revision: number?, Saved: string? }

--- Stores a draft in gui, the code last. Returns whether it could.
function Draft.put(gui: Instance, draft: Draft): boolean
	return (
		pcall(function()
			gui:SetAttribute(NAME, draft.Name)
			gui:SetAttribute(REVISION, draft.Revision)
			gui:SetAttribute(SAVED, draft.Saved)
			gui:SetAttribute(Draft.ATTRIBUTE, draft.Code)
		end)
	)
end

--- Removes the draft stored in gui and returns it, or nil if there's none
function Draft.take(gui: Instance): Draft?
	local code, saved = gui:GetAttribute(Draft.ATTRIBUTE), gui:GetAttribute(SAVED)
	local name, revision = gui:GetAttribute(NAME), gui:GetAttribute(REVISION)
	if type(code) ~= "string" then
		return nil
	end
	gui:SetAttribute(NAME, nil)
	gui:SetAttribute(REVISION, nil)
	gui:SetAttribute(SAVED, nil)
	gui:SetAttribute(Draft.ATTRIBUTE, nil)
	return {
		Code = code,
		Name = if type(name) == "string" then name else nil,
		Revision = if type(revision) == "number" then revision else nil,
		Saved = if type(saved) == "string" then saved else nil,
	}
end

return Draft
