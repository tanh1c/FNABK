--!strict
-- Sprint 5 custom Night Watch ProximityPrompt renderer ("Bách Khoa Night Watch").
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local UITheme = require(sharedFolder:WaitForChild("UITheme"))

type PromptEntry = {
	billboard: BillboardGui,
	connections: { RBXScriptConnection },
	holdTween: Tween?,
	introTween: Tween?,
}

local activePrompts: { [ProximityPrompt]: PromptEntry } = {}

local function applyCustomStyle(instance: Instance)
	if instance:IsA("ProximityPrompt") then
		instance.Style = Enum.ProximityPromptStyle.Custom
	end
end

for _, descendant in Workspace:GetDescendants() do
	applyCustomStyle(descendant)
end
Workspace.DescendantAdded:Connect(applyCustomStyle)

local function resolveKeyText(keyCode: Enum.KeyCode): string
	local str = UserInputService:GetStringForKeyCode(keyCode)
	if str ~= "" then
		return string.upper(str)
	end
	if keyCode ~= Enum.KeyCode.None then
		return string.upper(keyCode.Name)
	end
	return "E"
end

local function cleanupPrompt(prompt: ProximityPrompt)
	local entry = activePrompts[prompt]
	if not entry then
		return
	end
	activePrompts[prompt] = nil

	if entry.holdTween then
		entry.holdTween:Cancel()
		entry.holdTween = nil
	end
	if entry.introTween then
		entry.introTween:Cancel()
		entry.introTween = nil
	end
	for _, conn in entry.connections do
		conn:Disconnect()
	end
	table.clear(entry.connections)

	if entry.billboard.Parent then
		entry.billboard:Destroy()
	end
end

local function createPromptBillboard(prompt: ProximityPrompt)
	cleanupPrompt(prompt)
	if not prompt.Parent or not prompt.Enabled then
		return
	end

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "FNABKCustomPrompt"
	billboard.AlwaysOnTop = true
	billboard.Size = UDim2.fromOffset(196, 50)
	billboard.StudsOffset = Vector3.new(0, 0.35, 0)
	billboard.MaxDistance = prompt.MaxActivationDistance + 8
	billboard.Adornee = prompt.Parent
	billboard.Active = true
	billboard.ResetOnSpawn = false

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = UITheme.Colors.SurfaceDeep
	card.BackgroundTransparency = 0.14
	card.BorderSizePixel = 0
	card.Parent = billboard

	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 10)
	cardCorner.Parent = card

	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = UITheme.Colors.AccentGlow
	cardStroke.Thickness = 1.5
	cardStroke.Transparency = 0.25
	cardStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	cardStroke.Parent = card

	local badge = Instance.new("Frame")
	badge.Name = "KeyBadge"
	badge.AnchorPoint = Vector2.new(0, 0.5)
	badge.Position = UDim2.new(0, 8, 0.5, 0)
	badge.Size = UDim2.fromOffset(30, 30)
	badge.BackgroundColor3 = UITheme.Colors.SurfaceAlt
	badge.BackgroundTransparency = 0.05
	badge.BorderSizePixel = 0
	badge.Parent = card

	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0, 6)
	badgeCorner.Parent = badge

	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.Color = UITheme.Colors.Accent
	badgeStroke.Thickness = 1
	badgeStroke.Transparency = 0.25
	badgeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	badgeStroke.Parent = badge

	local keyLabel = Instance.new("TextLabel")
	keyLabel.Name = "KeyText"
	keyLabel.BackgroundTransparency = 1
	keyLabel.Size = UDim2.fromScale(1, 1)
	UITheme.styleText(keyLabel, 14, UITheme.Colors.AccentGlow)
	keyLabel.Parent = badge

	local objectLabel = Instance.new("TextLabel")
	objectLabel.Name = "ObjectText"
	objectLabel.BackgroundTransparency = 1
	objectLabel.Position = UDim2.fromOffset(46, 6)
	objectLabel.Size = UDim2.new(1, -54, 0, 14)
	objectLabel.TextXAlignment = Enum.TextXAlignment.Left
	UITheme.styleText(objectLabel, 11, UITheme.Colors.TextMuted)
	objectLabel.Parent = card

	local actionLabel = Instance.new("TextLabel")
	actionLabel.Name = "ActionText"
	actionLabel.BackgroundTransparency = 1
	actionLabel.Position = UDim2.fromOffset(46, 20)
	actionLabel.Size = UDim2.new(1, -54, 0, 20)
	actionLabel.TextXAlignment = Enum.TextXAlignment.Left
	UITheme.styleText(actionLabel, 14, UITheme.Colors.TextPrimary)
	actionLabel.Parent = card

	local holdTrack = Instance.new("Frame")
	holdTrack.Name = "HoldTrack"
	holdTrack.AnchorPoint = Vector2.new(0, 1)
	holdTrack.Position = UDim2.new(0, 8, 1, -4)
	holdTrack.Size = UDim2.new(1, -16, 0, 3)
	holdTrack.BackgroundColor3 = UITheme.Colors.Surface
	holdTrack.BackgroundTransparency = 0.2
	holdTrack.BorderSizePixel = 0
	holdTrack.Parent = card

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 2)
	trackCorner.Parent = holdTrack

	local holdFill = Instance.new("Frame")
	holdFill.Name = "HoldFill"
	holdFill.Size = UDim2.fromScale(0, 1)
	holdFill.BackgroundColor3 = UITheme.Colors.AccentGlow
	holdFill.BorderSizePixel = 0
	holdFill.Parent = holdTrack

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 2)
	fillCorner.Parent = holdFill

	local hitButton = Instance.new("TextButton")
	hitButton.Name = "TriggerButton"
	hitButton.BackgroundTransparency = 1
	hitButton.Size = UDim2.fromScale(1, 1)
	hitButton.Text = ""
	hitButton.ZIndex = 10
	hitButton.AutoButtonColor = false
	hitButton.Parent = card

	local entry: PromptEntry = {
		billboard = billboard,
		connections = {},
		holdTween = nil,
		introTween = nil,
	}
	activePrompts[prompt] = entry

	local function refreshTextAndLayout()
		keyLabel.Text = resolveKeyText(prompt.KeyboardKeyCode)
		local hasObject = prompt.ObjectText ~= ""
		objectLabel.Visible = hasObject
		objectLabel.Text = prompt.ObjectText
		actionLabel.Text = if prompt.ActionText ~= "" then prompt.ActionText else "Interact"
		if hasObject then
			actionLabel.Position = UDim2.fromOffset(46, 20)
			actionLabel.Size = UDim2.new(1, -54, 0, 20)
		else
			actionLabel.Position = UDim2.fromOffset(46, 12)
			actionLabel.Size = UDim2.new(1, -54, 0, 22)
		end
		holdTrack.Visible = prompt.HoldDuration > 0
	end

	refreshTextAndLayout()

	local holdingViaClick = false
	local function endClickHold()
		if holdingViaClick then
			holdingViaClick = false
			prompt:InputHoldEnd()
		end
	end

	table.insert(
		entry.connections,
		hitButton.MouseButton1Down:Connect(function()
			holdingViaClick = true
			prompt:InputHoldBegin()
		end)
	)
	table.insert(entry.connections, hitButton.MouseButton1Up:Connect(endClickHold))
	table.insert(entry.connections, hitButton.MouseLeave:Connect(endClickHold))

	table.insert(
		entry.connections,
		prompt.PromptButtonHoldBegan:Connect(function()
			if entry.holdTween then
				entry.holdTween:Cancel()
				entry.holdTween = nil
			end
			holdFill.Size = UDim2.fromScale(0, 1)
			local duration = prompt.HoldDuration
			if duration > 0 then
				holdTrack.Visible = true
				local tween = TweenService:Create(
					holdFill,
					TweenInfo.new(duration, Enum.EasingStyle.Linear),
					{ Size = UDim2.fromScale(1, 1) }
				)
				entry.holdTween = tween
				tween:Play()
			end
		end)
	)

	table.insert(
		entry.connections,
		prompt.PromptButtonHoldEnded:Connect(function()
			if entry.holdTween then
				entry.holdTween:Cancel()
				entry.holdTween = nil
			end
			holdFill.Size = UDim2.fromScale(0, 1)
		end)
	)

	table.insert(entry.connections, prompt:GetPropertyChangedSignal("ActionText"):Connect(refreshTextAndLayout))
	table.insert(entry.connections, prompt:GetPropertyChangedSignal("ObjectText"):Connect(refreshTextAndLayout))
	table.insert(entry.connections, prompt:GetPropertyChangedSignal("KeyboardKeyCode"):Connect(refreshTextAndLayout))
	table.insert(entry.connections, prompt:GetPropertyChangedSignal("HoldDuration"):Connect(refreshTextAndLayout))
	table.insert(
		entry.connections,
		prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
			if not prompt.Enabled then
				cleanupPrompt(prompt)
			end
		end)
	)
	table.insert(
		entry.connections,
		prompt.Destroying:Connect(function()
			cleanupPrompt(prompt)
		end)
	)

	billboard.Parent = playerGui

	if localPlayer:GetAttribute("FNABKReducedFlash") ~= true then
		local uiScale = Instance.new("UIScale")
		uiScale.Scale = 0.92
		uiScale.Parent = card
		local intro = TweenService:Create(
			uiScale,
			TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = 1 }
		)
		entry.introTween = intro
		intro:Play()
	end
end

ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
	createPromptBillboard(prompt)
end)

ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
	cleanupPrompt(prompt)
end)
