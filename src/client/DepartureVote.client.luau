--!strict
-- Temporary departure controls; the server decides eligibility and results.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("UITheme"))
local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("FNABKRemotes"):WaitForChild("DepartureVote") :: RemoteEvent

local gui = UITheme.createScreenGui("FNABKDepartureVote", 13)
local frame = Instance.new("Frame")
frame.Name = "DepartureVote"
frame.Size = UDim2.fromOffset(390, 176)
frame.Position = UDim2.new(0.5, 0, 1, -158)
frame.AnchorPoint = Vector2.new(0.5, 1)
frame.Visible = false
UITheme.stylePanel(frame, UITheme.Colors.Surface, 10)
frame.Parent = gui

local text = Instance.new("TextLabel")
text.Name = "Prompt"
text.Size = UDim2.new(1, 0, 0, 106)
text.Position = UDim2.fromOffset(0, 0)
text.BackgroundTransparency = 1
UITheme.styleText(text, 16, UITheme.Colors.TextPrimary)
text.Parent = frame

local function createActionButton(name: string, labelText: string, x: number, color: Color3, callback: () -> ()): TextButton
	local b = UITheme.createButton(
		frame,
		name,
		labelText,
		UDim2.fromOffset(116, 36),
		UDim2.new(0, x, 1, 0),
		Vector2.new(0, 1),
		color
	)
	b.Activated:Connect(callback)
	return b
end

local mode = ""
local open: TextButton
local no: TextButton
local withdraw: TextButton

open = createActionButton("PrimaryAction", "Depart", 0, UITheme.Colors.Accent, function()
	if mode == "idle" then
		remote:FireServer("Warning")
	elseif mode == "warning" then
		remote:FireServer("Start")
	elseif mode == "vote" then
		remote:FireServer("Vote", true)
	end
end)

no = createActionButton("SecondaryAction", "No", 127, UITheme.Colors.Danger, function()
	if mode == "vote" then
		remote:FireServer("Vote", false)
	else
		remote:FireServer("CancelWarning")
		mode = "idle"
		text.Text = "Ready to depart?"
		open.Text = "Depart"
		no.Visible = false
	end
end)

withdraw = createActionButton("WithdrawAction", "Withdraw", 254, UITheme.Colors.SurfaceAlt, function()
	if mode == "vote" then
		remote:FireServer("Vote", "withdraw")
	end
end)

local function refresh()
	frame.Visible = player:GetAttribute("FNABKAboard") == true
	if not frame.Visible then
		mode = ""
	else
		mode = "idle"
		text.Text = "Ready to depart?"
		open.Text = "Depart"
	end
	no.Visible = false
	withdraw.Visible = false
end

player:GetAttributeChangedSignal("FNABKAboard"):Connect(refresh)
refresh()

remote.OnClientEvent:Connect(function(event, payload)
	if event == "Warning" and frame.Visible then
		mode = "warning"
		text.Text = "LEFT BEHIND:\n" .. (if #payload == 0 then "Nobody" else table.concat(payload, "\n"))
		open.Text = "Confirm"
		no.Text = "Cancel"
		no.Visible = true
	elseif event == "Roster" and mode == "warning" then
		text.Text = "LEFT BEHIND:\n" .. (if #payload == 0 then "Nobody" else table.concat(payload, "\n"))
	elseif event == "Started" and frame.Visible then
		mode = "vote"
		text.Text = "Depart now? Vote closes in 10 seconds."
		open.Text = "Yes"
		no.Text = "No"
		no.Visible = true
		withdraw.Visible = true
	elseif event == "Canceled" and frame.Visible then
		mode = "idle"
		text.Text = "Vote ended or canceled."
		open.Text = "Depart"
		no.Visible = false
		withdraw.Visible = false
	end
end)
