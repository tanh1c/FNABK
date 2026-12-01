--!strict
-- SURV-12 client audio controller: SoundGroup hierarchy, live volume/accessibility attributes,
-- dynamic day/night ambient bed, 3D firearm cue routing, and combat/survival audio cues.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local sharedFolder = ReplicatedStorage:WaitForChild("FNABKShared")
local AudioCatalog = require(sharedFolder:WaitForChild("AudioCatalog"))

local function ensureSoundGroup(parent: Instance, name: string): SoundGroup
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("SoundGroup") then
		return existing
	end
	local group = Instance.new("SoundGroup")
	group.Name = name
	group.Parent = parent
	return group
end

local function ensureBindableEvent(parent: Instance, name: string): BindableEvent
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("BindableEvent") then
		return existing
	end
	local event = Instance.new("BindableEvent")
	event.Name = name
	event.Parent = parent
	return event
end

local masterGroup = ensureSoundGroup(SoundService, AudioCatalog.GROUPS.Master)
local sfxGroup = ensureSoundGroup(masterGroup, AudioCatalog.GROUPS.SFX)
local ambienceGroup = ensureSoundGroup(masterGroup, AudioCatalog.GROUPS.Ambience)
local uiGroup = ensureSoundGroup(masterGroup, AudioCatalog.GROUPS.UI)
local audioBus = ensureBindableEvent(SoundService, "FNABKAudioBus")

local ATTR_MASTER = "FNABKMasterVolume"
local ATTR_SFX = "FNABKSFXVolume"
local ATTR_AMBIENCE = "FNABKAmbienceVolume"
local ATTR_REDUCED_FLASH = "FNABKReducedFlash"

if localPlayer:GetAttribute(ATTR_MASTER) == nil then
	localPlayer:SetAttribute(ATTR_MASTER, AudioCatalog.DEFAULTS.masterVolume)
end
if localPlayer:GetAttribute(ATTR_SFX) == nil then
	localPlayer:SetAttribute(ATTR_SFX, AudioCatalog.DEFAULTS.sfxVolume)
end
if localPlayer:GetAttribute(ATTR_AMBIENCE) == nil then
	localPlayer:SetAttribute(ATTR_AMBIENCE, AudioCatalog.DEFAULTS.ambienceVolume)
end
if localPlayer:GetAttribute(ATTR_REDUCED_FLASH) == nil then
	localPlayer:SetAttribute(ATTR_REDUCED_FLASH, AudioCatalog.DEFAULTS.reducedFlash)
end

local function readVolumeAttr(attrName: string, fallback: number): number
	local value = localPlayer:GetAttribute(attrName)
	if type(value) == "number" and value == value then
		return math.clamp(value, 0, 1)
	end
	return fallback
end

local function syncVolumes()
	masterGroup.Volume = readVolumeAttr(ATTR_MASTER, AudioCatalog.DEFAULTS.masterVolume)
	local sfxVol = readVolumeAttr(ATTR_SFX, AudioCatalog.DEFAULTS.sfxVolume)
	sfxGroup.Volume = sfxVol
	uiGroup.Volume = sfxVol
	ambienceGroup.Volume = readVolumeAttr(ATTR_AMBIENCE, AudioCatalog.DEFAULTS.ambienceVolume)
end

syncVolumes()
localPlayer:GetAttributeChangedSignal(ATTR_MASTER):Connect(syncVolumes)
localPlayer:GetAttributeChangedSignal(ATTR_SFX):Connect(syncVolumes)
localPlayer:GetAttributeChangedSignal(ATTR_AMBIENCE):Connect(syncVolumes)

local function resolveGroup(groupName: AudioCatalog.SoundGroupName): SoundGroup
	if groupName == "Ambience" then
		return ambienceGroup
	elseif groupName == "UI" then
		return uiGroup
	end
	return sfxGroup
end

local function playCue(cueId: string, volumeScale: number?)
	local cue = AudioCatalog.get(cueId)
	if not cue then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = "Cue_" .. cueId
	sound.SoundId = cue.soundId
	sound.Volume = math.clamp(cue.volume * (volumeScale or 1), 0, 1)
	sound.PlaybackSpeed = cue.playbackSpeed
	sound.SoundGroup = resolveGroup(cue.group)
	sound.Parent = SoundService

	sound.Ended:Once(function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
	task.delay(8, function()
		if sound.Parent then
			sound:Destroy()
		end
	end)
	sound:Play()
end

audioBus.Event:Connect(function(cueId: unknown)
	if type(cueId) == "string" then
		playCue(cueId)
	end
end)

-- Route 3D positional firearm cues spawned in Workspace into FNABKSFX.
local function routeFirearmCue(instance: Instance)
	if instance:IsA("Sound") and instance.Name == "FirearmCue" then
		instance.SoundGroup = sfxGroup
	end
end

for _, desc in ipairs(Workspace:GetDescendants()) do
	routeFirearmCue(desc)
end
Workspace.DescendantAdded:Connect(routeFirearmCue)

-- Looped ambient bed crossfaded by SurvivalPhase / Lighting.ClockTime.
local function createAmbienceLayer(cueId: string): (Sound?, number)
	local cue = AudioCatalog.get(cueId)
	if not cue then
		return nil, 0
	end
	local existing = ambienceGroup:FindFirstChild(cueId)
	local sound = if existing and existing:IsA("Sound") then existing else Instance.new("Sound")
	sound.Name = cueId
	sound.SoundId = cue.soundId
	sound.PlaybackSpeed = cue.playbackSpeed
	sound.Looped = true
	sound.Volume = 0
	sound.SoundGroup = ambienceGroup
	sound.Parent = ambienceGroup
	if not sound.IsPlaying then
		sound:Play()
	end
	return sound, cue.volume
end

local ambienceDay, dayTargetVol = createAmbienceLayer("AmbienceDay")
local ambienceNight, nightTargetVol = createAmbienceLayer("AmbienceNight")
local ambienceNightLayer, nightLayerTargetVol = createAmbienceLayer("AmbienceNightLayer")

local survivalPhaseRef: StringValue? = nil

local function isNightPhase(): boolean
	if survivalPhaseRef and survivalPhaseRef.Parent then
		if survivalPhaseRef.Value == "Night" then
			return true
		elseif survivalPhaseRef.Value == "Day" then
			return false
		end
	end
	local clockTime = Lighting.ClockTime
	return clockTime >= 18 or clockTime < 6
end

local function stepVolume(sound: Sound?, target: number, alpha: number)
	if not sound then
		return
	end
	sound.Volume = sound.Volume + (target - sound.Volume) * alpha
end

-- Remote and round-state listeners (non-blocking).
task.spawn(function()
	local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState", 30)
	if roundState then
		local phaseVal = roundState:WaitForChild("SurvivalPhase", 15)
		if phaseVal and phaseVal:IsA("StringValue") then
			survivalPhaseRef = phaseVal
		end
		local roundStatus = roundState:WaitForChild("RoundStatus", 15)
		if roundStatus and roundStatus:IsA("StringValue") then
			roundStatus.Changed:Connect(function(newStatus: string)
				if newStatus == "Won" then
					playCue("RoundWon")
				elseif newStatus == "Lost" then
					playCue("RoundLost")
				end
			end)
		end
	end
end)

task.spawn(function()
	local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes", 30)
	if not remotes then
		return
	end

	local function hookRemote(name: string, handler: (...any) -> ())
		local remote = remotes:WaitForChild(name, 15)
		if remote and remote:IsA("RemoteEvent") then
			remote.OnClientEvent:Connect(handler)
		end
	end

	hookRemote("AttackFeedback", function(code: unknown)
		if code == "Hit" then
			playCue("BatonHit")
		elseif code == "Defeated" then
			playCue("EnemyDefeated")
		elseif code == "Miss" then
			playCue("BatonMiss")
		elseif code == "WrongfulHit" then
			playCue("WrongfulHit")
		end
	end)

	hookRemote("MedkitFeedback", function(code: unknown)
		if code == "Hit" then
			playCue("BatonHit")
		elseif code == "Defeated" then
			playCue("EnemyDefeated")
		elseif code == "WrongfulHit" then
			playCue("WrongfulHit")
		elseif code == "MedkitPickedUp" or code == "SupplyPickedUp" or code == "QuestComplete" then
			playCue("Pickup")
		elseif code == "MedkitUsed" then
			playCue("MedkitUse")
		elseif code == "MedkitRejected" or code == "MedkitFull" or code == "MedkitNoItem" then
			playCue("UIError")
		end
	end)

	hookRemote("UVFeedback", function(code: unknown)
		if code == "UVStunned" then
			playCue("UVStun")
		end
	end)

	hookRemote("ScannerFeedback", function(code: unknown)
		if code == "ScanStarted" then
			playCue("ScanStart")
		elseif code == "ScanAnomaly" then
			playCue("ScanAnomaly")
		elseif code == "ScanClear" then
			playCue("ScanClear")
		end
	end)

	hookRemote("ReviveFeedback", function(code: unknown)
		if code == "ReviveSuccess" or code == "YouWereRevived" then
			playCue("Revive")
		end
	end)

	hookRemote("BaseNotice", function(code: unknown)
		if code == "Confirmed" then
			playCue("BaseConfirmed")
		elseif code == "Proposed" or code == "Ready" then
			playCue("BaseNotice")
		end
	end)
end)

-- Character health, low-HP heartbeat, and equipped firearm reload cues.
local FIREARM_NAMES: { [string]: boolean } = {
	Pistol = true,
	Rifle = true,
	Shotgun = true,
}

local charConnections: { RBXScriptConnection } = {}
local toolConnections: { [Instance]: RBXScriptConnection } = {}
local activeHumanoid: Humanoid? = nil
local lastHurtTime = 0
local lastHeartbeatTime = 0

local function clearCharacterBindings()
	for _, conn in ipairs(charConnections) do
		conn:Disconnect()
	end
	table.clear(charConnections)
	for _, conn in pairs(toolConnections) do
		conn:Disconnect()
	end
	table.clear(toolConnections)
	activeHumanoid = nil
end

local function attachTool(instance: Instance)
	if not instance:IsA("Tool") or not FIREARM_NAMES[instance.Name] then
		return
	end
	if toolConnections[instance] then
		return
	end
	toolConnections[instance] = instance:GetAttributeChangedSignal("Reloading"):Connect(function()
		if instance:GetAttribute("Reloading") == true then
			playCue("ReloadTick")
		end
	end)
end

local function bindCharacter(character: Model)
	clearCharacterBindings()

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		local waited = character:WaitForChild("Humanoid", 10)
		if waited and waited:IsA("Humanoid") then
			humanoid = waited
		end
	end
	if localPlayer.Character ~= character then
		return
	end

	if humanoid then
		activeHumanoid = humanoid
		local lastHealth = humanoid.Health
		table.insert(
			charConnections,
			humanoid.HealthChanged:Connect(function(newHealth: number)
				if newHealth < lastHealth then
					local now = os.clock()
					if now - lastHurtTime >= 0.35 then
						lastHurtTime = now
						playCue("PlayerHurt")
					end
				end
				lastHealth = newHealth
			end)
		)
	end

	for _, child in ipairs(character:GetChildren()) do
		attachTool(child)
	end
	table.insert(charConnections, character.ChildAdded:Connect(attachTool))
	table.insert(
		charConnections,
		character.ChildRemoved:Connect(function(child: Instance)
			local conn = toolConnections[child]
			if conn then
				conn:Disconnect()
				toolConnections[child] = nil
			end
		end)
	)
end

if localPlayer.Character then
	task.spawn(bindCharacter, localPlayer.Character)
end
localPlayer.CharacterAdded:Connect(bindCharacter)
localPlayer.CharacterRemoving:Connect(clearCharacterBindings)

RunService.Heartbeat:Connect(function(dt: number)
	local alpha = math.clamp(dt * 1.5, 0, 1)
	local night = isNightPhase()
	stepVolume(ambienceDay, if night then 0 else dayTargetVol, alpha)
	stepVolume(ambienceNight, if night then nightTargetVol else 0, alpha)
	stepVolume(ambienceNightLayer, if night then nightLayerTargetVol else 0, alpha)

	local humanoid = activeHumanoid
	if humanoid and humanoid.Parent and humanoid.Health > 0 and humanoid.Health <= 30 then
		if localPlayer:GetAttribute("FNABKDowned") ~= true and localPlayer:GetAttribute("FNABKEliminated") ~= true then
			local now = os.clock()
			if now - lastHeartbeatTime >= 1.1 then
				lastHeartbeatTime = now
				local reduced = localPlayer:GetAttribute(ATTR_REDUCED_FLASH) == true
				playCue("Heartbeat", if reduced then 0.45 else 1)
			end
		end
	end
end)
