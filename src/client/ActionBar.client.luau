--!strict
-- Bottom-center tactical action bar: equipped weapon, UV [F], Scanner [Q], and Medkit [H].
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer
local shared = ReplicatedStorage:WaitForChild("FNABKShared")
local GameConfig = require(shared:WaitForChild("GameConfig"))
local UITheme = require(shared:WaitForChild("UITheme"))

local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
local uvFeedback = remotes:WaitForChild("UVFeedback") :: RemoteEvent
local scannerFeedback = remotes:WaitForChild("ScannerFeedback") :: RemoteEvent
local medkitRequest = remotes:WaitForChild("MedkitRequest") :: RemoteEvent

local WEAPON_LABELS: { [string]: string } = {
	Baton = "BATON",
	Pistol = "PISTOL",
	Rifle = "RIFLE",
	Shotgun = "SHOTGUN",
}

local gui = UITheme.createScreenGui("FNABKActionBar", 6)

local strip = Instance.new("Frame")
strip.Name = "ActionStrip"
strip.AnchorPoint = Vector2.new(0.5, 1)
strip.Position = UDim2.new(0.5, 0, 1, -12)
strip.Size = UDim2.fromOffset(356, 46)
UITheme.stylePanel(strip, UITheme.Colors.Surface, 3)
strip.Parent = gui

local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.VerticalAlignment = Enum.VerticalAlignment.Center
layout.Padding = UDim.new(0, 4)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = strip

type TileRefs = {
	frame: Frame | TextButton,
	stroke: UIStroke,
	fill: Frame,
	header: TextLabel,
	status: TextLabel,
}

local function createTile(name: string, order: number, headerText: string, clickable: boolean): TileRefs
	local frame: Frame | TextButton
	if clickable then
		local button = Instance.new("TextButton")
		button.AutoButtonColor = true
		button.Text = ""
		UITheme.styleButton(button, UITheme.Colors.SurfaceAlt)
		frame = button
	else
		local panel = Instance.new("Frame")
		UITheme.stylePanel(panel, UITheme.Colors.SurfaceAlt)
		frame = panel
	end
	frame.Name = name
	frame.LayoutOrder = order
	frame.Size = UDim2.fromOffset(84, 40)
	frame.ClipsDescendants = true
	frame.Parent = strip

	local fill = Instance.new("Frame")
	fill.Name = "CooldownFill"
	fill.AnchorPoint = Vector2.new(0, 1)
	fill.Position = UDim2.fromScale(0, 1)
	fill.Size = UDim2.fromScale(1, 0)
	fill.BackgroundColor3 = UITheme.Colors.Accent
	fill.BackgroundTransparency = 0.72
	fill.BorderSizePixel = 0
	fill.ZIndex = 1
	fill.Parent = frame

	local header = Instance.new("TextLabel")
	header.Name = "Header"
	header.Position = UDim2.fromOffset(3, 2)
	header.Size = UDim2.new(1, -6, 0, 13)
	header.BackgroundTransparency = 1
	header.Text = headerText
	header.ZIndex = 2
	UITheme.styleText(header, 10, UITheme.Colors.TextMuted)
	header.Parent = frame

	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.Position = UDim2.fromOffset(3, 16)
	status.Size = UDim2.new(1, -6, 0, 20)
	status.BackgroundTransparency = 1
	status.Text = "..."
	status.ZIndex = 2
	UITheme.styleText(status, 12, UITheme.Colors.TextPrimary)
	status.Parent = frame

	local stroke = frame:FindFirstChild("PanelStroke") :: UIStroke
	return {
		frame = frame,
		stroke = stroke,
		fill = fill,
		header = header,
		status = status,
	}
end

local equippedTile = createTile("EquippedTile", 1, "EQUIPPED", false)
local uvTile = createTile("UVTile", 2, "UV [F]", false)
local scanTile = createTile("ScanTile", 3, "SCAN [Q]", false)
local medkitTile = createTile("MedkitTile", 4, "[H]", true)

-- Equipped weapon tracking with clean character connection lifecycle.
local characterConnections: { RBXScriptConnection } = {}

local function clearCharacterConnections()
	for _, conn in ipairs(characterConnections) do
		conn:Disconnect()
	end
	table.clear(characterConnections)
end

local function refreshEquipped()
	local character = localPlayer.Character
	local activeLabel: string? = nil
	if character then
		for toolName, displayName in pairs(WEAPON_LABELS) do
			local child = character:FindFirstChild(toolName)
			if child and child:IsA("Tool") then
				activeLabel = displayName
				break
			end
		end
	end

	if activeLabel then
		equippedTile.status.Text = activeLabel
		equippedTile.status.TextColor3 = UITheme.Colors.TextPrimary
		equippedTile.stroke.Color = UITheme.Colors.Accent
		equippedTile.stroke.Transparency = 0.05
		equippedTile.stroke.Thickness = 1.5
	else
		equippedTile.status.Text = "UNARMED"
		equippedTile.status.TextColor3 = UITheme.Colors.TextMuted
		equippedTile.stroke.Color = UITheme.Colors.Accent
		equippedTile.stroke.Transparency = 0.65
		equippedTile.stroke.Thickness = 1
	end
end

local function bindCharacter(character: Model?)
	clearCharacterConnections()
	if character then
		table.insert(characterConnections, character.ChildAdded:Connect(function(child: Instance)
			if child:IsA("Tool") then
				refreshEquipped()
			end
		end))
		table.insert(characterConnections, character.ChildRemoved:Connect(function(child: Instance)
			if child:IsA("Tool") then
				refreshEquipped()
			end
		end))
	end
	refreshEquipped()
end

localPlayer.CharacterAdded:Connect(bindCharacter)
localPlayer.CharacterRemoving:Connect(function()
	clearCharacterConnections()
	refreshEquipped()
end)
bindCharacter(localPlayer.Character)

-- UV & Scanner cooldown state.
local uvCooldownEnd = 0
local scanActiveEnd = 0
local scanCooldownEnd = 0

local function parseSeconds(detail: unknown): number?
	if typeof(detail) ~= "string" then
		return nil
	end
	return tonumber(string.match(detail, "([%d%.]+)"))
end

uvFeedback.OnClientEvent:Connect(function(code: unknown, detail: unknown)
	local now = os.clock()
	if code == "UVStunned" then
		uvCooldownEnd = now + GameConfig.uvCooldownSeconds
	elseif code == "UVCooldown" then
		local remaining = parseSeconds(detail)
		if remaining and remaining > 0 then
			uvCooldownEnd = now + remaining
		end
	end
end)

scannerFeedback.OnClientEvent:Connect(function(code: unknown, detail: unknown)
	local now = os.clock()
	if code == "ScanStarted" then
		scanActiveEnd = now + GameConfig.scannerDurationSeconds
		scanCooldownEnd = scanActiveEnd + GameConfig.scannerCooldownSeconds
	elseif code == "ScanCooldown" then
		local remaining = parseSeconds(detail)
		if remaining and remaining > 0 then
			scanActiveEnd = 0
			scanCooldownEnd = now + remaining
		end
	end
end)

-- Medkit tile: display count and fire MedkitRequest on click.
local function refreshMedkit()
	local raw = localPlayer:GetAttribute("FNABKMedkitCount")
	local count = if typeof(raw) == "number" then math.max(0, math.floor(raw)) else 0
	medkitTile.status.Text = string.format("MEDKIT x%d", count)
	if count > 0 then
		medkitTile.status.TextColor3 = UITheme.Colors.TextPrimary
		medkitTile.stroke.Color = UITheme.Colors.Accent
		medkitTile.stroke.Transparency = 0.1
		medkitTile.frame.BackgroundColor3 = UITheme.Colors.Accent
		medkitTile.frame.BackgroundTransparency = 0.45
	else
		medkitTile.status.TextColor3 = UITheme.Colors.TextMuted
		medkitTile.stroke.Color = UITheme.Colors.Accent
		medkitTile.stroke.Transparency = 0.65
		medkitTile.frame.BackgroundColor3 = UITheme.Colors.SurfaceAlt
		medkitTile.frame.BackgroundTransparency = UITheme.PanelTransparency
	end
end

localPlayer:GetAttributeChangedSignal("FNABKMedkitCount"):Connect(refreshMedkit)
refreshMedkit()

if medkitTile.frame:IsA("TextButton") then
	medkitTile.frame.Activated:Connect(function()
		medkitRequest:FireServer()
	end)
end

-- Update cooldown fill bars and countdown text.
RunService.Heartbeat:Connect(function()
	local now = os.clock()

	local uvRemaining = math.max(0, uvCooldownEnd - now)
	if uvRemaining > 0 then
		local ratio = math.clamp(uvRemaining / GameConfig.uvCooldownSeconds, 0, 1)
		uvTile.fill.Size = UDim2.fromScale(1, ratio)
		uvTile.status.Text = string.format("%ds", math.ceil(uvRemaining))
		uvTile.status.TextColor3 = UITheme.Colors.Warning
		uvTile.stroke.Transparency = 0.55
	else
		uvTile.fill.Size = UDim2.fromScale(1, 0)
		uvTile.status.Text = "READY"
		uvTile.status.TextColor3 = UITheme.Colors.Accent
		uvTile.stroke.Transparency = 0.15
	end

	if now < scanActiveEnd then
		local activeRatio = math.clamp((scanActiveEnd - now) / GameConfig.scannerDurationSeconds, 0, 1)
		scanTile.fill.Size = UDim2.fromScale(1, activeRatio)
		scanTile.status.Text = "SCAN..."
		scanTile.status.TextColor3 = UITheme.Colors.Accent
		scanTile.stroke.Transparency = 0.05
	else
		local scanRemaining = math.max(0, scanCooldownEnd - now)
		if scanRemaining > 0 then
			local ratio = math.clamp(scanRemaining / GameConfig.scannerCooldownSeconds, 0, 1)
			scanTile.fill.Size = UDim2.fromScale(1, ratio)
			scanTile.status.Text = string.format("%ds", math.ceil(scanRemaining))
			scanTile.status.TextColor3 = UITheme.Colors.Warning
			scanTile.stroke.Transparency = 0.55
		else
			scanTile.fill.Size = UDim2.fromScale(1, 0)
			scanTile.status.Text = "READY"
			scanTile.status.TextColor3 = UITheme.Colors.Accent
			scanTile.stroke.Transparency = 0.15
		end
	end
end)
