--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local AudioCatalog = require(sharedFolder:WaitForChild("AudioCatalog"))
local UITheme = require(sharedFolder:WaitForChild("UITheme"))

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

local defaultCue = AudioCatalog.get("WaveWarning")
local sound = Instance.new("Sound")
sound.Name = "WarningSound"
sound.SoundId = if defaultCue then defaultCue.soundId else ""
sound.Volume = if defaultCue then defaultCue.volume else 0.45
sound.PlaybackSpeed = if defaultCue then defaultCue.playbackSpeed else 1
sound.Parent = gui

task.spawn(function()
	local master = SoundService:WaitForChild(AudioCatalog.GROUPS.Master, 10)
	if master then
		local sfx = master:WaitForChild(AudioCatalog.GROUPS.SFX, 10)
		if sfx and sfx:IsA("SoundGroup") then
			sound.SoundGroup = sfx
		end
	end
end)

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
		local cueId = if kind == "MachineAlert"
			then "MachineAlert"
			elseif kind == "CreatureAlert" then "CreatureAlert"
			else "WaveWarning"
		local cue = AudioCatalog.get(cueId)
		if cue then
			sound.SoundId = cue.soundId
			sound.Volume = cue.volume
			sound.PlaybackSpeed = cue.playbackSpeed
		end
		sound:Play()
	end
	task.delay(5, function()
		if generation == current then
			text.Visible = false
		end
	end)
end)
