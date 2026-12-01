--!strict
-- Squad / Party status HUD (DisplayOrder = 5), positioned on the left below the round header.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("UITheme"))

local localPlayer = Players.LocalPlayer
local gui = UITheme.createScreenGui("FNABKPartyHud", 5)

local PANEL_WIDTH = 208
local HEADER_HEIGHT = 26
local ROW_STRIDE = 34
local MAX_SQUAD_ROWS = 4

local panel = Instance.new("Frame")
panel.Name = "PartyPanel"
panel.AnchorPoint = Vector2.new(0, 0)
panel.Position = UDim2.new(0, 12, 0, 168)
panel.Size = UDim2.fromOffset(PANEL_WIDTH, HEADER_HEIGHT + ROW_STRIDE)
UITheme.stylePanel(panel, UITheme.Colors.Surface, 6)
UITheme.addCornerBrackets(panel, UITheme.Colors.Accent, 7)
panel.Parent = gui

local squadIcon = UITheme.createIcon(panel, "Squad", 13, UITheme.Colors.AccentGlow)
squadIcon.Position = UDim2.fromOffset(0, 1)

local headerLabel = Instance.new("TextLabel")
headerLabel.Name = "Header"
headerLabel.Position = UDim2.fromOffset(17, 0)
headerLabel.Size = UDim2.new(1, -17, 0, 14)
headerLabel.BackgroundTransparency = 1
headerLabel.Text = "SQUAD (1/4)"
headerLabel.TextXAlignment = Enum.TextXAlignment.Left
UITheme.styleText(headerLabel, 11, UITheme.Colors.TextMuted)
headerLabel.Parent = panel

local rowsContainer = Instance.new("Frame")
rowsContainer.Name = "Rows"
rowsContainer.Position = UDim2.fromOffset(0, 16)
rowsContainer.Size = UDim2.new(1, 0, 1, -16)
rowsContainer.BackgroundTransparency = 1
rowsContainer.Parent = panel

local rowsLayout = Instance.new("UIListLayout")
rowsLayout.Padding = UDim.new(0, 4)
rowsLayout.SortOrder = Enum.SortOrder.LayoutOrder
rowsLayout.Parent = rowsContainer

type RowEntry = {
	frame: Frame,
	dot: Frame,
	nameLabel: TextLabel,
	statusLabel: TextLabel,
	hpFill: Frame,
}

local rowEntries: { RowEntry } = {}
for i = 1, MAX_SQUAD_ROWS do
	local rowFrame = Instance.new("Frame")
	rowFrame.Name = "Member_" .. tostring(i)
	rowFrame.Size = UDim2.new(1, 0, 0, 30)
	rowFrame.LayoutOrder = i
	rowFrame.Visible = false
	UITheme.stylePanel(rowFrame, UITheme.Colors.SurfaceAlt, 4)
	rowFrame.Parent = rowsContainer

	local statusDot = Instance.new("Frame")
	statusDot.Name = "StatusDot"
	statusDot.Position = UDim2.fromOffset(0, 4)
	statusDot.Size = UDim2.fromOffset(6, 6)
	statusDot.BackgroundColor3 = UITheme.Colors.FoodGreen
	statusDot.BorderSizePixel = 0
	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = statusDot
	statusDot.Parent = rowFrame

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "Name"
	nameLabel.Position = UDim2.fromOffset(10, 0)
	nameLabel.Size = UDim2.new(1, -82, 0, 15)
	nameLabel.BackgroundTransparency = 1
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	UITheme.styleText(nameLabel, 11, UITheme.Colors.TextPrimary)
	nameLabel.Parent = rowFrame

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "Status"
	statusLabel.AnchorPoint = Vector2.new(1, 0)
	statusLabel.Position = UDim2.new(1, 0, 0, 0)
	statusLabel.Size = UDim2.fromOffset(68, 15)
	statusLabel.BackgroundTransparency = 1
	statusLabel.TextXAlignment = Enum.TextXAlignment.Right
	UITheme.styleText(statusLabel, 10, UITheme.Colors.TextMuted)
	statusLabel.Parent = rowFrame

	local hpTrack = Instance.new("Frame")
	hpTrack.Name = "HPTrack"
	hpTrack.Position = UDim2.fromOffset(0, 17)
	hpTrack.Size = UDim2.new(1, 0, 0, 4)
	hpTrack.BackgroundColor3 = UITheme.Colors.Surface
	hpTrack.BorderSizePixel = 0
	hpTrack.Parent = rowFrame

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 2)
	trackCorner.Parent = hpTrack

	local hpFill = Instance.new("Frame")
	hpFill.Name = "HPFill"
	hpFill.Size = UDim2.fromScale(1, 1)
	hpFill.BackgroundColor3 = UITheme.Colors.Accent
	hpFill.BorderSizePixel = 0
	hpFill.Parent = hpTrack

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 2)
	fillCorner.Parent = hpFill

	table.insert(rowEntries, {
		frame = rowFrame,
		dot = statusDot,
		nameLabel = nameLabel,
		statusLabel = statusLabel,
		hpFill = hpFill,
	})
end

local function getSortedSquad(): { Player }
	local others: { Player } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= localPlayer then
			table.insert(others, player)
		end
	end
	table.sort(others, function(a: Player, b: Player): boolean
		return a.Name < b.Name
	end)

	local squad: { Player } = {}
	if localPlayer then
		table.insert(squad, localPlayer)
	end
	for _, player in ipairs(others) do
		if #squad >= MAX_SQUAD_ROWS then
			break
		end
		table.insert(squad, player)
	end
	return squad
end

local function refreshSquad()
	local squad = getSortedSquad()
	local rowCount = math.max(1, #squad)
	headerLabel.Text = string.format("SQUAD (%d/%d)", #squad, MAX_SQUAD_ROWS)
	panel.Size = UDim2.fromOffset(PANEL_WIDTH, HEADER_HEIGHT + ROW_STRIDE * rowCount)

	for i = 1, MAX_SQUAD_ROWS do
		local entry = rowEntries[i]
		local player = squad[i]
		if not player then
			entry.frame.Visible = false
			continue
		end

		entry.frame.Visible = true
		local display = player.DisplayName
		if player == localPlayer then
			display = display .. " (YOU)"
		end
		entry.nameLabel.Text = display

		local isAboard = player:GetAttribute("FNABKAboard") == true
		local isEliminated = player:GetAttribute("FNABKEliminated") == true
		local isDowned = player:GetAttribute("FNABKDowned") == true

		local character = player.Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		local hp = if humanoid then math.max(0, humanoid.Health) else 0
		local maxHp = if humanoid and humanoid.MaxHealth > 0 then humanoid.MaxHealth else 100
		local ratio = math.clamp(hp / maxHp, 0, 1)

		local barColor: Color3
		if ratio > 0.6 then
			barColor = UITheme.Colors.Accent
		elseif ratio >= 0.3 then
			barColor = UITheme.Colors.Warning
		else
			barColor = UITheme.Colors.Danger
		end

		if isAboard then
			entry.dot.BackgroundColor3 = UITheme.Colors.Accent
			entry.statusLabel.Text = "ABOARD"
			entry.statusLabel.TextColor3 = Color3.fromRGB(140, 220, 180)
			entry.hpFill.BackgroundColor3 = barColor
			entry.hpFill.Size = UDim2.fromScale(ratio, 1)
		elseif isEliminated then
			entry.dot.BackgroundColor3 = UITheme.Colors.Danger
			entry.statusLabel.Text = "ELIMINATED"
			entry.statusLabel.TextColor3 = UITheme.Colors.Danger
			entry.hpFill.BackgroundColor3 = UITheme.Colors.Danger
			entry.hpFill.Size = UDim2.fromScale(0, 1)
		elseif isDowned then
			entry.dot.BackgroundColor3 = UITheme.Colors.Warning
			entry.statusLabel.Text = "DOWNED"
			entry.statusLabel.TextColor3 = UITheme.Colors.Warning
			entry.hpFill.BackgroundColor3 = UITheme.Colors.Danger
			entry.hpFill.Size = UDim2.fromScale(ratio, 1)
		else
			entry.dot.BackgroundColor3 = UITheme.Colors.FoodGreen
			entry.statusLabel.Text = string.format("%d HP", math.round(hp))
			entry.statusLabel.TextColor3 = UITheme.Colors.TextMuted
			entry.hpFill.BackgroundColor3 = barColor
			entry.hpFill.Size = UDim2.fromScale(ratio, 1)
		end
	end
end

local playerConnections: { [Player]: { RBXScriptConnection } } = {}
local characterConnections: { [Player]: { RBXScriptConnection } } = {}

local function disconnectList(list: { RBXScriptConnection }?)
	if not list then
		return
	end
	for _, conn in ipairs(list) do
		conn:Disconnect()
	end
end

local function bindCharacter(player: Player, character: Model)
	disconnectList(characterConnections[player])
	local conns: { RBXScriptConnection } = {}
	characterConnections[player] = conns

	local function attachHumanoid(hum: Humanoid)
		table.insert(conns, hum.HealthChanged:Connect(refreshSquad))
		table.insert(conns, hum:GetPropertyChangedSignal("MaxHealth"):Connect(refreshSquad))
		refreshSquad()
	end

	local existingHum = character:FindFirstChildOfClass("Humanoid")
	if existingHum then
		attachHumanoid(existingHum)
	else
		table.insert(
			conns,
			character.ChildAdded:Connect(function(child: Instance)
				if child:IsA("Humanoid") then
					attachHumanoid(child)
				end
			end)
		)
	end
	refreshSquad()
end

local function watchPlayer(player: Player)
	disconnectList(playerConnections[player])
	local conns: { RBXScriptConnection } = {}
	playerConnections[player] = conns

	table.insert(conns, player:GetAttributeChangedSignal("FNABKDowned"):Connect(refreshSquad))
	table.insert(conns, player:GetAttributeChangedSignal("FNABKEliminated"):Connect(refreshSquad))
	table.insert(conns, player:GetAttributeChangedSignal("FNABKAboard"):Connect(refreshSquad))
	table.insert(conns, player:GetPropertyChangedSignal("DisplayName"):Connect(refreshSquad))
	table.insert(
		conns,
		player.CharacterAdded:Connect(function(character: Model)
			bindCharacter(player, character)
		end)
	)

	if player.Character then
		bindCharacter(player, player.Character)
	end
	refreshSquad()
end

local function unwatchPlayer(player: Player)
	disconnectList(characterConnections[player])
	characterConnections[player] = nil
	disconnectList(playerConnections[player])
	playerConnections[player] = nil
	refreshSquad()
end

for _, player in ipairs(Players:GetPlayers()) do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)
Players.PlayerRemoving:Connect(unwatchPlayer)
refreshSquad()
