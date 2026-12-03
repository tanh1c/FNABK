--!strict
-- Main Menu, Briefing, Audio/Accessibility Settings, and Controls summary (DisplayOrder = 30).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local UITheme = require(sharedFolder:WaitForChild("UITheme"))
local AudioCatalog = require(sharedFolder:WaitForChild("AudioCatalog"))
local GameConfig = require(sharedFolder:WaitForChild("GameConfig"))

local localPlayer = Players.LocalPlayer
local roundState = ReplicatedStorage:FindFirstChild("FNABKRoundState")
local roundStatus = if roundState then roundState:FindFirstChild("RoundStatus") else nil

local ATTR_MASTER = "FNABKMasterVolume"
local ATTR_SFX = "FNABKSFXVolume"
local ATTR_AMBIENCE = "FNABKAmbienceVolume"
local ATTR_REDUCED_FLASH = "FNABKReducedFlash"
local ATTR_SHOW_MENU = "FNABKShowMenu"

local function ensureDefaultAttributes()
	if typeof(localPlayer:GetAttribute(ATTR_MASTER)) ~= "number" then
		localPlayer:SetAttribute(ATTR_MASTER, AudioCatalog.DEFAULTS.masterVolume)
	end
	if typeof(localPlayer:GetAttribute(ATTR_SFX)) ~= "number" then
		localPlayer:SetAttribute(ATTR_SFX, AudioCatalog.DEFAULTS.sfxVolume)
	end
	if typeof(localPlayer:GetAttribute(ATTR_AMBIENCE)) ~= "number" then
		localPlayer:SetAttribute(ATTR_AMBIENCE, AudioCatalog.DEFAULTS.ambienceVolume)
	end
	if typeof(localPlayer:GetAttribute(ATTR_REDUCED_FLASH)) ~= "boolean" then
		localPlayer:SetAttribute(ATTR_REDUCED_FLASH, AudioCatalog.DEFAULTS.reducedFlash)
	end
end

ensureDefaultAttributes()

local function playUISound(cueId: string)
	local bus = SoundService:FindFirstChild("FNABKAudioBus")
	if bus and bus:IsA("BindableEvent") then
		bus:Fire(cueId)
	end
end

local gui = UITheme.createScreenGui("FNABKMainMenu", 30)

-- Top-right HUD button in dock slot (2,2).
local menuButton = UITheme.createButton(
	gui,
	"MenuToggleButton",
	"MENU [F4]",
	UDim2.fromOffset(96, 30),
	UDim2.new(1, -12, 0, 126),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)

-- Fullscreen backdrop opts out of ResponsiveScale so it always covers the entire viewport.
local backdrop = Instance.new("Frame")
backdrop.Name = "MenuBackdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.Position = UDim2.fromScale(0, 0)
backdrop.BackgroundColor3 = Color3.fromRGB(10, 18, 28)
backdrop.BackgroundTransparency = 0.2
backdrop.BorderSizePixel = 0
backdrop.Active = true
backdrop.Visible = false
backdrop:SetAttribute("NoResponsiveScale", true)
backdrop.Parent = gui

local card = Instance.new("Frame")
card.Name = "MenuCard"
card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.fromScale(0.5, 0.5)
card.Size = UDim2.fromOffset(620, 430)
card.Visible = false
UITheme.stylePanel(card, UITheme.Colors.Surface, 16)
UITheme.addCornerBrackets(card, UITheme.Colors.AccentGlow, 12)
local cardConstraint = Instance.new("UISizeConstraint")
cardConstraint.MaxSize = Vector2.new(620, 430)
cardConstraint.Parent = card
UITheme.attachResponsiveScale(card)
card.Parent = backdrop

-- Header
local DEFAULT_TACTICAL_TAG = "SECTOR: HCMUT CAMPUS  •  5-DAY EXTRACTION PROTOCOL"
local tacticalTag = Instance.new("TextLabel")
tacticalTag.Name = "TacticalTag"
tacticalTag.Position = UDim2.fromOffset(0, 0)
tacticalTag.Size = UDim2.new(1, -96, 0, 12)
tacticalTag.BackgroundTransparency = 1
tacticalTag.Text = DEFAULT_TACTICAL_TAG
tacticalTag.TextXAlignment = Enum.TextXAlignment.Left
UITheme.styleText(tacticalTag, 10, UITheme.Colors.AccentGlow)
tacticalTag.Parent = card

local function updateTacticalTag(stateFolder: Instance?)
	local roomCodeVal = if stateFolder then stateFolder:FindFirstChild("RoomCode") else nil
	if roomCodeVal and roomCodeVal:IsA("StringValue") and roomCodeVal.Value ~= "" then
		tacticalTag.Text = string.format("SECTOR: HCMUT CAMPUS  •  ROOM: %s [LOCKED]", roomCodeVal.Value)
	else
		tacticalTag.Text = DEFAULT_TACTICAL_TAG
	end
end

local watchedRoomCode: StringValue? = nil
local function bindRoundStateTag(stateFolder: Instance)
	updateTacticalTag(stateFolder)
	local function attachRoomCode(child: Instance)
		if child.Name == "RoomCode" and child:IsA("StringValue") and watchedRoomCode ~= child then
			watchedRoomCode = child
			child.Changed:Connect(function()
				updateTacticalTag(stateFolder)
			end)
			updateTacticalTag(stateFolder)
		end
	end
	stateFolder.ChildAdded:Connect(attachRoomCode)
	for _, child in ipairs(stateFolder:GetChildren()) do
		attachRoomCode(child)
	end
end

if roundState then
	bindRoundStateTag(roundState)
else
	ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
		if child.Name == "FNABKRoundState" then
			roundState = child
			roundStatus = child:FindFirstChild("RoundStatus")
			bindRoundStateTag(child)
		end
	end)
end

local titleLabel = Instance.new("TextLabel")
titleLabel.Name = "Title"
titleLabel.Position = UDim2.fromOffset(0, 12)
titleLabel.Size = UDim2.new(1, -96, 0, 26)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "FIVE NIGHTS AT BÁCH KHOA"
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
UITheme.styleText(titleLabel, 22, UITheme.Colors.TextPrimary)
titleLabel.Parent = card

local subtitleLabel = Instance.new("TextLabel")
subtitleLabel.Name = "Subtitle"
subtitleLabel.Position = UDim2.fromOffset(0, 38)
subtitleLabel.Size = UDim2.new(1, -96, 0, 16)
subtitleLabel.BackgroundTransparency = 1
subtitleLabel.Text = "HCMUT Campus Survival — Survive 5 Days & Reach Helipad Extraction"
subtitleLabel.TextXAlignment = Enum.TextXAlignment.Left
UITheme.styleText(subtitleLabel, 13, UITheme.Colors.TextMuted)
subtitleLabel.Parent = card

local closeTopButton = UITheme.createButton(
	card,
	"CloseMenuTop",
	"CLOSE [F4]",
	UDim2.fromOffset(90, 28),
	UDim2.new(1, 0, 0, 4),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)

local headerDivider = Instance.new("Frame")
headerDivider.Name = "HeaderDivider"
headerDivider.Position = UDim2.fromOffset(0, 57)
headerDivider.Size = UDim2.new(1, 0, 0, 2)
headerDivider.BackgroundColor3 = UITheme.Colors.AccentGlow
headerDivider.BorderSizePixel = 0
local dividerGradient = Instance.new("UIGradient")
dividerGradient.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.65, 0.25),
	NumberSequenceKeypoint.new(1, 1),
})
dividerGradient.Parent = headerDivider
headerDivider.Parent = card

-- Tab bar
local tabBar = Instance.new("Frame")
tabBar.Name = "TabBar"
tabBar.Position = UDim2.fromOffset(0, 64)
tabBar.Size = UDim2.new(1, 0, 0, 28)
tabBar.BackgroundTransparency = 1
tabBar.Parent = card

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 8)
tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabLayout.Parent = tabBar

local TAB_NAMES = { "BRIEFING", "AUDIO & SETTINGS", "CONTROLS" }
local tabButtons: { [string]: TextButton } = {}
local tabPages: { [string]: Frame } = {}

local contentArea = Instance.new("Frame")
contentArea.Name = "ContentArea"
contentArea.Position = UDim2.fromOffset(0, 100)
contentArea.Size = UDim2.new(1, 0, 1, -100)
contentArea.BackgroundTransparency = 1
contentArea.Parent = card

for index, tabName in ipairs(TAB_NAMES) do
	local btn = UITheme.createButton(
		tabBar,
		"Tab_" .. tabName,
		tabName,
		UDim2.new(1 / 3, -6, 1, 0),
		UDim2.fromOffset(0, 0),
		Vector2.new(0, 0),
		UITheme.Colors.SurfaceAlt
	)
	btn.LayoutOrder = index
	tabButtons[tabName] = btn

	local page = Instance.new("Frame")
	page.Name = "Page_" .. tabName
	page.Size = UDim2.fromScale(1, 1)
	page.BackgroundTransparency = 1
	page.Visible = index == 1
	page.Parent = contentArea
	tabPages[tabName] = page
end

local activeTab = "BRIEFING"
local function selectTab(tabName: string)
	activeTab = tabName
	for name, page in pairs(tabPages) do
		page.Visible = (name == tabName)
	end
	for name, btn in pairs(tabButtons) do
		local color = if name == tabName then UITheme.Colors.Accent else UITheme.Colors.SurfaceAlt
		btn.BackgroundColor3 = color
		btn:SetAttribute("UIThemeBaseColor", color)
	end
end

for name, btn in pairs(tabButtons) do
	btn.Activated:Connect(function()
		playUISound("UIClick")
		selectTab(name)
	end)
end
selectTab("BRIEFING")

-- 1) BRIEFING TAB
local briefingPage = tabPages["BRIEFING"]
local BRIEFING_BULLETS = {
	{
		title = "Daytime Scavenging",
		desc = "Search HCMUT buildings for Data Keys, weapons, ammo, medkits, and scrap before dusk.",
	},
	{
		title = "Establish a Base",
		desc = "Claim a campus room (P Power, L Barricade) to hold off night threats and recharge gear.",
	},
	{
		title = "Survive the Nights",
		desc = "Watch for Mimics disguised as students — scan with Q, stun with F (UV), or fight back.",
	},
	{
		title = "Day 5 Extraction",
		desc = "Collect required Data Keys, activate the Rescue Signal (G), and reach the Helipad in time.",
	},
}

local bulletList = Instance.new("Frame")
bulletList.Name = "BulletList"
bulletList.Size = UDim2.new(1, 0, 1, -50)
bulletList.BackgroundTransparency = 1
bulletList.Parent = briefingPage

local bulletLayout = Instance.new("UIListLayout")
bulletLayout.Padding = UDim.new(0, 8)
bulletLayout.SortOrder = Enum.SortOrder.LayoutOrder
bulletLayout.Parent = bulletList

for idx, item in ipairs(BRIEFING_BULLETS) do
	local row = Instance.new("Frame")
	row.Name = "Bullet_" .. tostring(idx)
	row.Size = UDim2.new(1, 0, 0, 54)
	row.LayoutOrder = idx
	UITheme.stylePanel(row, UITheme.Colors.SurfaceAlt, 8)
	row.Parent = bulletList

	local rowTitle = Instance.new("TextLabel")
	rowTitle.Size = UDim2.new(1, 0, 0, 18)
	rowTitle.Position = UDim2.fromOffset(0, 0)
	rowTitle.BackgroundTransparency = 1
	rowTitle.Text = string.format("%d. %s", idx, item.title)
	rowTitle.TextXAlignment = Enum.TextXAlignment.Left
	UITheme.styleText(rowTitle, 14, UITheme.Colors.Accent)
	rowTitle.Parent = row

	local rowDesc = Instance.new("TextLabel")
	rowDesc.Size = UDim2.new(1, 0, 0, 20)
	rowDesc.Position = UDim2.fromOffset(0, 19)
	rowDesc.BackgroundTransparency = 1
	rowDesc.Text = item.desc
	rowDesc.TextXAlignment = Enum.TextXAlignment.Left
	UITheme.styleText(rowDesc, 12, UITheme.Colors.TextMuted)
	rowDesc.Parent = row
end

local primaryCtaButton = UITheme.createButton(
	briefingPage,
	"PrimaryCTA",
	"PLAY / ENTER CAMPUS",
	UDim2.fromOffset(230, 38),
	UDim2.new(0.5, -98, 1, 0),
	Vector2.new(0.5, 1),
	UITheme.Colors.Accent
)

local returnToLobbyButton = UITheme.createButton(
	briefingPage,
	"ReturnToLobby",
	"RETURN TO LOBBY",
	UDim2.fromOffset(180, 38),
	UDim2.new(0.5, 115, 1, 0),
	Vector2.new(0.5, 1),
	UITheme.Colors.SurfaceAlt
)

local function getLobbyPlaceId(): number
	local raw = (GameConfig :: any).lobbyPlaceId
	if type(raw) == "number" and raw == raw and math.abs(raw) ~= math.huge and raw > 0 then
		return math.floor(raw)
	end
	return 0
end

local resetLobbyLabelSerial = 0
returnToLobbyButton.Activated:Connect(function()
	playUISound("UIClick")
	local remotes = ReplicatedStorage:FindFirstChild("FNABKRemotes")
	local returnRemote = if remotes then remotes:FindFirstChild("ReturnToLobby") else nil
	if returnRemote and returnRemote:IsA("RemoteEvent") then
		returnRemote:FireServer()
	end
	local lobbyPlaceId = getLobbyPlaceId()
	if not RunService:IsStudio() and lobbyPlaceId > 0 then
		returnToLobbyButton.Text = "TELEPORTING..."
	else
		returnToLobbyButton.Text = "LOBBY (STUDIO)"
		resetLobbyLabelSerial += 1
		local token = resetLobbyLabelSerial
		task.delay(2, function()
			if resetLobbyLabelSerial == token then
				returnToLobbyButton.Text = "RETURN TO LOBBY"
			end
		end)
	end
end)

-- 2) AUDIO & SETTINGS TAB
local settingsPage = tabPages["AUDIO & SETTINGS"]
local preMuteMaster = AudioCatalog.DEFAULTS.masterVolume

local function getNumberAttr(attr: string, fallback: number): number
	local val = localPlayer:GetAttribute(attr)
	if typeof(val) == "number" then
		return math.clamp(val, 0, 1)
	end
	return fallback
end

local function createVolumeRow(order: number, labelText: string, attrName: string, defaultVal: number): () -> ()
	local row = Instance.new("Frame")
	row.Name = "Row_" .. attrName
	row.Position = UDim2.fromOffset(0, (order - 1) * 54)
	row.Size = UDim2.new(1, 0, 0, 46)
	UITheme.stylePanel(row, UITheme.Colors.SurfaceAlt, 8)
	row.Parent = settingsPage

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Position = UDim2.fromOffset(0, 0)
	nameLabel.Size = UDim2.fromOffset(175, 30)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Text = labelText
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	UITheme.styleText(nameLabel, 13, UITheme.Colors.TextPrimary)
	nameLabel.Parent = row

	local minusBtn = UITheme.createButton(
		row,
		"Minus",
		"-",
		UDim2.fromOffset(30, 26),
		UDim2.fromOffset(182, 2),
		Vector2.new(0, 0),
		UITheme.Colors.Surface
	)

	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.fromOffset(220, 8)
	track.Size = UDim2.new(1, -320, 0, 14)
	track.BackgroundColor3 = UITheme.Colors.Surface
	track.BorderSizePixel = 0
	track.Parent = row
	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 4)
	trackCorner.Parent = track

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(defaultVal, 1)
	fill.BackgroundColor3 = UITheme.Colors.Accent
	fill.BorderSizePixel = 0
	fill.Parent = track
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 4)
	fillCorner.Parent = fill

	local plusBtn = UITheme.createButton(
		row,
		"Plus",
		"+",
		UDim2.fromOffset(30, 26),
		UDim2.new(1, -60, 0, 2),
		Vector2.new(1, 0),
		UITheme.Colors.Surface
	)

	local pctLabel = Instance.new("TextLabel")
	pctLabel.Position = UDim2.new(1, 0, 0, 0)
	pctLabel.AnchorPoint = Vector2.new(1, 0)
	pctLabel.Size = UDim2.fromOffset(52, 30)
	pctLabel.BackgroundTransparency = 1
	pctLabel.TextXAlignment = Enum.TextXAlignment.Right
	UITheme.styleText(pctLabel, 13, UITheme.Colors.TextMuted)
	pctLabel.Parent = row

	local function refresh()
		local val = getNumberAttr(attrName, defaultVal)
		fill.Size = UDim2.fromScale(val, 1)
		pctLabel.Text = string.format("%d%%", math.round(val * 100))
	end

	local function step(delta: number)
		playUISound("UIClick")
		local current = getNumberAttr(attrName, defaultVal)
		local nextVal = math.clamp(math.round((current + delta) * 10) / 10, 0, 1)
		if attrName == ATTR_MASTER and nextVal > 0 then
			preMuteMaster = nextVal
		end
		localPlayer:SetAttribute(attrName, nextVal)
	end

	minusBtn.Activated:Connect(function()
		step(-0.1)
	end)
	plusBtn.Activated:Connect(function()
		step(0.1)
	end)
	localPlayer:GetAttributeChangedSignal(attrName):Connect(refresh)
	refresh()
	return refresh
end

createVolumeRow(1, "MASTER VOLUME", ATTR_MASTER, AudioCatalog.DEFAULTS.masterVolume)
createVolumeRow(2, "SFX & UI VOLUME", ATTR_SFX, AudioCatalog.DEFAULTS.sfxVolume)
createVolumeRow(3, "AMBIENCE VOLUME", ATTR_AMBIENCE, AudioCatalog.DEFAULTS.ambienceVolume)

local muteAllButton = UITheme.createButton(
	settingsPage,
	"MuteAllButton",
	"MUTE ALL: OFF",
	UDim2.fromOffset(170, 34),
	UDim2.fromOffset(0, 174),
	Vector2.new(0, 0),
	UITheme.Colors.SurfaceAlt
)

local testSfxButton = UITheme.createButton(
	settingsPage,
	"TestSfxButton",
	"TEST SFX",
	UDim2.fromOffset(140, 34),
	UDim2.fromOffset(180, 174),
	Vector2.new(0, 0),
	UITheme.Colors.Accent
)

local reducedFlashButton = UITheme.createButton(
	settingsPage,
	"ReducedFlashButton",
	"REDUCED FLASH / HORROR EFFECTS: OFF",
	UDim2.new(1, 0, 0, 36),
	UDim2.fromOffset(0, 220),
	Vector2.new(0, 0),
	UITheme.Colors.SurfaceAlt
)

local function refreshToggleButtons()
	local master = getNumberAttr(ATTR_MASTER, AudioCatalog.DEFAULTS.masterVolume)
	if master > 0 then
		preMuteMaster = master
	end
	local muted = master <= 0.001
	muteAllButton.Text = if muted then "MUTE ALL: ON" else "MUTE ALL: OFF"
	local muteColor = if muted then UITheme.Colors.Danger else UITheme.Colors.SurfaceAlt
	muteAllButton.BackgroundColor3 = muteColor
	muteAllButton:SetAttribute("UIThemeBaseColor", muteColor)

	local reduced = localPlayer:GetAttribute(ATTR_REDUCED_FLASH) == true
	reducedFlashButton.Text = if reduced
		then "REDUCED FLASH / HORROR EFFECTS: ON"
		else "REDUCED FLASH / HORROR EFFECTS: OFF"
	local reducedColor = if reduced then UITheme.Colors.Accent else UITheme.Colors.SurfaceAlt
	reducedFlashButton.BackgroundColor3 = reducedColor
	reducedFlashButton:SetAttribute("UIThemeBaseColor", reducedColor)
end

muteAllButton.Activated:Connect(function()
	playUISound("UIClick")
	local master = getNumberAttr(ATTR_MASTER, AudioCatalog.DEFAULTS.masterVolume)
	if master <= 0.001 then
		local restore = if preMuteMaster > 0.01 then preMuteMaster else AudioCatalog.DEFAULTS.masterVolume
		localPlayer:SetAttribute(ATTR_MASTER, restore)
	else
		preMuteMaster = master
		localPlayer:SetAttribute(ATTR_MASTER, 0)
	end
end)

testSfxButton.Activated:Connect(function()
	playUISound("UIConfirm")
end)

reducedFlashButton.Activated:Connect(function()
	playUISound("UIClick")
	local current = localPlayer:GetAttribute(ATTR_REDUCED_FLASH) == true
	localPlayer:SetAttribute(ATTR_REDUCED_FLASH, not current)
end)

localPlayer:GetAttributeChangedSignal(ATTR_MASTER):Connect(refreshToggleButtons)
localPlayer:GetAttributeChangedSignal(ATTR_REDUCED_FLASH):Connect(refreshToggleButtons)
refreshToggleButtons()

-- 3) CONTROLS TAB (compact 2-column summary)
local controlsPage = tabPages["CONTROLS"]
local CONTROLS_ROWS: { { string } } = {
	{ "WASD", "Move" },
	{ "Shift", "Sprint" },
	{ "C", "Crouch" },
	{ "LMB", "Attack / Fire" },
	{ "R", "Reload Firearm" },
	{ "H", "Use Medkit" },
	{ "Tab / B", "Inventory" },
	{ "M", "Campus Map" },
	{ "E", "Interact / Revive" },
	{ "F", "UV Device" },
	{ "Q", "Scanner" },
	{ "G", "Rescue Signal" },
	{ "P", "Base Power" },
	{ "L", "Barricade" },
	{ "V", "Bag Weapon" },
	{ "K", "Survivor Info" },
	{ "[ / ]", "Spectate" },
	{ "F1 / F4", "Help / Menu" },
}

local controlsGrid = Instance.new("UIGridLayout")
controlsGrid.CellSize = UDim2.new(0.5, -4, 0, 28)
controlsGrid.CellPadding = UDim2.fromOffset(8, 4)
controlsGrid.FillDirectionMaxCells = 2
controlsGrid.SortOrder = Enum.SortOrder.LayoutOrder
controlsGrid.Parent = controlsPage

for index, pair in ipairs(CONTROLS_ROWS) do
	local cell = Instance.new("Frame")
	cell.Name = "Bind_" .. tostring(index)
	cell.LayoutOrder = index
	UITheme.stylePanel(cell, UITheme.Colors.SurfaceAlt, 6)
	cell.Parent = controlsPage

	local keyLbl = Instance.new("TextLabel")
	keyLbl.Size = UDim2.fromOffset(72, 16)
	keyLbl.Position = UDim2.fromOffset(0, 0)
	keyLbl.BackgroundTransparency = 1
	keyLbl.Text = pair[1]
	keyLbl.TextXAlignment = Enum.TextXAlignment.Left
	UITheme.styleText(keyLbl, 12, UITheme.Colors.Accent)
	keyLbl.Parent = cell

	local descLbl = Instance.new("TextLabel")
	descLbl.Size = UDim2.new(1, -76, 0, 16)
	descLbl.Position = UDim2.fromOffset(76, 0)
	descLbl.BackgroundTransparency = 1
	descLbl.Text = pair[2]
	descLbl.TextXAlignment = Enum.TextXAlignment.Left
	UITheme.styleText(descLbl, 12, UITheme.Colors.TextPrimary)
	descLbl.Parent = cell
end

-- Menu state & initial overview camera handling
local initialMode = false

local function applyOverviewCamera()
	if not initialMode then
		return
	end
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local mapFolder = Workspace:FindFirstChild("FNABKGraybox") or Workspace:FindFirstChild("FNABKMap")
	local spawnPart = if mapFolder then mapFolder:FindFirstChild("PlayerSpawn") else nil
	camera.CameraType = Enum.CameraType.Scriptable
	if spawnPart and spawnPart:IsA("BasePart") then
		local origin = spawnPart.Position
		camera.CFrame = CFrame.lookAt(origin + Vector3.new(26, 22, 34), origin + Vector3.new(0, 4, -18))
	else
		camera.CFrame = CFrame.lookAt(Vector3.new(30, 24, 38), Vector3.new(0, 4, 0))
	end
end

local function restoreGameplayCamera()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	camera.CameraType = Enum.CameraType.Custom
	local character = localPlayer.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid then
		camera.CameraSubject = humanoid
	end
end

local function closeMenu()
	if not backdrop.Visible then
		return
	end
	local wasInitial = initialMode
	initialMode = false
	UITheme.setModalVisible(card, false)
	backdrop.Visible = false
	if wasInitial then
		restoreGameplayCamera()
	end
end

local function openMenu(isInitial: boolean)
	initialMode = isInitial
	backdrop.BackgroundTransparency = if isInitial then 0.2 else 0.45
	primaryCtaButton.Text = if isInitial then "PLAY / ENTER CAMPUS" else "RESUME"
	backdrop.Visible = true
	UITheme.setModalVisible(card, true)
	if isInitial then
		applyOverviewCamera()
	end
end

primaryCtaButton.Activated:Connect(function()
	playUISound("UIConfirm")
	closeMenu()
end)

closeTopButton.Activated:Connect(function()
	playUISound("UIClick")
	closeMenu()
end)

menuButton.Activated:Connect(function()
	playUISound("UIClick")
	if backdrop.Visible then
		closeMenu()
	else
		openMenu(false)
	end
end)

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.F4 then
		playUISound("UIClick")
		if backdrop.Visible then
			closeMenu()
		else
			openMenu(false)
		end
	elseif input.KeyCode == Enum.KeyCode.Return and backdrop.Visible then
		playUISound("UIConfirm")
		closeMenu()
	end
end)

localPlayer:GetAttributeChangedSignal(ATTR_SHOW_MENU):Connect(function()
	if localPlayer:GetAttribute(ATTR_SHOW_MENU) == true then
		localPlayer:SetAttribute(ATTR_SHOW_MENU, false)
		openMenu(false)
	end
end)

Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	if initialMode and backdrop.Visible then
		applyOverviewCamera()
	end
end)

-- Dismiss initial menu immediately if the player takes damage while viewing it.
local healthConn: RBXScriptConnection? = nil
local function watchCharacterHealth(character: Model)
	if healthConn then
		healthConn:Disconnect()
		healthConn = nil
	end
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	local lastHealth = humanoid.Health
	healthConn = humanoid.HealthChanged:Connect(function(newHealth: number)
		if newHealth < lastHealth and initialMode and backdrop.Visible then
			closeMenu()
		end
		lastHealth = newHealth
	end)
end

if localPlayer.Character then
	task.spawn(watchCharacterHealth, localPlayer.Character)
end
localPlayer.CharacterAdded:Connect(watchCharacterHealth)

-- Initial launch check
local statusVal = if roundStatus and roundStatus:IsA("StringValue") then roundStatus.Value else ""
local shouldShowInitial = localPlayer:GetAttribute("FNABKSkipMenu") ~= true
	and localPlayer:GetAttribute("FNABKEliminated") ~= true
	and statusVal ~= "Won"
	and statusVal ~= "Lost"

if shouldShowInitial then
	openMenu(true)
end
