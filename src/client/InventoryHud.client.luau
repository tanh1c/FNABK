--!strict
-- SURV-05: display only the server's private inventory summary.
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local UITheme = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("UITheme"))
local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
local snapshot = remotes:WaitForChild("InventorySnapshot") :: RemoteEvent
local sync = remotes:WaitForChild("InventorySync") :: RemoteEvent
local consume = remotes:WaitForChild("ConsumeRequest") :: RemoteEvent
local share = remotes:WaitForChild("ShareRequest") :: RemoteEvent
local shareFeedback = remotes:WaitForChild("ShareFeedback") :: RemoteEvent
local storageRemote = remotes:WaitForChild("BaseStorage") :: RemoteEvent
local player = Players.LocalPlayer

local gui = UITheme.createScreenGui("FNABKInventory", 20)

-- Top-Right inventory toggle button (aligned with Trust/Medkit/Controls stack).
local button = UITheme.createButton(
	gui,
	"InventoryToggle",
	"INVENTORY [TAB/B]",
	UDim2.fromOffset(196, 32),
	UDim2.new(1, -12, 0, 128),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)

-- Inventory modal (centered alone; shifts left when StoragePanel opens so both fit under 1030px).
local panel = Instance.new("Frame")
panel.Name = "InventoryPanel"
panel.Size = UDim2.fromOffset(360, 292)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Visible = false
UITheme.stylePanel(panel, UITheme.Colors.Surface)
panel.Parent = gui

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -82, 0, 38)
title.Position = UDim2.fromOffset(10, 4)
title.BackgroundTransparency = 1
title.Text = "INVENTORY  |  TAB / B"
title.TextXAlignment = Enum.TextXAlignment.Left
UITheme.styleText(title, 16, UITheme.Colors.TextPrimary)
title.Parent = panel

local closeInventory = UITheme.createButton(
	panel,
	"CloseInventory",
	"CLOSE",
	UDim2.fromOffset(66, 28),
	UDim2.new(1, -10, 0, 8),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)

-- Storage modal (opens beside InventoryPanel; anchored at center for symmetric responsive layout).
local storagePanel = Instance.new("Frame")
storagePanel.Name = "StoragePanel"
storagePanel.Size = UDim2.fromOffset(310, 424)
storagePanel.Position = UDim2.new(0.5, 185, 0.5, 0)
storagePanel.AnchorPoint = Vector2.new(0.5, 0.5)
storagePanel.Visible = false
UITheme.stylePanel(storagePanel, UITheme.Colors.SurfaceAlt)
storagePanel.Parent = gui

local storageTitle = Instance.new("TextLabel")
storageTitle.Size = UDim2.new(1, -20, 0, 36)
storageTitle.Position = UDim2.fromOffset(10, 4)
storageTitle.BackgroundTransparency = 1
UITheme.styleText(storageTitle, 15, UITheme.Colors.TextPrimary)
storageTitle.Parent = storagePanel

local cells: { TextButton } = {}
local kinds: { [number]: string? } = {}
local emptyAmmo: { [number]: boolean } = {}
local revision: number? = nil
local sharing = false
local storageName: string? = nil
local storageRev: number? = nil
local storing = false

local function updateModalLayout()
	if storagePanel.Visible then
		panel.Position = UDim2.new(0.5, -185, 0.5, 0)
		storagePanel.Position = UDim2.new(0.5, 185, 0.5, 0)
	else
		panel.Position = UDim2.fromScale(0.5, 0.5)
	end
end

local storageCells: { TextButton } = {}
for i = 1, 16 do
	local cell = Instance.new("TextButton")
	cell.Size = UDim2.fromOffset(68, 64)
	cell.Position = UDim2.fromOffset(10 + ((i - 1) % 4) * 74, 44 + math.floor((i - 1) / 4) * 70)
	cell.Text = "EMPTY"
	UITheme.styleButton(cell, UITheme.Colors.Surface)
	UITheme.styleText(cell, 12, UITheme.Colors.TextPrimary)
	cell.Parent = storagePanel
	cell.Activated:Connect(function()
		if storageName and storageRev then
			storageRemote:FireServer("Take", storageName, i, storageRev)
		end
	end)
	storageCells[i] = cell
end

local deposit = UITheme.createButton(
	storagePanel,
	"Deposit",
	"DEPOSIT: SELECT ITEM",
	UDim2.fromOffset(214, 36),
	UDim2.fromOffset(10, 328),
	Vector2.new(0, 0),
	UITheme.Colors.Accent
)

local closeStorage = UITheme.createButton(
	storagePanel,
	"Close",
	"CLOSE",
	UDim2.fromOffset(70, 36),
	UDim2.fromOffset(230, 328),
	Vector2.new(0, 0),
	UITheme.Colors.Danger
)
closeStorage.Activated:Connect(function()
	storagePanel.Visible = false
	storageName = nil
	storageRev = nil
	storing = false
	deposit.Text = "DEPOSIT: SELECT ITEM"
	updateModalLayout()
end)

local upgrade = UITheme.createButton(
	storagePanel,
	"Upgrade",
	"EXPAND STORAGE: 2 SCRAP",
	UDim2.fromOffset(290, 36),
	UDim2.fromOffset(10, 374),
	Vector2.new(0, 0),
	UITheme.Colors.Warning
)
upgrade.Activated:Connect(function()
	if storageName and revision then
		storageRemote:FireServer("Upgrade", storageName, 0, revision)
	end
end)

storageRemote.OnClientEvent:Connect(function(action, name, slots, newRevision, upgraded)
	if action ~= "Open" and (action ~= "Update" or not storagePanel.Visible or storageName ~= name) then
		return
	end
	storageName = name
	storageRev = newRevision
	storagePanel.Visible = true
	panel.Visible = true
	updateModalLayout()
	storageTitle.Text = tostring(name) .. " STORAGE"
	upgrade.Text = if upgraded then "STORAGE EXPANDED" else "EXPAND STORAGE: 2 SCRAP"
	for i, cell in ipairs(storageCells) do
		local slot = slots[i]
		cell.Visible = i <= 8 or upgraded
		cell.Text = if slot then slot.kind .. " x" .. tostring(slot.count) else "EMPTY"
	end
end)

local shareButton = UITheme.createButton(
	panel,
	"Share",
	"GIVE ITEM",
	UDim2.fromOffset(136, 36),
	UDim2.fromOffset(10, 232),
	Vector2.new(0, 0),
	UITheme.Colors.Accent
)

local shareStatus = Instance.new("TextLabel")
shareStatus.Position = UDim2.fromOffset(154, 228)
shareStatus.Size = UDim2.fromOffset(196, 46)
shareStatus.BackgroundTransparency = 1
shareStatus.TextXAlignment = Enum.TextXAlignment.Left
shareStatus.Text = ""
UITheme.styleText(shareStatus, 12, UITheme.Colors.TextMuted)
shareStatus.Parent = panel

local function resetModes()
	sharing = false
	storing = false
	shareButton.Text = "GIVE ITEM"
	shareStatus.Text = ""
	deposit.Text = "DEPOSIT: SELECT ITEM"
end

local function closeAll()
	panel.Visible = false
	storagePanel.Visible = false
	storageName = nil
	storageRev = nil
	resetModes()
	updateModalLayout()
end

local function toggle()
	if panel.Visible then
		closeAll()
	else
		panel.Visible = true
		updateModalLayout()
		sync:FireServer()
	end
end
button.Activated:Connect(toggle)
closeInventory.Activated:Connect(closeAll)

deposit.Activated:Connect(function()
	storing = not storing
	if storing then
		sharing = false
		shareButton.Text = "GIVE ITEM"
		shareStatus.Text = ""
	end
	deposit.Text = if storing then "SELECT INVENTORY ITEM" else "DEPOSIT: SELECT ITEM"
end)

-- Bottom-Center ActionNotice (Y=1, -114, H=34) above CombatFeedback and Spectate.
local notice = UITheme.createLabel(
	gui,
	"ActionNotice",
	UDim2.fromOffset(450, 34),
	UDim2.new(0.5, 0, 1, -114),
	Vector2.new(0.5, 1),
	15
)
notice.Visible = false
local noticeVersion = 0

shareButton.Activated:Connect(function()
	sharing = not sharing
	if sharing then
		storing = false
		deposit.Text = "DEPOSIT: SELECT ITEM"
	end
	shareButton.Text = if sharing then "CANCEL GIVE" else "GIVE ITEM"
	shareStatus.Text = if sharing then "Select an item; nearest teammate receives one." else ""
end)

shareFeedback.OnClientEvent:Connect(function(message: string)
	shareStatus.Text = message
	noticeVersion += 1
	local version = noticeVersion
	notice.Text = message
	notice.Visible = true
	task.delay(3, function()
		if noticeVersion == version then
			notice.Visible = false
		end
	end)
end)

for i = 1, 8 do
	local cell = Instance.new("TextButton")
	cell.Position = UDim2.fromOffset(10 + ((i - 1) % 4) * 86, 46 + math.floor((i - 1) / 4) * 88)
	cell.Size = UDim2.fromOffset(80, 80)
	cell.Text = "EMPTY"
	UITheme.styleButton(cell, UITheme.Colors.SurfaceAlt)
	UITheme.styleText(cell, 13, UITheme.Colors.TextPrimary)
	cell.Parent = panel
	cell.Activated:Connect(function()
		local kind = kinds[i]
		if not kind then
			return
		end
		if storing and storageName and revision then
			storageRemote:FireServer("Deposit", storageName, i, revision)
			storing = false
			deposit.Text = "DEPOSIT: SELECT ITEM"
		elseif sharing then
			if revision then
				share:FireServer(i, kind, revision)
			end
			sharing = false
			shareButton.Text = "GIVE ITEM"
		elseif emptyAmmo[i] and revision then
			consume:FireServer("DiscardEmptyAmmo", i, revision)
		elseif kind == "Food" or kind == "Water" or kind == "Cloth" or kind == "Bandage" then
			consume:FireServer(kind)
		end
	end)
	cells[i] = cell
end

snapshot.OnClientEvent:Connect(function(slots, newRevision: number)
	revision = newRevision
	for i, cell in ipairs(cells) do
		local slot = slots[i]
		kinds[i] = if slot then slot.kind else nil
		emptyAmmo[i] = slot ~= nil and type(slot.empty) == "number" and slot.empty > 0
		cell.Text = if slot
			then string.format(
				"%s\n× %d%s",
				slot.kind,
				slot.count,
				if emptyAmmo[i]
					then "\nDISCARD EMPTY"
					elseif slot.kind == "Cloth" then "\nCRAFT"
					elseif slot.kind == "Bandage" then "\nUSE"
					else ""
			)
			else "EMPTY"
	end
end)

-- Bottom-Left NeedsLabel (Y=1, -90, H=30, W=230), stacked above StaminaStatus and HealthStatus.
local needsLabel = UITheme.createLabel(
	gui,
	"NeedsLabel",
	UDim2.fromOffset(230, 30),
	UDim2.new(0, 12, 1, -90),
	Vector2.new(0, 1),
	14
)

local function refreshNeeds()
	local foodRaw = player:GetAttribute("FNABKFood")
	local waterRaw = player:GetAttribute("FNABKWater")
	local food = if typeof(foodRaw) == "number" then foodRaw else 100
	local water = if typeof(waterRaw) == "number" then waterRaw else 100
	-- ponytail: fixed 20-point warning threshold; tune after survival playtesting.
	needsLabel.Text = string.format(
		"FOOD %d%s  |  WATER %d%s",
		math.floor(food),
		if food <= 20 then " LOW" else "",
		math.floor(water),
		if water <= 20 then " LOW" else ""
	)
	needsLabel.TextColor3 = if food <= 20 or water <= 20 then UITheme.Colors.Warning else UITheme.Colors.TextPrimary
end
player:GetAttributeChangedSignal("FNABKFood"):Connect(refreshNeeds)
player:GetAttributeChangedSignal("FNABKWater"):Connect(refreshNeeds)
refreshNeeds()

ContextActionService:BindActionAtPriority("FNABKInventoryToggle", function(_, state)
	if UserInputService:GetFocusedTextBox() then
		return Enum.ContextActionResult.Pass
	end
	if state == Enum.UserInputState.Begin then
		toggle()
	end
	return Enum.ContextActionResult.Sink
end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.Tab, Enum.KeyCode.B)

sync:FireServer()
