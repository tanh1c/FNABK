--!strict
-- Night Watch Lobby HUD, Squad Browser, Pad Countdown Bar, and Deployment Overlay.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("FNABKShared")
local UITheme = require(Shared:WaitForChild("UITheme"))

local Remotes = ReplicatedStorage:WaitForChild("FNABKLobbyRemotes")
local ActionRemote = Remotes:WaitForChild("LobbyAction") :: RemoteEvent
local StateRemote = Remotes:WaitForChild("LobbyState") :: RemoteEvent

local localPlayer = Players.LocalPlayer
local gui = UITheme.createScreenGui("FNABKLobbyHUD", 20)

type TabName = "Public" | "MySquad" | "JoinCode"

local currentTab: TabName = "Public"
local currentSync: { [string]: any } = {
	publicRooms = {},
	myRoom = nil,
	pads = {},
}
local selectedPrivacy = "Public"
local selectedMaxPlayers = 4
local isModalOpen = false
local toastToken = 0

-- Top-right HUD Toggle Button: SQUADS [L] (avoids top-left CoreGui Menu/Chat overlap)
local toggleButton = UITheme.createButton(
	gui,
	"SquadsToggleButton",
	"SQUADS [L]",
	UDim2.fromOffset(168, 44),
	UDim2.new(1, -18, 0, 18),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)
UITheme.addCornerBrackets(toggleButton, UITheme.Colors.Accent, 8)

-- Status Toast (Top-Center)
local toastLabel = UITheme.createLabel(
	gui,
	"LobbyToast",
	UDim2.fromOffset(480, 42),
	UDim2.new(0.5, 0, 0, 18),
	Vector2.new(0.5, 0),
	15
)
toastLabel.Visible = false

local function showToast(message: string, isError: boolean?)
	toastToken += 1
	local token = toastToken
	toastLabel.Text = message
	toastLabel.TextColor3 = if isError then UITheme.Colors.Danger else UITheme.Colors.AccentGlow
	local stroke = toastLabel:FindFirstChild("PanelStroke")
	if stroke and stroke:IsA("UIStroke") then
		stroke.Color = if isError then UITheme.Colors.Danger else UITheme.Colors.Accent
	end
	toastLabel.Visible = true
	task.delay(4, function()
		if toastToken == token then
			toastLabel.Visible = false
		end
	end)
end

-- Bottom-Center Pad Countdown Bar (with Leader START NOW & LEAVE)
local padBar = Instance.new("Frame")
padBar.Name = "PadCountdownBar"
padBar.AnchorPoint = Vector2.new(0.5, 1)
padBar.Position = UDim2.new(0.5, 0, 1, -22)
padBar.Size = UDim2.fromOffset(580, 56)
padBar.Visible = false
UITheme.stylePanel(padBar, UITheme.Colors.SurfaceDeep, 10)
UITheme.addCornerBrackets(padBar, UITheme.Colors.Warning, 8)
padBar.Parent = gui

local padBarLabel = Instance.new("TextLabel")
padBarLabel.Name = "PadBarText"
padBarLabel.Position = UDim2.fromOffset(4, 0)
padBarLabel.Size = UDim2.new(1, -236, 1, 0)
padBarLabel.BackgroundTransparency = 1
padBarLabel.TextXAlignment = Enum.TextXAlignment.Left
padBarLabel.Text = "DEPARTURE PAD — LAUNCHING IN 15s"
UITheme.styleText(padBarLabel, 14, UITheme.Colors.Warning)
padBarLabel.Parent = padBar

local padStartBtn = UITheme.createButton(
	padBar,
	"PadStartNowButton",
	"START NOW",
	UDim2.fromOffset(124, 36),
	UDim2.new(1, -96, 0.5, 0),
	Vector2.new(1, 0.5),
	UITheme.Colors.Accent
)
padStartBtn.Visible = false
padStartBtn.Activated:Connect(function()
	ActionRemote:FireServer({ action = "LaunchRoom" })
end)

local padLeaveBtn = UITheme.createButton(
	padBar,
	"PadLeaveButton",
	"LEAVE",
	UDim2.fromOffset(88, 36),
	UDim2.fromScale(1, 0.5),
	Vector2.new(1, 0.5),
	UITheme.Colors.Danger
)
padLeaveBtn.Activated:Connect(function()
	ActionRemote:FireServer({ action = "LeaveRoom" })
end)

-- Full-screen Deploying Overlay
local deployOverlay = Instance.new("Frame")
deployOverlay.Name = "DeployingOverlay"
deployOverlay:SetAttribute("NoResponsiveScale", true)
deployOverlay.Size = UDim2.fromScale(1, 1)
deployOverlay.BackgroundColor3 = UITheme.Colors.SurfaceDeep
deployOverlay.BackgroundTransparency = 0.08
deployOverlay.BorderSizePixel = 0
deployOverlay.ZIndex = 50
deployOverlay.Visible = false
deployOverlay.Parent = gui

local deployTitle = Instance.new("TextLabel")
deployTitle.AnchorPoint = Vector2.new(0.5, 0.5)
deployTitle.Position = UDim2.fromScale(0.5, 0.46)
deployTitle.Size = UDim2.fromOffset(560, 56)
deployTitle.BackgroundTransparency = 1
deployTitle.ZIndex = 51
deployTitle.Text = "Deploying to HCMUT Campus..."
UITheme.styleText(deployTitle, 30, UITheme.Colors.AccentGlow)
deployTitle.Parent = deployOverlay

local deploySub = Instance.new("TextLabel")
deploySub.AnchorPoint = Vector2.new(0.5, 0.5)
deploySub.Position = UDim2.fromScale(0.5, 0.54)
deploySub.Size = UDim2.fromOffset(480, 32)
deploySub.BackgroundTransparency = 1
deploySub.ZIndex = 51
deploySub.Text = "Locking squad roster and reserving server instance..."
UITheme.styleText(deploySub, 16, UITheme.Colors.TextMuted)
deploySub.Parent = deployOverlay

-- Main Squad Browser Modal
local modal = Instance.new("Frame")
modal.Name = "SquadBrowserModal"
modal.AnchorPoint = Vector2.new(0.5, 0.5)
modal.Position = UDim2.fromScale(0.5, 0.5)
modal.Size = UDim2.fromOffset(660, 460)
modal.Visible = false
UITheme.stylePanel(modal, UITheme.Colors.Surface, 16)
UITheme.addCornerBrackets(modal, UITheme.Colors.Accent, 12)
modal.Parent = gui

-- Header Row
local headerLabel = Instance.new("TextLabel")
headerLabel.Size = UDim2.new(1, -44, 0, 34)
headerLabel.Position = UDim2.fromOffset(0, 0)
headerLabel.BackgroundTransparency = 1
headerLabel.TextXAlignment = Enum.TextXAlignment.Left
headerLabel.Text = "HCMUT NIGHT WATCH — SQUAD DEPLOYMENT"
UITheme.styleText(headerLabel, 18, UITheme.Colors.AccentGlow)
headerLabel.Parent = modal

local closeBtn = UITheme.createButton(
	modal,
	"CloseButton",
	"X",
	UDim2.fromOffset(34, 34),
	UDim2.fromScale(1, 0),
	Vector2.new(1, 0),
	UITheme.Colors.SurfaceAlt
)

-- Tab Bar
local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, 0, 0, 38)
tabBar.Position = UDim2.fromOffset(0, 44)
tabBar.BackgroundTransparency = 1
tabBar.Parent = modal

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 8)
tabLayout.Parent = tabBar

local tabButtons: { [TabName]: TextButton } = {}
local tabSpecs: { { key: TabName, label: string } } = {
	{ key = "Public", label = "OPEN SQUADS" },
	{ key = "MySquad", label = "MY SQUAD" },
	{ key = "JoinCode", label = "JOIN CODE" },
}
for _, spec in ipairs(tabSpecs) do
	local btn = UITheme.createButton(
		tabBar,
		"Tab_" .. spec.key,
		spec.label,
		UDim2.new(0.32, 0, 1, 0),
		UDim2.fromOffset(0, 0),
		Vector2.new(0, 0),
		UITheme.Colors.SurfaceAlt
	)
	tabButtons[spec.key] = btn
end

-- Content Container
local contentFrame = Instance.new("Frame")
contentFrame.Size = UDim2.new(1, 0, 1, -94)
contentFrame.Position = UDim2.fromOffset(0, 94)
contentFrame.BackgroundTransparency = 1
contentFrame.Parent = modal

local publicPanel = Instance.new("ScrollingFrame")
publicPanel.Name = "PublicSquadsPanel"
publicPanel.Size = UDim2.fromScale(1, 1)
publicPanel.BackgroundTransparency = 1
publicPanel.BorderSizePixel = 0
publicPanel.ScrollBarThickness = 6
publicPanel.AutomaticCanvasSize = Enum.AutomaticSize.Y
publicPanel.CanvasSize = UDim2.fromOffset(0, 0)
publicPanel.Parent = contentFrame

local publicLayout = Instance.new("UIListLayout")
publicLayout.Padding = UDim.new(0, 8)
publicLayout.Parent = publicPanel

local mySquadPanel = Instance.new("Frame")
mySquadPanel.Name = "MySquadPanel"
mySquadPanel.Size = UDim2.fromScale(1, 1)
mySquadPanel.BackgroundTransparency = 1
mySquadPanel.Visible = false
mySquadPanel.Parent = contentFrame

local joinCodePanel = Instance.new("Frame")
joinCodePanel.Name = "JoinCodePanel"
joinCodePanel.Size = UDim2.fromScale(1, 1)
joinCodePanel.BackgroundTransparency = 1
joinCodePanel.Visible = false
joinCodePanel.Parent = contentFrame

-- Join Code Panel Contents
local joinPromptLabel = Instance.new("TextLabel")
joinPromptLabel.Size = UDim2.new(1, 0, 0, 32)
joinPromptLabel.Position = UDim2.fromOffset(0, 24)
joinPromptLabel.BackgroundTransparency = 1
joinPromptLabel.Text = "ENTER PRIVATE SQUAD CODE (SAME SERVER ONLY)"
UITheme.styleText(joinPromptLabel, 16, UITheme.Colors.TextMuted)
joinPromptLabel.Parent = joinCodePanel

local codeInput = Instance.new("TextBox")
codeInput.Name = "CodeInput"
codeInput.AnchorPoint = Vector2.new(0.5, 0)
codeInput.Position = UDim2.new(0.5, 0, 0, 74)
codeInput.Size = UDim2.fromOffset(260, 48)
codeInput.PlaceholderText = "BK-XXXX"
codeInput.Text = ""
codeInput.ClearTextOnFocus = false
UITheme.stylePanel(codeInput, UITheme.Colors.SurfaceDeep, 8)
codeInput.Font = UITheme.Font
codeInput.TextSize = 22
codeInput.TextColor3 = UITheme.Colors.AccentGlow
codeInput.Parent = joinCodePanel

local joinByCodeBtn = UITheme.createButton(
	joinCodePanel,
	"JoinByCodeButton",
	"JOIN SQUAD",
	UDim2.fromOffset(200, 44),
	UDim2.new(0.5, 0, 0, 142),
	Vector2.new(0.5, 0),
	UITheme.Colors.Accent
)
joinByCodeBtn.Activated:Connect(function()
	ActionRemote:FireServer({
		action = "JoinByCode",
		code = codeInput.Text,
	})
end)

local function clearChildrenExceptLayout(parent: Instance)
	for _, child in ipairs(parent:GetChildren()) do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
end

local function updateTabButtons()
	for key, btn in pairs(tabButtons) do
		local color = if key == currentTab then UITheme.Colors.Accent else UITheme.Colors.SurfaceAlt
		UITheme.styleButton(btn, color)
	end
	publicPanel.Visible = (currentTab == "Public")
	mySquadPanel.Visible = (currentTab == "MySquad")
	joinCodePanel.Visible = (currentTab == "JoinCode")
end

local function renderPublicRooms()
	clearChildrenExceptLayout(publicPanel)
	local rooms = currentSync.publicRooms or {}
	if #rooms == 0 then
		local empty = Instance.new("TextLabel")
		empty.Size = UDim2.new(1, 0, 0, 56)
		empty.BackgroundTransparency = 1
		empty.Text = "No open public squads right now. Create one in MY SQUAD or step onto a Departure Pad."
		UITheme.styleText(empty, 15, UITheme.Colors.TextMuted)
		empty.Parent = publicPanel
		return
	end

	for _, room in ipairs(rooms) do
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -8, 0, 56)
		UITheme.stylePanel(row, UITheme.Colors.SurfaceAlt, 10)
		row.Parent = publicPanel

		local info = Instance.new("TextLabel")
		info.Size = UDim2.new(1, -120, 1, 0)
		info.BackgroundTransparency = 1
		info.TextXAlignment = Enum.TextXAlignment.Left
		local padTag = if room.padIndex then (" | PAD " .. tostring(room.padIndex)) else ""
		local privTag = if room.privacy == "Friends" then " [FRIENDS]" else ""
		info.Text = string.format("%s%s%s  (%d/%d)", room.title, privTag, padTag, room.memberCount, room.maxPlayers)
		UITheme.styleText(info, 15, UITheme.Colors.TextPrimary)
		info.Parent = row

		local joinBtn = UITheme.createButton(
			row,
			"JoinBtn",
			"JOIN",
			UDim2.fromOffset(96, 36),
			UDim2.fromScale(1, 0.5),
			Vector2.new(1, 0.5),
			UITheme.Colors.Accent
		)
		joinBtn.Activated:Connect(function()
			ActionRemote:FireServer({
				action = "JoinRoom",
				roomId = room.id,
			})
		end)
	end
end

local function renderMySquad()
	for _, child in ipairs(mySquadPanel:GetChildren()) do
		child:Destroy()
	end

	local myRoom = currentSync.myRoom
	if not myRoom then
		-- Create Squad Form
		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(1, 0, 0, 30)
		title.BackgroundTransparency = 1
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.Text = "CREATE A NEW SQUAD"
		UITheme.styleText(title, 17, UITheme.Colors.AccentGlow)
		title.Parent = mySquadPanel

		local privLabel = Instance.new("TextLabel")
		privLabel.Position = UDim2.fromOffset(0, 44)
		privLabel.Size = UDim2.fromOffset(140, 34)
		privLabel.BackgroundTransparency = 1
		privLabel.TextXAlignment = Enum.TextXAlignment.Left
		privLabel.Text = "PRIVACY:"
		UITheme.styleText(privLabel, 15, UITheme.Colors.TextMuted)
		privLabel.Parent = mySquadPanel

		local privOptions = { "Public", "Friends", "Private" }
		for idx, opt in ipairs(privOptions) do
			local color = if selectedPrivacy == opt then UITheme.Colors.Accent else UITheme.Colors.SurfaceAlt
			local btn = UITheme.createButton(
				mySquadPanel,
				"Privacy_" .. opt,
				string.upper(opt),
				UDim2.fromOffset(120, 36),
				UDim2.fromOffset(150 + (idx - 1) * 130, 43),
				Vector2.new(0, 0),
				color
			)
			btn.Activated:Connect(function()
				selectedPrivacy = opt
				renderMySquad()
			end)
		end

		local sizeLabel = Instance.new("TextLabel")
		sizeLabel.Position = UDim2.fromOffset(0, 98)
		sizeLabel.Size = UDim2.fromOffset(140, 34)
		sizeLabel.BackgroundTransparency = 1
		sizeLabel.TextXAlignment = Enum.TextXAlignment.Left
		sizeLabel.Text = "MAX PLAYERS:"
		UITheme.styleText(sizeLabel, 15, UITheme.Colors.TextMuted)
		sizeLabel.Parent = mySquadPanel

		for sizeOpt = 1, 4 do
			local color = if selectedMaxPlayers == sizeOpt then UITheme.Colors.Accent else UITheme.Colors.SurfaceAlt
			local btn = UITheme.createButton(
				mySquadPanel,
				"Max_" .. tostring(sizeOpt),
				tostring(sizeOpt),
				UDim2.fromOffset(64, 36),
				UDim2.fromOffset(150 + (sizeOpt - 1) * 74, 97),
				Vector2.new(0, 0),
				color
			)
			btn.Activated:Connect(function()
				selectedMaxPlayers = sizeOpt
				renderMySquad()
			end)
		end

		local createBtn = UITheme.createButton(
			mySquadPanel,
			"CreateSquadButton",
			"CREATE SQUAD",
			UDim2.fromOffset(220, 46),
			UDim2.fromOffset(0, 162),
			Vector2.new(0, 0),
			UITheme.Colors.Accent
		)
		createBtn.Activated:Connect(function()
			ActionRemote:FireServer({
				action = "CreateRoom",
				privacy = selectedPrivacy,
				maxPlayers = selectedMaxPlayers,
			})
		end)
		return
	end

	-- Active Squad Roster View
	local isHost = (myRoom.hostUserId == localPlayer.UserId)
	local padText = if myRoom.padIndex then (" | PAD " .. tostring(myRoom.padIndex)) else ""
	local codeText = if myRoom.privacy == "Private" then ("PRIVATE CODE: " .. myRoom.code .. "  |  ") else ""
	local roomHeader = Instance.new("TextLabel")
	roomHeader.Size = UDim2.new(1, 0, 0, 32)
	roomHeader.BackgroundTransparency = 1
	roomHeader.TextXAlignment = Enum.TextXAlignment.Left
	roomHeader.Text = string.format(
		"%s%s SQUAD%s  |  %d/%d",
		codeText,
		string.upper(myRoom.privacy),
		padText,
		#myRoom.members,
		myRoom.maxPlayers
	)
	UITheme.styleText(roomHeader, 16, UITheme.Colors.AccentGlow)
	roomHeader.Parent = mySquadPanel

	local rosterList = Instance.new("ScrollingFrame")
	rosterList.Position = UDim2.fromOffset(0, 40)
	rosterList.Size = UDim2.new(1, 0, 1, -104)
	rosterList.BackgroundTransparency = 1
	rosterList.BorderSizePixel = 0
	rosterList.ScrollBarThickness = 5
	rosterList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	rosterList.CanvasSize = UDim2.fromOffset(0, 0)
	rosterList.Parent = mySquadPanel

	local rosterLayout = Instance.new("UIListLayout")
	rosterLayout.Padding = UDim.new(0, 6)
	rosterLayout.Parent = rosterList

	local allReady = true
	local localMemberReady = false
	for _, member in ipairs(myRoom.members) do
		if not member.ready then
			allReady = false
		end
		if member.userId == localPlayer.UserId then
			localMemberReady = member.ready
		end

		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -6, 0, 46)
		UITheme.stylePanel(row, UITheme.Colors.SurfaceAlt, 8)
		row.Parent = rosterList

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Size = UDim2.new(0.52, 0, 1, 0)
		nameLabel.BackgroundTransparency = 1
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.Text = member.displayName
		UITheme.styleText(nameLabel, 15, UITheme.Colors.TextPrimary)
		nameLabel.Parent = row

		if member.userId == myRoom.hostUserId then
			local hostBadge = UITheme.createLabel(
				row,
				"HostBadge",
				UDim2.fromOffset(64, 26),
				UDim2.new(0.55, 0, 0.5, 0),
				Vector2.new(0, 0.5),
				12
			)
			hostBadge.Text = "LEADER"
			hostBadge.TextColor3 = UITheme.Colors.Warning
		end

		local readyBadge = UITheme.createLabel(
			row,
			"ReadyBadge",
			UDim2.fromOffset(74, 26),
			UDim2.new(0.70, 0, 0.5, 0),
			Vector2.new(0, 0.5),
			12
		)
		readyBadge.Text = if member.ready then "READY" else "WAIT"
		readyBadge.TextColor3 = if member.ready then UITheme.Colors.FoodGreen else UITheme.Colors.TextMuted

		if isHost and member.userId ~= localPlayer.UserId and myRoom.status == "Waiting" then
			local kickBtn = UITheme.createButton(
				row,
				"KickButton",
				"KICK",
				UDim2.fromOffset(68, 28),
				UDim2.fromScale(1, 0.5),
				Vector2.new(1, 0.5),
				UITheme.Colors.Danger
			)
			kickBtn.Activated:Connect(function()
				ActionRemote:FireServer({
					action = "KickMember",
					targetUserId = member.userId,
				})
			end)
		end
	end

	-- Footer Action Buttons
	local footer = Instance.new("Frame")
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.fromScale(0, 1)
	footer.Size = UDim2.new(1, 0, 0, 48)
	footer.BackgroundTransparency = 1
	footer.Parent = mySquadPanel

	local leaveBtn = UITheme.createButton(
		footer,
		"LeaveButton",
		"LEAVE",
		UDim2.fromOffset(120, 42),
		UDim2.fromOffset(0, 3),
		Vector2.new(0, 0),
		UITheme.Colors.Danger
	)
	leaveBtn.Activated:Connect(function()
		ActionRemote:FireServer({ action = "LeaveRoom" })
	end)

	if not isHost then
		local readyBtn = UITheme.createButton(
			footer,
			"ReadyButton",
			if localMemberReady then "UNREADY" else "READY",
			UDim2.fromOffset(140, 42),
			UDim2.fromScale(1, 0),
			Vector2.new(1, 0),
			if localMemberReady then UITheme.Colors.Warning else UITheme.Colors.Accent
		)
		readyBtn.Activated:Connect(function()
			ActionRemote:FireServer({
				action = "SetReady",
				ready = not localMemberReady,
			})
		end)
	else
		local canStart = myRoom.status == "Waiting" and #myRoom.members >= 1
		local launchBtn = UITheme.createButton(
			footer,
			"LaunchButton",
			if myRoom.status == "Launching" then "LAUNCHING..." else "START NOW",
			UDim2.fromOffset(170, 42),
			UDim2.fromScale(1, 0),
			Vector2.new(1, 0),
			if canStart then UITheme.Colors.Accent else UITheme.Colors.SurfaceAlt
		)
		launchBtn.Active = canStart
		launchBtn.Activated:Connect(function()
			if canStart then
				ActionRemote:FireServer({ action = "LaunchRoom" })
			end
		end)
	end
end

local function refreshUI()
	updateTabButtons()
	renderPublicRooms()
	renderMySquad()

	local myRoom = currentSync.myRoom
	if myRoom and myRoom.padIndex and myRoom.countdownRemaining ~= nil and myRoom.status == "Waiting" then
		local isLeader = (myRoom.hostUserId == localPlayer.UserId)
		local prefix = if isLeader then "LEADER • " else ""
		padBarLabel.Text = string.format(
			"%sPAD %d (%d/%d) — %ds",
			prefix,
			myRoom.padIndex,
			#myRoom.members,
			myRoom.maxPlayers,
			myRoom.countdownRemaining
		)
		padStartBtn.Visible = isLeader
		padBar.Visible = true
	else
		padStartBtn.Visible = false
		padBar.Visible = false
	end

	if myRoom and myRoom.status == "Launching" then
		deployOverlay.Visible = true
	end
end

for key, btn in pairs(tabButtons) do
	btn.Activated:Connect(function()
		currentTab = key
		updateTabButtons()
	end)
end

local function setModalOpen(open: boolean)
	isModalOpen = open
	UITheme.setModalVisible(modal, open)
end

toggleButton.Activated:Connect(function()
	setModalOpen(not isModalOpen)
end)

closeBtn.Activated:Connect(function()
	setModalOpen(false)
end)

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or UserInputService:GetFocusedTextBox() ~= nil then
		return
	end
	if input.KeyCode == Enum.KeyCode.L then
		setModalOpen(not isModalOpen)
	end
end)

StateRemote.OnClientEvent:Connect(function(payload: unknown)
	if type(payload) ~= "table" then
		return
	end
	local data = payload :: { [string]: any }
	if data.kind == "Sync" then
		currentSync = data
		refreshUI()
	elseif data.kind == "Toast" then
		if type(data.message) == "string" then
			showToast(data.message, data.isError == true)
		end
	elseif data.kind == "Deploying" then
		deployOverlay.Visible = (data.deploying == true)
	elseif data.kind == "DryRunLaunched" then
		deployOverlay.Visible = false
		if type(data.message) == "string" then
			showToast(data.message, false)
		end
	end
end)

ActionRemote:FireServer({ action = "RequestSync" })
