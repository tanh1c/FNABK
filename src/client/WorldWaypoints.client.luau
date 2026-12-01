--!strict
-- Lightweight 3D BillboardGui waypoints for downed teammates, active base, and helipad extraction.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")
local shared = ReplicatedStorage:WaitForChild("FNABKShared")
local UITheme = require(shared:WaitForChild("UITheme"))

local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState")
local survivalPhase = roundState:WaitForChild("SurvivalPhase") :: StringValue
local activeBaseValue = roundState:FindFirstChild("ActiveBase")

local existingFolder = playerGui:FindFirstChild("FNABKWorldWaypoints")
if existingFolder then
	existingFolder:Destroy()
end

local waypointsFolder = Instance.new("Folder")
waypointsFolder.Name = "FNABKWorldWaypoints"
waypointsFolder.Parent = playerGui

type WaypointEntry = {
	billboard: BillboardGui,
	label: TextLabel,
}

local function createWaypoint(name: string, bgColor: Color3, studsOffset: Vector3): WaypointEntry
	local billboard = Instance.new("BillboardGui")
	billboard.Name = name
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 800
	billboard.Size = UDim2.fromOffset(150, 26)
	billboard.StudsOffset = studsOffset
	billboard.Enabled = false
	billboard.ResetOnSpawn = false
	billboard.Parent = waypointsFolder

	local label = Instance.new("TextLabel")
	label.Name = "Badge"
	label.Size = UDim2.fromScale(1, 1)
	label.Text = ""
	UITheme.stylePanel(label, bgColor, 4)
	label.BackgroundTransparency = 0.08
	UITheme.styleText(label, 12, UITheme.Colors.TextPrimary)
	label.Parent = billboard

	return {
		billboard = billboard,
		label = label,
	}
end

local teammateWaypoints: { [Player]: WaypointEntry } = {}
local baseWaypoint = createWaypoint("ActiveBaseWaypoint", UITheme.Colors.Accent, Vector3.new(0, 4.5, 0))
local helipadWaypoint = createWaypoint("HelipadWaypoint", Color3.fromRGB(42, 198, 174), Vector3.new(0, 5, 0))

local function removeTeammateWaypoint(player: Player)
	local entry = teammateWaypoints[player]
	if entry then
		entry.billboard:Destroy()
		teammateWaypoints[player] = nil
	end
end

local function watchPlayer(player: Player)
	if player == localPlayer then
		return
	end
	player.CharacterRemoving:Connect(function()
		removeTeammateWaypoint(player)
	end)
end

for _, player in ipairs(Players:GetPlayers()) do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)
Players.PlayerRemoving:Connect(removeTeammateWaypoint)

local function resolveBasePart(instance: Instance?): BasePart?
	if not instance then
		return nil
	end
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") then
		if instance.PrimaryPart then
			return instance.PrimaryPart
		end
		return instance:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function getLocalPosition(): Vector3?
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function findHelipadPart(): BasePart?
	local boarding = Workspace:FindFirstChild("FNABKHelicopterBoarding")
	if boarding and boarding:IsA("BasePart") then
		return boarding
	end
	local field = Workspace:FindFirstChild("FootballField", true)
	if field and field:IsA("Model") then
		if field.PrimaryPart then
			return field.PrimaryPart
		end
		local marking = field:FindFirstChild("CourtMarking")
		if marking and marking:IsA("BasePart") then
			return marking
		end
		return field:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function updateWaypoints()
	local localPos = getLocalPosition()

	-- 1. Downed teammates
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= localPlayer then
			local isDowned = player:GetAttribute("FNABKDowned") == true
			local isEliminated = player:GetAttribute("FNABKEliminated") == true
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if isDowned and not isEliminated and root and root:IsA("BasePart") then
				local entry = teammateWaypoints[player]
				if not entry then
					entry = createWaypoint("Revive_" .. player.Name, UITheme.Colors.Danger, Vector3.new(0, 3.5, 0))
					teammateWaypoints[player] = entry
				end
				local dist = if localPos then math.round((root.Position - localPos).Magnitude) else 0
				entry.billboard.Adornee = root
				entry.billboard.Enabled = true
				entry.label.Text = string.format("+ REVIVE %s (%dm)", player.DisplayName, dist)
			else
				removeTeammateWaypoint(player)
			end
		end
	end

	-- 2. Active base
	if not activeBaseValue then
		activeBaseValue = roundState:FindFirstChild("ActiveBase")
	end
	local baseName = if activeBaseValue and activeBaseValue:IsA("StringValue") then activeBaseValue.Value else ""
	if baseName ~= "" then
		local claimPoints = Workspace:FindFirstChild("FNABKBaseClaimPoints")
		local target = if claimPoints then claimPoints:FindFirstChild(baseName) else nil
		local adornee = resolveBasePart(target)
		if adornee then
			local dist = if localPos then (adornee.Position - localPos).Magnitude else math.huge
			if dist >= 20 then
				baseWaypoint.billboard.Adornee = adornee
				baseWaypoint.billboard.Enabled = true
				local distText = if localPos then string.format("%dm", math.round(dist)) else "--"
				baseWaypoint.label.Text = string.format("BASE %s (%s)", baseName, distText)
			else
				baseWaypoint.billboard.Enabled = false
			end
		else
			baseWaypoint.billboard.Enabled = false
		end
	else
		baseWaypoint.billboard.Enabled = false
	end

	-- 3. Helipad extraction
	local phase = survivalPhase.Value
	if phase == "RescueWait" or phase == "Boarding" then
		local helipadPart = findHelipadPart()
		if helipadPart then
			local dist = if localPos then math.round((helipadPart.Position - localPos).Magnitude) else 0
			helipadWaypoint.billboard.Adornee = helipadPart
			helipadWaypoint.billboard.Enabled = true
			helipadWaypoint.label.Text = string.format("HELIPAD (%dm)", dist)
		else
			helipadWaypoint.billboard.Enabled = false
		end
	else
		helipadWaypoint.billboard.Enabled = false
	end
end

local accumulator = 0
RunService.Heartbeat:Connect(function(dt: number)
	accumulator += dt
	if accumulator < 0.2 then
		return
	end
	accumulator = 0
	updateWaypoints()
end)

updateWaypoints()
