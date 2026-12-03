--!strict
-- AC-05 UV slice: server validates device ownership and stun requests.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

type UVConfig = {
	uvStunSeconds: number,
	uvRangeStuds: number,
	uvCooldownSeconds: number,
}

local REMOTE_FOLDER_NAME = "FNABKRemotes"
local UV_DEVICE_NAME = "UV Device"
local REMOTE_MIN_INTERVAL_SECONDS = 0.08
local FACING_DOT_MIN = 0.25

local UVService = {}
local started = false

local function getOrCreateFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing then
		assert(existing:IsA("Folder"), name .. " must be a Folder")
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

local function makeRemote(folder: Folder, name: string): RemoteEvent
	local existing = folder:FindFirstChild(name)
	if existing then
		assert(existing:IsA("RemoteEvent"), name .. " must be a RemoteEvent")
		return existing
	end

	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = folder
	return remote
end

local function makeUVPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material
	part.Anchored = false
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.CastShadow = false
	part.Parent = parent
	return part
end

local function createUVDevice(): Tool
	local tool = Instance.new("Tool")
	tool.Name = UV_DEVICE_NAME
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	tool.Grip = CFrame.new(0, -0.1, 0.05)
	tool.ToolTip = "UV Device | F to stun a Mimic"
	tool:SetAttribute("FNABKServerGrantedUV", true)

	local bodyDark = Color3.fromRGB(28, 32, 38)
	local bezelMetal = Color3.fromRGB(54, 62, 72)
	local uvViolet = Color3.fromRGB(165, 95, 255)

	local handle = makeUVPart(tool, "Handle", Vector3.new(0.28, 0.48, 0.3), CFrame.identity, bodyDark, Enum.Material.SmoothPlastic)
	makeUVPart(tool, "EmitterBody", Vector3.new(0.38, 0.38, 0.85), CFrame.new(0, 0.24, -0.3), bezelMetal, Enum.Material.Metal)
	makeUVPart(tool, "EmitterShroud", Vector3.new(0.46, 0.46, 0.24), CFrame.new(0, 0.24, -0.78), bodyDark, Enum.Material.Metal)
	makeUVPart(tool, "UVLens", Vector3.new(0.32, 0.32, 0.08), CFrame.new(0, 0.24, -0.9), uvViolet, Enum.Material.Neon)
	makeUVPart(tool, "ChargeStrip", Vector3.new(0.08, 0.06, 0.46), CFrame.new(0, 0.44, -0.32), uvViolet, Enum.Material.Neon)

	for _, part in ipairs(tool:GetChildren()) do
		if part:IsA("BasePart") and part ~= handle then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = part
			weld.Parent = handle
		end
	end

	local muzzleAtt = Instance.new("Attachment")
	muzzleAtt.Name = "MuzzleAttachment"
	muzzleAtt.Position = Vector3.new(0, 0.24, -0.95)
	muzzleAtt.Parent = handle

	return tool
end

local function hasServerUVDevice(player: Player): boolean
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	local characterTool = character and character:FindFirstChild(UV_DEVICE_NAME)
	local backpackTool = backpack and backpack:FindFirstChild(UV_DEVICE_NAME)
	if characterTool and characterTool:IsA("Tool") and characterTool:GetAttribute("FNABKServerGrantedUV") == true then
		return true
	end
	if backpackTool and backpackTool:IsA("Tool") and backpackTool:GetAttribute("FNABKServerGrantedUV") == true then
		return true
	end
	return false
end

local function grantUVDevice(player: Player)
	if hasServerUVDevice(player) then
		return
	end

	local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack", 5)
	if backpack and backpack:IsA("Backpack") then
		createUVDevice().Parent = backpack
	end
end

local function getAliveCharacter(player: Player): (Model?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if player:GetAttribute("FNABKDowned") == true or player:GetAttribute("FNABKEliminated") == true
		or character:GetAttribute("FNABKDowned") == true or character:GetAttribute("FNABKEliminated") == true
		or not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart")
	then
		return character, nil
	end
	return character, root
end

local function isFacing(playerRoot: BasePart, targetRoot: BasePart): boolean
	local look = playerRoot.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local offset = targetRoot.Position - playerRoot.Position
	local flatOffset = Vector3.new(offset.X, 0, offset.Z)
	if flatLook.Magnitude < 0.01 then
		return false
	end
	if flatOffset.Magnitude < 0.01 then
		return true -- directly above/below; range and LOS still apply
	end
	return flatLook.Unit:Dot(flatOffset.Unit) >= FACING_DOT_MIN
end

local function hasLineOfSight(character: Model, playerRoot: BasePart, mimic: Model): boolean
	local mimicRoot = mimic.PrimaryPart
	if not mimicRoot then
		return false
	end

	local origin = playerRoot.Position + Vector3.new(0, 1.5, 0)
	local targetPosition = mimicRoot.Position + Vector3.new(0, 0.5, 0)
	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	local excluded: { Instance } = { character }
	local claimPoints = Workspace:FindFirstChild("FNABKBaseClaimPoints")
	if claimPoints then table.insert(excluded, claimPoints) end
	raycastParams.FilterDescendantsInstances = excluded
	raycastParams.IgnoreWater = true
	-- Do not set RespectCanCollide: enemy parts have CanCollide=false.

	local result = Workspace:Raycast(origin, targetPosition - origin, raycastParams)
	return result ~= nil and result.Instance:IsDescendantOf(mimic)
end

local function isKnownMimic(target: Model, map: Folder): boolean
	return target:IsDescendantOf(map)
		and target.PrimaryPart ~= nil
		and target:GetAttribute("NPCType") == "Mimic"
end

function UVService.Start(map: Folder, mimic: Model, config: UVConfig)
	if started then
		return
	end
	started = true

	local remotes = getOrCreateFolder(ReplicatedStorage, REMOTE_FOLDER_NAME)
	local uvRequest = makeRemote(remotes, "UVRequest")
	local uvFeedback = makeRemote(remotes, "UVFeedback")
	local actionVfx = makeRemote(remotes, "PlayerActionVFX")
	local lastRemoteAt: { [Player]: number } = {}
	local nextUVAt: { [Player]: number } = {}

	local function respond(player: Player, code: string, detail: string?)
		if detail then
			uvFeedback:FireClient(player, code, detail)
		else
			uvFeedback:FireClient(player, code)
		end
	end

	local function registerPlayer(player: Player)
		player.CharacterAdded:Connect(function()
			task.defer(grantUVDevice, player)
		end)
		task.defer(grantUVDevice, player)
	end

	Players.PlayerAdded:Connect(registerPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastRemoteAt[player] = nil
		nextUVAt[player] = nil
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		registerPlayer(player)
	end

	uvRequest.OnServerEvent:Connect(function(player: Player, targetIntent: unknown)
		local roundState = ReplicatedStorage:FindFirstChild("FNABKRoundState")
		local status = roundState and roundState:FindFirstChild("RoundStatus")
		if not status or not status:IsA("StringValue") or status.Value ~= "Running" then return end
		local now = os.clock()
		local previousRemoteAt = lastRemoteAt[player] or -math.huge
		if now - previousRemoteAt < REMOTE_MIN_INTERVAL_SECONDS then
			respond(player, "UVRejected", "Slow down")
			return
		end
		lastRemoteAt[player] = now

		if targetIntent ~= nil and typeof(targetIntent) ~= "Instance" then
			respond(player, "UVRejected", "Invalid target")
			return
		end
		if typeof(targetIntent) == "Instance" and not targetIntent:IsA("Model") then
			respond(player, "UVRejected", "Invalid target")
			return
		end

		local targetModel = targetIntent :: Model?
		if targetModel and not isKnownMimic(targetModel, map) then
			respond(player, "UVRejected", "Unknown NPC")
			return
		end

		local character, playerRoot = getAliveCharacter(player)
		if not character or not playerRoot then
			respond(player, "UVRejected", "Player is not alive")
			return
		end
		if not hasServerUVDevice(player) then
			respond(player, "UVNoDevice")
			return
		end

		local nextAllowedAt = nextUVAt[player] or 0
		if now < nextAllowedAt then
			respond(player, "UVCooldown", string.format("%.1fs", nextAllowedAt - now))
			return
		end

		if not targetModel then
			actionVfx:FireAllClients(player, "UV", nil)
			respond(player, "UVMiss")
			return
		end
		local target = targetModel :: Model
		if target:GetAttribute("MimicState") == "Defeated" or target:GetAttribute("MimicState") == "Retreat" then
			respond(player, "UVRejected", "Mimic unavailable")
			return
		end

		local targetRoot = target.PrimaryPart
		if not targetRoot then
			respond(player, "UVRejected", "Mimic has no root")
			return
		end
		local distance = (targetRoot.Position - playerRoot.Position).Magnitude
		if distance > config.uvRangeStuds then
			actionVfx:FireAllClients(player, "UV", targetRoot.Position)
			respond(player, "UVOutOfRange")
			return
		end
		if not isFacing(playerRoot, targetRoot) then
			actionVfx:FireAllClients(player, "UV", targetRoot.Position)
			respond(player, "UVMiss", "Not facing target")
			return
		end
		if not hasLineOfSight(character, playerRoot, target) then
			actionVfx:FireAllClients(player, "UV", targetRoot.Position)
			respond(player, "UVBlocked")
			return
		end

		local stunnedUntil = target:GetAttribute("MimicStunnedUntil")
		if target:GetAttribute("MimicState") == "Stunned" and typeof(stunnedUntil) == "number" and stunnedUntil > now then
			actionVfx:FireAllClients(player, "UV", targetRoot.Position)
			respond(player, "UVAlreadyStunned", string.format("%.1fs left", stunnedUntil - now))
			return
		end

		-- Target, range, facing and LOS all passed: only now consume the cooldown.
		nextUVAt[player] = now + config.uvCooldownSeconds

		local thisStunEndsAt = now + config.uvStunSeconds
		target:SetAttribute("MimicLastKnownPosition", playerRoot.Position)
		target:SetAttribute("MimicStunnedUntil", thisStunEndsAt)
		target:SetAttribute("MimicState", "Stunned")
		actionVfx:FireAllClients(player, "UV", targetRoot.Position)
		respond(player, "UVStunned", string.format("%.1fs", config.uvStunSeconds))
		print(string.format("[FNABK][UV] %s -> Stunned for %.1fs by %s", target.Name, config.uvStunSeconds, player.Name))

		if target ~= mimic then
			task.delay(config.uvStunSeconds, function()
				if target.Parent
					and target:GetAttribute("MimicStunnedUntil") == thisStunEndsAt
					and target:GetAttribute("MimicState") == "Stunned"
				then
					target:SetAttribute("MimicState", if target:GetAttribute("WaveKind") == "Mimic" then "Chase" else "Disguise")
				end
			end)
		end
	end)

	print("[FNABK][UV] AC-05 UV prototype ready; server validates range, LOS, device and cooldown")
end

return table.freeze(UVService)
