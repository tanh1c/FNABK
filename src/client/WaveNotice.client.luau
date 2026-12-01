--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UITheme = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("UITheme"))

local remote = ReplicatedStorage:WaitForChild("FNABKRemotes"):WaitForChild("WaveNotice") :: RemoteEvent
local gui = UITheme.createScreenGui("FNABKWaveNotice", 8)

local text = UITheme.createLabel(
	gui,
	"Message",
	UDim2.fromOffset(420, 34),
	UDim2.new(0.5, 0, 0, 82),
	Vector2.new(0.5, 0),
	15
)
text.BackgroundColor3 = UITheme.Colors.Danger
text.Visible = false

local sound = Instance.new("Sound")
sound.Name = "WarningSound"
sound.SoundId = "rbxasset://sounds//metal2.mp3"
sound.Volume = 0.4
-- ponytail: built-in metal strike is a temporary warning cue; replace after audio review.
sound.Parent = gui

local generation = 0
remote.OnClientEvent:Connect(function(message: string, kind: string?)
	generation += 1
	local current = generation
	text.Text = message
	text.BackgroundColor3 = if kind == "Warning" or kind == "MachineAlert" or kind == "CreatureAlert"
		then UITheme.Colors.Danger
		else UITheme.Colors.SurfaceAlt
	text.Visible = true
	if kind == "Warning" or kind == "MachineAlert" or kind == "CreatureAlert" then
		sound.PlaybackSpeed = if kind == "MachineAlert" then 1.5 elseif kind == "CreatureAlert" then 0.7 else 1
		sound:Play()
	end
	task.delay(5, function()
		if generation == current then
			text.Visible = false
		end
	end)
end)
