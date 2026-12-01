--!strict
-- Sprint 5 subtle camera FOV dynamics and trauma shake ("Bách Khoa Night Watch").
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

local BASE_FOV = 70
local SPRINT_FOV = 77
local CROUCH_FOV = 66
local SPRINT_SPEED_THRESHOLD = 14.5
local FOV_LERP_RATE = 7
local TRAUMA_DECAY_PER_SEC = 2.6
local MAX_SHAKE_DEGREES = 1.4

local trauma = 0
local fovPunch = 0
local FOV_PUNCH_DECAY = 10
local currentCharacter: Model? = nil
local currentHumanoid: Humanoid? = nil
local currentRoot: BasePart? = nil
local healthConn: RBXScriptConnection? = nil
local lastHealth = 100

local function addTrauma(amount: number)
	if localPlayer:GetAttribute("FNABKReducedFlash") == true then
		trauma = 0
		return
	end
	trauma = math.clamp(trauma + amount, 0, 1)
end

local function clearCharacter()
	if healthConn then
		healthConn:Disconnect()
		healthConn = nil
	end
	currentCharacter = nil
	currentHumanoid = nil
	currentRoot = nil
end

local function bindCharacter(character: Model)
	clearCharacter()
	currentCharacter = character

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		local waited = character:WaitForChild("Humanoid", 5)
		if waited and waited:IsA("Humanoid") then
			humanoid = waited
		end
	end
	if currentCharacter ~= character or not humanoid then
		return
	end

	currentHumanoid = humanoid
	lastHealth = humanoid.Health
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		currentRoot = root
	end

	healthConn = humanoid.HealthChanged:Connect(function(newHealth: number)
		if newHealth < lastHealth then
			addTrauma(0.28)
		end
		lastHealth = newHealth
	end)
end

if localPlayer.Character then
	task.spawn(bindCharacter, localPlayer.Character)
end
localPlayer.CharacterAdded:Connect(bindCharacter)
localPlayer.CharacterRemoving:Connect(clearCharacter)

local function bindRemotesFolder(remotes: Instance)
	local boundFirearm = false
	local boundCombat = false
	local boundWave = false

	local function tryBind(child: Instance)
		if not boundFirearm and child.Name == "FirearmVFX" and child:IsA("RemoteEvent") then
			boundFirearm = true
			child.OnClientEvent:Connect(function(shooter: Player, _origin: Vector3, _endPositions: { Vector3 }, kind: string?)
				if shooter == localPlayer then
					addTrauma(if kind == "Shotgun" then 0.26 else 0.18)
				end
			end)
		elseif not boundCombat and child.Name == "CombatVFX" and child:IsA("RemoteEvent") then
			boundCombat = true
			child.OnClientEvent:Connect(function(attacker: Player, _hitPos: Vector3, isDefeat: boolean?)
				if attacker == localPlayer and localPlayer:GetAttribute("FNABKReducedFlash") ~= true then
					local defeat = isDefeat == true
					addTrauma(if defeat then 0.42 else 0.22)
					fovPunch = math.max(fovPunch, if defeat then 6.5 else 3.5)
				end
			end)
		elseif not boundWave and child.Name == "WaveNotice" and child:IsA("RemoteEvent") then
			boundWave = true
			child.OnClientEvent:Connect(function(_message: string, kind: string?)
				if kind == "Warning" or kind == "CreatureAlert" then
					addTrauma(0.20)
				end
			end)
		end
	end

	for _, child in remotes:GetChildren() do
		tryBind(child)
	end
	remotes.ChildAdded:Connect(tryBind)
end

local existingRemotes = ReplicatedStorage:FindFirstChild("FNABKRemotes")
if existingRemotes then
	bindRemotesFolder(existingRemotes)
else
	local remotesAddedConn: RBXScriptConnection? = nil
	remotesAddedConn = ReplicatedStorage.ChildAdded:Connect(function(child: Instance)
		if child.Name == "FNABKRemotes" then
			if remotesAddedConn then
				remotesAddedConn:Disconnect()
				remotesAddedConn = nil
			end
			bindRemotesFolder(child)
		end
	end)
end

RunService.RenderStepped:Connect(function(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera or camera.CameraType ~= Enum.CameraType.Custom then
		return
	end

	local clampedDt = math.min(dt, 0.1)
	local alpha = 1 - math.exp(-clampedDt * FOV_LERP_RATE)

	local targetFov = BASE_FOV
	local root = currentRoot
	if not root and currentCharacter then
		local found = currentCharacter:FindFirstChild("HumanoidRootPart")
		if found and found:IsA("BasePart") then
			root = found
			currentRoot = found
		end
	end

	local horizontalSpeed = 0
	if root and root:IsDescendantOf(Workspace) then
		local vel = root.AssemblyLinearVelocity
		horizontalSpeed = Vector3.new(vel.X, 0, vel.Z).Magnitude
	end

	if horizontalSpeed > SPRINT_SPEED_THRESHOLD then
		targetFov = SPRINT_FOV
	elseif localPlayer:GetAttribute("FNABKCrouching") == true then
		targetFov = CROUCH_FOV
	end

	if localPlayer:GetAttribute("FNABKReducedFlash") == true then
		fovPunch = 0
		trauma = 0
		camera.FieldOfView = camera.FieldOfView + (targetFov - camera.FieldOfView) * alpha
		return
	end

	fovPunch = fovPunch * math.exp(-clampedDt * FOV_PUNCH_DECAY)
	if fovPunch < 0.05 then
		fovPunch = 0
	end
	camera.FieldOfView = camera.FieldOfView + ((targetFov + fovPunch) - camera.FieldOfView) * alpha

	if trauma > 0 then
		local shakeAngle = math.rad(trauma * trauma * MAX_SHAKE_DEGREES)
		local t = os.clock() * 28
		local rx = math.noise(t, 1.3) * shakeAngle
		local ry = math.noise(t, 7.1) * shakeAngle
		local rz = math.noise(t, 13.7) * shakeAngle * 0.6
		camera.CFrame = camera.CFrame * CFrame.Angles(rx, ry, rz)
		trauma = math.max(0, trauma - TRAUMA_DECAY_PER_SEC * clampedDt)
	end
end)
