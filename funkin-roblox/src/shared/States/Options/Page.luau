--!strict
-- Page: what every options page shares (funkin.ui.Page): its own frame, BACK to
-- leave, and the enabled / canExit switches.

local Funkin = script.Parent.Parent.Parent
local Engine = Funkin.Engine
local Audio = require(Engine.Audio)
local Controls = require(Engine.Controls)

------------------------------------------------------------------------
-- Page: what every page shares (funkin.ui.Page)
------------------------------------------------------------------------

local Page = {}

-- each page draws into its own frame, which is hidden while the page isn't current
function Page.init(page, state, name: string)
	page.state = state
	page.clock = state.clock
	page.enabled = true
	page.canExit = true
	page.onExit = nil :: (() -> ())?
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	frame.ZIndex = 2
	frame.Visible = false
	frame.Parent = state.layer
	page.frame = frame
end

function Page.exit(page)
	if page.onExit then
		page.onExit()
	end
end

-- Page.updateEnabled: BACK leaves the page
function Page.updateEnabled(page)
	if page.canExit and Controls.justPressed("BACK") then
		page:exit()
		Audio.playOnce("cancelMenu")
	end
end

return Page
