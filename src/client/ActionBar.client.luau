--!strict
-- Bottom-center unified hotbar & tactical action bar: custom weapon slots [1..5], UV [F], Scanner [Q], Medkit [H].
-- Disables Roblox's default CoreGui Backpack so there is zero bottom-center overlap.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer
local shared = ReplicatedStorage:WaitForChild("FNABKShared")
local GameConfig = require(shared:WaitForChild("GameConfig"))
local UITheme = require(shared:WaitForChild("UITheme"))

local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
local uvFeedback = remotes:WaitForChild("UVFeedback") :: RemoteEvent
local scannerFeedback = remotes:WaitForChild("ScannerFeedback") :: RemoteEvent
local medkitRequest = remotes:WaitForChild("MedkitRequest") :: RemoteEvent

-- Disable Roblox default Backpack UI reliably (CoreScripts may register slightly after LocalScript start).
task.spawn(function()
	for _ = 1, 12 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
		end)
		if ok and not StarterGui:GetCoreGuiEnabled(Enum.CoreGuiType.Backpack) then
			break
		end
		task.wait(0.25)
	end
end)

local EXCLUDED_TOOLS: { [string]: boolean } = {
	["UV Device"] = true,
	["Scanner"] = true,
}

local TOOL_PRIORITY: { [string]: number } = {
	Baton = 1,
	Pistol = 2,
	Rifle = 3,
	Shotgun = 4,
}

local TOOL_LABELS: { [string]: string } = {
	Baton = "BATON",
	Pistol = "PISTOL",
	Rifle = "RIFLE",
	Shotgun = "SHOTGUN",
}

local NUMBER_KEYS: { Enum.KeyCode } = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
}

local MAX_WEAPON_SLOTS = 5

local function playUIClick()
	local bus = SoundService:FindFirstChild("FNABKAudioBus")
	if bus and bus:IsA("BindableEvent") then
		bus:Fire("UIClick")
	end
end

local gui = UITheme.createScreenGui("FNABKActionBar", 6)

local strip = Instance.new("Frame")
strip.Name = "ActionStrip"
strip.AnchorPoint = Vector2.new(0.5, 1)
strip.Position = UDim2.new(0.5, 0, 1, -12)
strip.Size = UDim2.fromOffset(0, 46)
strip.AutomaticSize = Enum.AutomaticSize.X
UITheme.stylePanel(strip, UITheme.Colors.Surface, 3)
UITheme.addCornerBrackets(strip, UITheme.Colors.Accent, 8)
local stripPad = strip:FindFirstChild("PanelPadding") :: UIPadding?
if stripPad then
	stripPad.PaddingLeft = UDim.new(0, 6)
	stripPad.PaddingRight = UDim.new(0, 6)
end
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
	activeBar: Frame,
	batonIcon: Frame?,
	gunIcon: Frame?,
}

local function createTile(
	name: string,
	order: number,
	width: number,
	headerText: string,
	clickable: boolean,
	iconKind: string?,
	iconColor: Color3?
): TileRefs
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
	frame.Size = UDim2.fromOffset(width, 40)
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

	if iconKind then
		local icon = UITheme.createIcon(frame, iconKind, 12, iconColor or UITheme.Colors.TextPrimary)
		icon.Position = UDim2.fromOffset(4, 2)
		icon.ZIndex = 2
	end

	local header = Instance.new("TextLabel")
	header.Name = "Header"
	header.Position = UDim2.fromOffset(18, 2)
	header.Size = UDim2.new(1, -21, 0, 13)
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

	local activeBar = Instance.new("Frame")
	activeBar.Name = "ActiveBar"
	activeBar.AnchorPoint = Vector2.new(0, 1)
	activeBar.Position = UDim2.fromScale(0, 1)
	activeBar.Size = UDim2.new(1, 0, 0, 2)
	activeBar.BackgroundColor3 = UITheme.Colors.AccentGlow
	activeBar.BorderSizePixel = 0
	activeBar.ZIndex = 3
	activeBar.Visible = false
	activeBar.Parent = frame

	local stroke = frame:FindFirstChild("PanelStroke") :: UIStroke
	return {
		frame = frame,
		stroke = stroke,
		fill = fill,
		header = header,
		status = status,
		activeBar = activeBar,
		batonIcon = nil,
		gunIcon = nil,
	}
end

-- Dynamic weapon hotbar slots (LayoutOrder 1..5).
local weaponTiles: { TileRefs } = {}
local slotTools: { [number]: Tool? } = {}

local function toggleToolEquip(tool: Tool?)
	if not tool or not tool.Parent then
		return
	end
	if localPlayer:GetAttribute("FNABKDowned") == true or localPlayer:GetAttribute("FNABKEliminated") == true then
		return
	end
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		return
	end
	playUIClick()
	if tool.Parent == character then
		humanoid:UnequipTools()
	else
		humanoid:EquipTool(tool)
	end
end

for i = 1, MAX_WEAPON_SLOTS do
	local tile = createTile("WeaponSlot_" .. tostring(i), i, 78, string.format("[%d]", i), true)
	local batonIcon = UITheme.createIcon(tile.frame, "Baton", 12, UITheme.Colors.TextPrimary)
	batonIcon.Position = UDim2.fromOffset(4, 2)
	batonIcon.ZIndex = 2
	batonIcon.Visible = false
	tile.batonIcon = batonIcon

	local gunIcon = UITheme.createIcon(tile.frame, "Gun", 12, UITheme.Colors.TextPrimary)
	gunIcon.Position = UDim2.fromOffset(4, 2)
	gunIcon.ZIndex = 2
	gunIcon.Visible = false
	tile.gunIcon = gunIcon

	tile.frame.Visible = false
	if tile.frame:IsA("TextButton") then
		tile.frame.Activated:Connect(function()
			toggleToolEquip(slotTools[i])
		end)
	end
	table.insert(weaponTiles, tile)
end

local divider = Instance.new("Frame")
divider.Name = "HotbarDivider"
divider.LayoutOrder = 10
divider.Size = UDim2.fromOffset(1, 28)
divider.BackgroundColor3 = UITheme.Colors.Accent
divider.BackgroundTransparency = 0.65
divider.BorderSizePixel = 0
divider.Parent = strip

local uvTile = createTile("UVTile", 11, 82, "UV [F]", false, "UV", UITheme.Colors.UVViolet)
local scanTile = createTile("ScanTile", 12, 82, "SCAN [Q]", false, "Radar", UITheme.Colors.WaterBlue)
local medkitTile = createTile("MedkitTile", 13, 86, "[H]", true, "Medkit", UITheme.Colors.AccentGlow)

-- Collect and sort player weapon tools deterministically.
local function refreshHotbar()
	local character = localPlayer.Character
	local backpack = localPlayer:FindFirstChildOfClass("Backpack")
	local found: { Tool } = {}
	local seen: { [Tool]: boolean } = {}

	local function collect(container: Instance?)
		if not container then
			return
		end
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") and not EXCLUDED_TOOLS[child.Name] and not seen[child] then
				seen[child] = true
				table.insert(found, child)
			end
		end
	end

	collect(character)
	collect(backpack)

	table.sort(found, function(a: Tool, b: Tool): boolean
		local pa = TOOL_PRIORITY[a.Name] or 100
		local pb = TOOL_PRIORITY[b.Name] or 100
		if pa ~= pb then
			return pa < pb
		end
		return a.Name < b.Name
	end)

	local visibleCount = math.min(#found, MAX_WEAPON_SLOTS)
	divider.Visible = visibleCount > 0

	for i = 1, MAX_WEAPON_SLOTS do
		local tile = weaponTiles[i]
		local tool = if i <= visibleCount then found[i] else nil
		slotTools[i] = tool
		if tool then
			local isEquipped = character ~= nil and tool.Parent == character
			tile.frame.Visible = true
			tile.status.Text = TOOL_LABELS[tool.Name] or string.upper(tool.Name)
			local isBaton = tool.Name == "Baton"
			if tile.batonIcon then
				tile.batonIcon.Visible = isBaton
			end
			if tile.gunIcon then
				tile.gunIcon.Visible = not isBaton
			end
			tile.activeBar.Visible = isEquipped
			if isEquipped then
				tile.frame.BackgroundColor3 = UITheme.Colors.Accent
				tile.frame:SetAttribute("UIThemeBaseColor", UITheme.Colors.Accent)
				tile.frame.BackgroundTransparency = 0.45
				tile.status.TextColor3 = UITheme.Colors.TextPrimary
				tile.header.TextColor3 = UITheme.Colors.TextPrimary
				tile.stroke.Color = UITheme.Colors.Accent
				tile.stroke.Transparency = 0
				tile.stroke.Thickness = 2
			else
				tile.frame.BackgroundColor3 = UITheme.Colors.SurfaceAlt
				tile.frame:SetAttribute("UIThemeBaseColor", UITheme.Colors.SurfaceAlt)
				tile.frame.BackgroundTransparency = 0.05
				tile.status.TextColor3 = UITheme.Colors.TextMuted
				tile.header.TextColor3 = UITheme.Colors.TextMuted
				tile.stroke.Color = UITheme.Colors.Accent
				tile.stroke.Transparency = 0.55
				tile.stroke.Thickness = 1
			end
		else
			tile.frame.Visible = false
		end
	end
end

local containerConnections: { RBXScriptConnection } = {}

local function clearContainerConnections()
	for _, conn in ipairs(containerConnections) do
		conn:Disconnect()
	end
	table.clear(containerConnections)
end

local function watchContainer(container: Instance?)
	if not container then
		return
	end
	table.insert(containerConnections, container.ChildAdded:Connect(function(child: Instance)
		if child:IsA("Tool") then
			refreshHotbar()
		end
	end))
	table.insert(containerConnections, container.ChildRemoved:Connect(function(child: Instance)
		if child:IsA("Tool") then
			refreshHotbar()
		end
	end))
end

local function rebindContainers()
	clearContainerConnections()
	watchContainer(localPlayer.Character)
	watchContainer(localPlayer:FindFirstChildOfClass("Backpack"))
	refreshHotbar()
end

localPlayer.CharacterAdded:Connect(rebindContainers)
localPlayer.CharacterRemoving:Connect(function()
	task.defer(rebindContainers)
end)
localPlayer.ChildAdded:Connect(function(child: Instance)
	if child:IsA("Backpack") then
		rebindContainers()
	end
end)
rebindContainers()

-- Number-key hotbar switching (1..5) matching our custom slots.
UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or UserInputService:GetFocusedTextBox() then
		return
	end
	for index, keyCode in ipairs(NUMBER_KEYS) do
		if input.KeyCode == keyCode then
			toggleToolEquip(slotTools[index])
			return
		end
	end
end)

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
		medkitTile.frame:SetAttribute("UIThemeBaseColor", UITheme.Colors.Accent)
		medkitTile.frame.BackgroundTransparency = 0.45
	else
		medkitTile.status.TextColor3 = UITheme.Colors.TextMuted
		medkitTile.stroke.Color = UITheme.Colors.Accent
		medkitTile.stroke.Transparency = 0.65
		medkitTile.frame.BackgroundColor3 = UITheme.Colors.SurfaceAlt
		medkitTile.frame:SetAttribute("UIThemeBaseColor", UITheme.Colors.SurfaceAlt)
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
