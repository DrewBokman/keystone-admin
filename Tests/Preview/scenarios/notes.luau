-- The small app in Harness/Fixtures/Notes: server, client, layout, input, tweens and remotes, down to the picture.
return {
	name = "notes",
	backdrop = "game",
	run = function(Harness, capture)
		local world = Harness.new({ src = "Tests/Harness/Fixtures/Notes", name = "NotesApp" })
		world:bootServer()
		local ada = world:addPlayer({ Name = "ada_l", DisplayName = "Ada", UserId = 12 })
		local bob = world:addPlayer({ Name = "bob", DisplayName = "Bob", UserId = 4 })
		local mine, theirs = world:bootClient(ada), world:bootClient(bob)
		world:run(0.15)
		capture(mine, "fading-in")
		world:run(1)

		local window = mine:gui().Board.Window
		mine:type(window.Input, "Meet at the bridge when the round ends, and bring everyone you find.")
		world:run(0.1)
		capture(mine, "typing", { backdrop = "light" })
		mine:type(window.Input, "\n")
		world:run(0.2)
		assert(window.Input.Text == "", "the note was not sent")

		local other = theirs:gui().Board.Window
		for index = 1, 5 do
			theirs:type(other.Input, `On my way, {index} of 5`)
			theirs:click(other.Send)
			world:run(0.3)
		end
		mine:click(window.Send)
		world:run(0.3)
		capture(mine, "scrolled", { crop = "Window", scale = 3 })
	end,
}
