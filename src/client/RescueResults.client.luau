--!strict
-- Provisional group result display (SURV-11); the server supplies the roster.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("UITheme"))
local state = ReplicatedStorage:WaitForChild("FNABKRoundState")
local roundStatus = state:WaitForChild("RoundStatus") :: StringValue

local gui = UITheme.createScreenGui("FNABKRescueResults", 20)

local panel = Instance.new("Frame")
panel.Name = "ResultsPanel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(440, 230)
panel.Visible = false
UITheme.stylePanel(panel, UITheme.Colors.Surface, 12)
local constraint = Instance.new("UISizeConstraint")
constraint.MaxSize = Vector2.new(440, 260)
constraint.Parent = panel
panel.Parent = gui

local label = Instance.new("TextLabel")
label.Name = "Results"
label.Position = UDim2.fromOffset(0, 0)
label.Size = UDim2.new(1, 0, 1, -44)
label.BackgroundTransparency = 1
UITheme.styleText(label, 18, UITheme.Colors.TextPrimary)
label.Parent = panel

local closeButton = UITheme.createButton(
	panel,
	"CloseResults",
	"CLOSE",
	UDim2.fromOffset(120, 34),
	UDim2.new(0.5, 0, 1, 0),
	Vector2.new(0.5, 1),
	UITheme.Colors.SurfaceAlt
)
closeButton.Activated:Connect(function()
	panel.Visible = false
end)

local activeRefresh: (() -> ())? = nil
local function onRoundStatusChanged()
	if roundStatus.Value == "Running" or roundStatus.Value == "Waiting" then
		panel.Visible = false
	elseif activeRefresh then
		activeRefresh()
	end
end
roundStatus.Changed:Connect(onRoundStatusChanged)

local function show(folder: Instance)
	if folder.Name ~= "RescueResults" or not folder:IsA("Folder") then
		return
	end
	local function refresh()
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
		label.Text = (if groupRescued then "GROUP RESCUE" else "NO ONE RESCUED")
			.. "\n\n"
			.. table.concat(rows, "\n")
		label.TextColor3 = if groupRescued then Color3.fromRGB(140, 220, 180) else UITheme.Colors.Danger
		panel.Visible = roundStatus.Value ~= "Running" and roundStatus.Value ~= "Waiting"
	end
	activeRefresh = refresh
	local function watch(entry: Instance)
		entry:GetAttributeChangedSignal("DisplayName"):Connect(refresh)
		if entry:IsA("StringValue") then
			entry.Changed:Connect(refresh)
		end
		refresh()
	end
	folder.ChildAdded:Connect(watch)
	folder.ChildRemoved:Connect(refresh)
	folder:GetAttributeChangedSignal("GroupRescued"):Connect(refresh)
	for _, entry in ipairs(folder:GetChildren()) do
		watch(entry)
	end
	refresh()
end

state.ChildAdded:Connect(show)
local existing = state:FindFirstChild("RescueResults")
if existing then
	show(existing)
end
