--!strict
-- SURV-03/04: display the server's group announcement and host confirmation.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UITheme = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("UITheme"))

local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
local notice = remotes:WaitForChild("BaseNotice") :: RemoteEvent
local confirm = remotes:WaitForChild("BaseConfirm") :: RemoteEvent
local player = Players.LocalPlayer

local gui = UITheme.createScreenGui("FNABKBaseNotice", 9)

local label = UITheme.createLabel(
	gui,
	"Notice",
	UDim2.fromOffset(440, 50),
	UDim2.new(0.5, 0, 0, 122),
	Vector2.new(0.5, 0),
	15
)
label.Visible = false

local confirmButton = UITheme.createButton(
	gui,
	"ConfirmBase",
	"CONFIRM BASE",
	UDim2.fromOffset(170, 34),
	UDim2.new(0.5, -6, 0, 176),
	Vector2.new(1, 0),
	UITheme.Colors.Accent
)
confirmButton.Visible = false

local declineButton = UITheme.createButton(
	gui,
	"DeclineBase",
	"DECLINE",
	UDim2.fromOffset(140, 34),
	UDim2.new(0.5, 6, 0, 176),
	Vector2.new(0, 0),
	UITheme.Colors.Danger
)
declineButton.Visible = false

local current: number? = nil
local version = 0

local function setHostButtonsVisible(visible: boolean)
	confirmButton.Visible = visible
	declineButton.Visible = visible
end

confirmButton.Activated:Connect(function()
	if current then
		confirm:FireServer(current)
	end
end)

declineButton.Activated:Connect(function()
	if current then
		confirm:FireServer(current, "Decline")
	end
end)

notice.OnClientEvent:Connect(function(code: string, building: string?, id: number?, host: number?)
	if code == "Pending" then
		return
	end
	version += 1
	local thisVersion = version
	setHostButtonsVisible(false)
	if code == "Proposed" then
		current = id
		label.Text = "Proposed base: " .. (building or "") .. " — host confirmation in 10s"
		label.BackgroundColor3 = UITheme.Colors.Surface
	elseif code == "Ready" then
		current = id
		label.Text = "Proposed base: " .. (building or "") .. " — awaiting host"
		label.BackgroundColor3 = UITheme.Colors.SurfaceAlt
		setHostButtonsVisible(host == player.UserId)
	elseif code == "Confirmed" then
		current = nil
		label.Text = "Active base: " .. (building or "")
		label.BackgroundColor3 = UITheme.Colors.Accent
	elseif code == "Canceled" then
		current = nil
		label.Text = "Base proposal canceled"
		label.BackgroundColor3 = UITheme.Colors.Warning
	elseif code == "Unavailable" then
		label.Text = "Host is unavailable"
		label.BackgroundColor3 = UITheme.Colors.Danger
	else
		return
	end
	label.Visible = true
	if code ~= "Proposed" and code ~= "Ready" then
		task.delay(4, function()
			if version == thisVersion then
				label.Visible = false
			end
		end)
	end
end)
