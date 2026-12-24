--!strict
--- What the window gives to each page, and the measures they share.

local Client = script.Parent.Parent.Parent
local State = require(Client.Core.State)

export type Context = {
	--- Whether there is only room for a list or its details, not both.
	Narrow: State.State<boolean>,
	--- Height of the headers. 0 on a phone held sideways while its keyboard is up, because there is
	--- hardly room for the field and what it finds.
	Top: State.State<number>,
	--- Whether the screen is low, such as a phone held sideways. Lists have hardly any room below several fields then.
	Low: State.State<boolean>,
	--- How many pages the navigation has room for.
	Tabs: State.State<number>,
	--- Whether the window is open. Pages load their data when it opens.
	Open: State.State<boolean>,
	--- The time on the server, a few times a minute while the window is open.
	Now: State.State<number>,
	--- The search field that Ctrl+F goes to. A page sets it while it is there.
	Search: State.State<TextBox?>,
	--- Goes back from the details to the list, or nil. A page sets it while details cover a list.
	Back: State.State<(() -> ())?>,
	--- What Escape does before it closes the window, or nil. A page sets it while there is something to go back from.
	Escape: State.State<(() -> ())?>,
	--- Lets the window be moved by dragging this.
	DragFrom: (handle: GuiObject) -> (),
	--- Everything in the panel is in this. For what has to lie over the window.
	Layer: ScreenGui,
}

local Context = {}

--- Space between contents and the edges of a column.
Context.SIDE = 16
--- Height of the strip with the title of a list or of details.
Context.HEADER = 60

return Context
