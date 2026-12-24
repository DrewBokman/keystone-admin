--!strict
--[[
	Which windows are open and what is in them. The windows follow these states, so opening one
	from anywhere is a call here, and what is open survives a change of theme.

		Windows.OpenPanel({ Page = "players", Search = "bob" })
		Windows.OpenBar("kick ")

	From is the middle of what was pressed, on the screen. A window grows out of there and
	returns to it. Without one it opens in place.
]]

local Client = script.Parent.Parent
local State = require(Client.Core.State)
local Types = require(Client.Parent.Shared.Types)

local Windows = {}

Windows.BarOpen = State.value(false)
--- What is typed in the command bar.
Windows.BarText = State.value("")
Windows.BarFrom = State.value(nil :: Vector2?)

Windows.PanelOpen = State.value(false)
--- Where in the panel to go. Each request is a new table, so asking again goes there again.
Windows.PanelRequest = State.value({} :: Types.OpenRequest)
Windows.PanelFrom = State.value(nil :: Vector2?)
--- Pixels at the bottom of the screen that the tabs of the open panel take, or 0. The panel sets it.
Windows.PanelTabs = State.value(0)
--- Pixels right above those that are taken by buttons which stay there, or 0. The page with them sets it.
Windows.PanelButtons = State.value(0)
--- Whether a field waits for a key to be pressed, which then does nothing else. The field sets it.
Windows.Capturing = State.value(false)
--- Pixels between the panel and the bottom of the screen or an on-screen keyboard. The panel sets it.
Windows.PanelBelow = State.value(0)
--- Pixels that a card of an effect takes in the middle of the edge that toasts come to, as width and height, with the
--- space between it and the edge. Zero without one. The effect sets it.
Windows.Card = State.value(Vector2.zero)

--- The open listing, or nil.
Windows.Listing = State.value(nil :: Types.Listing?)
Windows.ListingFrom = State.value(nil :: Vector2?)
--- How high the open listing would like to be, in pixels. The listing sets it.
Windows.ListingHeight = State.value(0)

--- Opens the command bar with some text already typed.
function Windows.OpenBar(text: string?, from: Vector2?)
	State.batch(function()
		Windows.BarFrom:set(from)
		Windows.BarText:set(text or "")
		Windows.BarOpen:set(true)
	end)
end

function Windows.CloseBar()
	Windows.BarOpen:set(false)
end

function Windows.ToggleBar(from: Vector2?)
	if Windows.BarOpen:get() then
		Windows.CloseBar()
	else
		Windows.OpenBar(nil, from)
	end
end

--- Opens the panel, where it was last unless there is a request.
function Windows.OpenPanel(request: Types.OpenRequest?, from: Vector2?)
	State.batch(function()
		if request and request.Page then
			Windows.PanelRequest:set(request)
		end
		Windows.PanelFrom:set(from)
		Windows.PanelOpen:set(true)
	end)
end

function Windows.ClosePanel()
	Windows.PanelOpen:set(false)
end

function Windows.TogglePanel(from: Vector2?)
	if Windows.PanelOpen:get() then
		Windows.ClosePanel()
	else
		Windows.OpenPanel(nil, from)
	end
end

--- Opens a window with rows of text. Replaces the one that is open.
function Windows.ShowListing(listing: Types.Listing, from: Vector2?)
	State.batch(function()
		Windows.ListingFrom:set(from)
		Windows.Listing:set(listing)
	end)
end

function Windows.CloseListing()
	Windows.Listing:set(nil)
end

return Windows
