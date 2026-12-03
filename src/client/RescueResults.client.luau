--!strict
-- Group rescue & round-loss result display (SURV-11); the server supplies RescueResults or RoundLossReason.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local UITheme = require(sharedFolder:WaitForChild("UITheme"))
local GameConfig = require(sharedFolder:WaitForChild("GameConfig"))
local state = ReplicatedStorage:WaitForChild("FNABKRoundState")
local roundStatus = state:WaitForChild("RoundStatus") :: StringValue

local function playUIClick()
	local bus = SoundService:FindFirstChild("FNABKAudioBus")
	if bus and bus:IsA("BindableEvent") then
		bus:Fire("UIClick")
	end
end

local gui = UITheme.createScreenGui("FNABKRescueResults", 25)

local panel = Instance.new("Frame")
panel.Name = "ResultsPanel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(460, 270)
panel.Visible = false
UITheme.stylePanel(panel, UITheme.Colors.Surface, 14)
local constraint = Instance.new("UISizeConstraint")
constraint.MaxSize = Vector2.new(460, 300)
constraint.Parent = panel
panel.Parent = gui

local label = Instance.new("TextLabel")
label.Name = "Results"
label.Position = UDim2.fromOffset(0, 0)
label.Size = UDim2.new(1, 0, 1, -46)
label.BackgroundTransparency = 1
UITheme.styleText(label, 16, UITheme.Colors.TextPrimary)
label.Parent = panel

local returnToMenuButton = UITheme.createButton(
	panel,
	"ReturnToMenu",
	"RETURN TO MENU",
	UDim2.fromOffset(148, 34),
	UDim2.new(0.5, -138, 1, 0),
	Vector2.new(0.5, 1),
	UITheme.Colors.Accent
)
returnToMenuButton.Activated:Connect(function()
	playUIClick()
	panel.Visible = false
	Players.LocalPlayer:SetAttribute("FNABKShowMenu", true)
end)

local returnToLobbyButton = UITheme.createButton(
	panel,
	"ReturnToLobby",
	"RETURN TO LOBBY",
	UDim2.fromOffset(148, 34),
	UDim2.new(0.5, 16, 1, 0),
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
	playUIClick()
	local remotes = ReplicatedStorage:FindFirstChild("FNABKRemotes")
	local returnRemote = if remotes then remotes:FindFirstChild("ReturnToLobby") else nil
	if returnRemote and returnRemote:IsA("RemoteEvent") then
		returnRemote:FireServer()
	end
	local lobbyPlaceId = getLobbyPlaceId()
	if not RunService:IsStudio() and lobbyPlaceId > 0 then
		returnToLobbyButton.Text = "TELEPORTING..."
	else
		returnToLobbyButton.Text = "LOBBY (OFFLINE)"
		resetLobbyLabelSerial += 1
		local token = resetLobbyLabelSerial
		task.delay(2, function()
			if resetLobbyLabelSerial == token then
				returnToLobbyButton.Text = "RETURN TO LOBBY"
			end
		end)
	end
end)

local closeButton = UITheme.createButton(
	panel,
	"CloseResults",
	"CLOSE",
	UDim2.fromOffset(100, 34),
	UDim2.new(0.5, 146, 1, 0),
	Vector2.new(0.5, 1),
	UITheme.Colors.SurfaceAlt
)
closeButton.Activated:Connect(function()
	playUIClick()
	panel.Visible = false
end)

local LOSS_MESSAGES: { [string]: string } = {
	TeamDowned = "The whole team was downed.",
	Timeout = "The Day 5 signal deadline expired.",
	NoOneBoarded = "No one boarded the rescue helicopter.",
}

local function getSurvivalDay(): number
	local dayVal = state:FindFirstChild("SurvivalDay")
	if dayVal and dayVal:IsA("IntValue") then
		return math.max(1, dayVal.Value)
	end
	return 1
end

local function getLossReasonText(): string
	local lossVal = state:FindFirstChild("RoundLossReason")
	if lossVal and lossVal:IsA("StringValue") and lossVal.Value ~= "" then
		return LOSS_MESSAGES[lossVal.Value] or lossVal.Value
	end
	return "The team failed to extract."
end

local function buildPlayerSummaryRows(): { string }
	local rows: { string } = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local status = "Active"
		if player:GetAttribute("FNABKAboard") == true then
			status = "Aboard"
		elseif player:GetAttribute("FNABKEliminated") == true then
			status = "Eliminated"
		elseif player:GetAttribute("FNABKDowned") == true then
			status = "Downed"
		end
		table.insert(rows, player.DisplayName .. " — " .. status)
	end
	table.sort(rows)
	return rows
end

local activeFolder: Folder? = nil
local function renderResults()
	if roundStatus.Value == "Running" or roundStatus.Value == "Waiting" then
		panel.Visible = false
		return
	end

	local day = getSurvivalDay()
	local folder = activeFolder or state:FindFirstChild("RescueResults")
	if folder and folder:IsA("Folder") then
		local rows: { string } = {}
		for _, entry in ipairs(folder:GetChildren()) do
			if entry:IsA("StringValue") then
				local name = entry:GetAttribute("DisplayName")
				if typeof(name) == "string" then
					local outcome = if entry.Value == "LeftBehind" then "Left behind" else entry.Value
					table.insert(rows, name .. " — " .. outcome)
				end
			end
		end
		table.sort(rows)
		local groupRescued = folder:GetAttribute("GroupRescued") == true
		local header = if groupRescued then "GROUP RESCUE" else "NO ONE RESCUED"
		local body = if #rows > 0 then table.concat(rows, "\n") else "No survivors recorded."
		label.Text = string.format("%s\n\n%s\n\nSurvived to Day %d", header, body, day)
		label.TextColor3 = if groupRescued then Color3.fromRGB(140, 220, 180) else UITheme.Colors.Danger
		panel.Visible = true
		return
	end

	if roundStatus.Value == "Lost" then
		local reasonText = getLossReasonText()
		local playerRows = buildPlayerSummaryRows()
		local summary = if #playerRows > 0 then "\n\n" .. table.concat(playerRows, "\n") else ""
		label.Text = string.format("MISSION FAILED\n\n%s\nReached Day %d%s", reasonText, day, summary)
		label.TextColor3 = UITheme.Colors.Danger
		panel.Visible = true
	else
		panel.Visible = false
	end
end

roundStatus.Changed:Connect(renderResults)

local watchedValues: { [Instance]: boolean } = {}
local function watchStateChild(child: Instance)
	if child.Name == "RescueResults" and child:IsA("Folder") then
		activeFolder = child
		local function watchEntry(entry: Instance)
			entry:GetAttributeChangedSignal("DisplayName"):Connect(renderResults)
			if entry:IsA("StringValue") then
				entry.Changed:Connect(renderResults)
			end
			renderResults()
		end
		child.ChildAdded:Connect(watchEntry)
		child.ChildRemoved:Connect(renderResults)
		child:GetAttributeChangedSignal("GroupRescued"):Connect(renderResults)
		for _, entry in ipairs(child:GetChildren()) do
			watchEntry(entry)
		end
		renderResults()
	elseif (child.Name == "RoundLossReason" and child:IsA("StringValue"))
		or (child.Name == "SurvivalDay" and child:IsA("IntValue"))
	then
		if not watchedValues[child] then
			watchedValues[child] = true
			(child :: StringValue | IntValue).Changed:Connect(renderResults)
			renderResults()
		end
	end
end

state.ChildAdded:Connect(watchStateChild)
for _, child in ipairs(state:GetChildren()) do
	watchStateChild(child)
end
renderResults()
