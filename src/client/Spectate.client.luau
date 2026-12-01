--!strict
-- SURV-09: eliminated players can cycle connected teammates until the round ends.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local UITheme = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("UITheme"))
local player = Players.LocalPlayer
local index = 1
local watching = false

local gui = UITheme.createScreenGui("FNABKSpectate", 11)

local bar = Instance.new("Frame")
bar.Name = "SpectateBar"
bar.AnchorPoint = Vector2.new(0.5, 1)
bar.Position = UDim2.new(0.5, 0, 1, -16)
bar.Size = UDim2.fromOffset(440, 38)
bar.Visible = false
UITheme.stylePanel(bar, UITheme.Colors.Surface, 4)
bar.Parent = gui

local prevButton = UITheme.createButton(
	bar,
	"PrevTeammate",
	"< PREV",
	UDim2.fromOffset(82, 30),
	UDim2.new(0, 0, 0.5, 0),
	Vector2.new(0, 0.5),
	UITheme.Colors.SurfaceAlt
)

local label = Instance.new("TextLabel")
label.Name = "TargetLabel"
label.AnchorPoint = Vector2.new(0.5, 0.5)
label.Position = UDim2.fromScale(0.5, 0.5)
label.Size = UDim2.new(1, -176, 1, 0)
label.BackgroundTransparency = 1
UITheme.styleText(label, 14, UITheme.Colors.TextPrimary)
label.Parent = bar

local nextButton = UITheme.createButton(
	bar,
	"NextTeammate",
	"NEXT >",
	UDim2.fromOffset(82, 30),
	UDim2.new(1, 0, 0.5, 0),
	Vector2.new(1, 0.5),
	UITheme.Colors.SurfaceAlt
)

local function update()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	if player:GetAttribute("FNABKEliminated") ~= true then
		bar.Visible = false
		if watching then
			watching = false
			local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				camera.CameraSubject = humanoid
			end
		end
		return
	end
	watching = true
	local candidates: { Player } = {}
	for _, other in ipairs(Players:GetPlayers()) do
		if
			other ~= player
			and other:GetAttribute("FNABKEliminated") ~= true
			and other.Character
			and other.Character:FindFirstChildOfClass("Humanoid")
		then
			table.insert(candidates, other)
		end
	end
	table.sort(candidates, function(a, b)
		return a.UserId < b.UserId
	end)
	bar.Visible = true
	local hasMultiple = #candidates > 1
	prevButton.Visible = hasMultiple
	nextButton.Visible = hasMultiple
	if #candidates == 0 then
		label.Text = "SPECTATING | No teammate available"
		return
	end
	index = (index - 1) % #candidates + 1
	local target = candidates[index]
	local targetHumanoid = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
	if targetHumanoid then
		camera.CameraSubject = targetHumanoid
	end
	label.Text = "SPECTATING " .. target.DisplayName .. "  |  [ / ]"
end

prevButton.Activated:Connect(function()
	if player:GetAttribute("FNABKEliminated") ~= true then
		return
	end
	index -= 1
	update()
end)

nextButton.Activated:Connect(function()
	if player:GetAttribute("FNABKEliminated") ~= true then
		return
	end
	index += 1
	update()
end)

player:GetAttributeChangedSignal("FNABKEliminated"):Connect(update)
Players.PlayerAdded:Connect(update)
Players.PlayerRemoving:Connect(function()
	task.defer(update)
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or player:GetAttribute("FNABKEliminated") ~= true then
		return
	end
	if input.KeyCode == Enum.KeyCode.LeftBracket then
		index -= 1
		update()
	elseif input.KeyCode == Enum.KeyCode.RightBracket then
		index += 1
		update()
	end
end)
-- ponytail: refresh handles teammate respawns; replace polling with roster subscriptions if profiling warrants.
task.spawn(function()
	while gui.Parent do
		task.wait(1)
		if player:GetAttribute("FNABKEliminated") == true then
			update()
		end
	end
end)
update()
