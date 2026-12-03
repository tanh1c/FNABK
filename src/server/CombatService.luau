--!strict
-- AC-04 prototype: clients identify a target; this module owns all combat outcomes.
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

type CombatConfig = {
	batonDamage: number,
	batonRangeStuds: number,
	batonCooldownSeconds: number,
	mimicHealth: number,
	trustInitial: number,
	wrongfulHitTrustPenalty: number,
	wrongfulHitAlertIncrease: number,
}

local REMOTE_FOLDER_NAME = "FNABKRemotes"
local ROUND_STATE_FOLDER_NAME = "FNABKRoundState"
local BATON_NAME = "Baton"
local REMOTE_MIN_INTERVAL_SECONDS = 0.08
local COMBO_RESET_SECONDS = 1.8
local STUDENT_FLEE_DISTANCE = 28
local STUDENT_FLEE_SPEED = 10

local CombatService = {}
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

local function getOrCreateIntValue(parent: Instance, name: string, initialValue: number): IntValue
	local existing = parent:FindFirstChild(name)
	if existing then
		assert(existing:IsA("IntValue"), name .. " must be an IntValue")
		return existing
	end

	local value = Instance.new("IntValue")
	value.Name = name
	value.Value = initialValue
	value.Parent = parent
	return value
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

local function makeBatonPart(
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

local function computeBatonShaftBasis(parts: { BasePart }): (CFrame, number, number)
	local minV = Vector3.new(math.huge, math.huge, math.huge)
	local maxV = Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, part in ipairs(parts) do
		local half = part.Size * 0.5
		for sx = -1, 1, 2 do
			for sy = -1, 1, 2 do
				for sz = -1, 1, 2 do
					local corner = part.CFrame:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
					minV = Vector3.new(math.min(minV.X, corner.X), math.min(minV.Y, corner.Y), math.min(minV.Z, corner.Z))
					maxV = Vector3.new(math.max(maxV.X, corner.X), math.max(maxV.Y, corner.Y), math.max(maxV.Z, corner.Z))
				end
			end
		end
	end
	if minV.X == math.huge then
		return CFrame.identity, 1.5, 1.5
	end

	local span = maxV - minV
	local center = (minV + maxV) * 0.5
	local basis = CFrame.new(center.X, 0, center.Z)
	local tipDist = maxV.Y
	local baseDist = -minV.Y

	if span.X >= span.Y and span.X >= span.Z then
		if math.abs(maxV.X) >= math.abs(minV.X) then
			basis = CFrame.new(0, center.Y, center.Z) * CFrame.Angles(0, 0, math.rad(-90))
			tipDist, baseDist = maxV.X, -minV.X
		else
			basis = CFrame.new(0, center.Y, center.Z) * CFrame.Angles(0, 0, math.rad(90))
			tipDist, baseDist = -minV.X, maxV.X
		end
	elseif span.Z >= span.Y and span.Z >= span.X then
		if math.abs(maxV.Z) >= math.abs(minV.Z) then
			basis = CFrame.new(center.X, center.Y, 0) * CFrame.Angles(math.rad(90), 0, 0)
			tipDist, baseDist = maxV.Z, -minV.Z
		else
			basis = CFrame.new(center.X, center.Y, 0) * CFrame.Angles(math.rad(-90), 0, 0)
			tipDist, baseDist = -minV.Z, maxV.Z
		end
	else
		if math.abs(minV.Y) > math.abs(maxV.Y) then
			basis = CFrame.new(center.X, 0, center.Z) * CFrame.Angles(math.pi, 0, 0)
			tipDist, baseDist = -minV.Y, maxV.Y
		end
	end

	return basis, tipDist, tipDist + baseDist
end

local function createBaton(): Tool
	local tool = Instance.new("Tool")
	tool.Name = BATON_NAME
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	tool.ToolTip = "Baton | 25 damage | 7 studs"
	tool:SetAttribute("FNABKServerGranted", true)

	local library = ServerStorage:FindFirstChild("FNABK_UserStarterTools_20261104")
	local original = library and library:FindFirstChild("StunStick")
	local sourceHandle = original and original:FindFirstChild("Handle")
	local handle: BasePart? = nil
	local baseParts: { BasePart } = {}

	if original and original:IsA("Tool") and sourceHandle and sourceHandle:IsA("BasePart") then
		for _, part in ipairs(original:GetChildren()) do
			if not part:IsA("BasePart") or part.Name == "ShockPart" then continue end
			local copy = part:Clone()
			for _, child in ipairs(copy:GetDescendants()) do
				if not child:IsA("DataModelMesh") then child:Destroy() end
			end
			copy.Anchored, copy.CanCollide, copy.CanTouch, copy.CanQuery, copy.Massless = false, false, false, false, true
			copy.CFrame = sourceHandle.CFrame:ToObjectSpace(part.CFrame)
			copy.Parent = tool
			table.insert(baseParts, copy)
			if part == sourceHandle then handle = copy end
		end
		if handle then
			tool.Grip = original.Grip
		end
	end

	if not handle then
		for _, p in ipairs(baseParts) do
			p:Destroy()
		end
		table.clear(baseParts)
		local gunmetal = Color3.fromRGB(42, 48, 56)
		local gripDark = Color3.fromRGB(24, 27, 32)
		local grip = makeBatonPart(tool, "Handle", Vector3.new(0.24, 0.95, 0.24), CFrame.identity, gripDark, Enum.Material.SmoothPlastic)
		local guard = makeBatonPart(tool, "Handguard", Vector3.new(0.42, 0.12, 0.34), CFrame.new(0, 0.5, 0), gunmetal, Enum.Material.Metal)
		local shaft = makeBatonPart(tool, "UpperShaft", Vector3.new(0.22, 1.85, 0.22), CFrame.new(0, 1.48, 0), gunmetal, Enum.Material.Metal)
		local emitter = makeBatonPart(tool, "EmitterHead", Vector3.new(0.3, 0.28, 0.3), CFrame.new(0, 2.45, 0), Color3.fromRGB(58, 66, 76), Enum.Material.Metal)
		handle = grip
		baseParts = { grip, guard, shaft, emitter }
		tool.Grip = CFrame.new(0, -0.35, 0)
	end

	local finalHandle = handle :: BasePart
	local basis, tipDist, totalSpan = computeBatonShaftBasis(baseParts)
	local cyanNeon = Color3.fromRGB(56, 212, 255)
	local prongMetal = Color3.fromRGB(52, 60, 70)

	local coreLen = math.max(0.6, totalSpan * 0.44)
	makeBatonPart(
		tool,
		"ElectroCore",
		Vector3.new(0.08, coreLen, 0.28),
		basis * CFrame.new(0, tipDist - coreLen * 0.5 - 0.12, 0),
		cyanNeon,
		Enum.Material.Neon
	)
	makeBatonPart(
		tool,
		"ChargeCollar",
		Vector3.new(0.32, 0.1, 0.32),
		basis * CFrame.new(0, tipDist - totalSpan * 0.2, 0),
		cyanNeon,
		Enum.Material.Neon
	)
	makeBatonPart(
		tool,
		"ArcProngL",
		Vector3.new(0.06, 0.32, 0.08),
		basis * CFrame.new(-0.16, tipDist - 0.04, 0) * CFrame.Angles(0, 0, math.rad(14)),
		prongMetal,
		Enum.Material.Metal
	)
	makeBatonPart(
		tool,
		"ArcProngR",
		Vector3.new(0.06, 0.32, 0.08),
		basis * CFrame.new(0.16, tipDist - 0.04, 0) * CFrame.Angles(0, 0, math.rad(-14)),
		prongMetal,
		Enum.Material.Metal
	)
	makeBatonPart(
		tool,
		"ArcTipL",
		Vector3.new(0.05, 0.1, 0.06),
		basis * CFrame.new(-0.2, tipDist + 0.1, 0) * CFrame.Angles(0, 0, math.rad(14)),
		cyanNeon,
		Enum.Material.Neon
	)
	makeBatonPart(
		tool,
		"ArcTipR",
		Vector3.new(0.05, 0.1, 0.06),
		basis * CFrame.new(0.2, tipDist + 0.1, 0) * CFrame.Angles(0, 0, math.rad(-14)),
		cyanNeon,
		Enum.Material.Neon
	)

	for _, part in ipairs(tool:GetChildren()) do
		if part:IsA("BasePart") and part ~= finalHandle then
			local weld = Instance.new("WeldConstraint")
			weld.Part0, weld.Part1, weld.Parent = finalHandle, part, finalHandle
		end
	end

	local tipAtt = Instance.new("Attachment")
	tipAtt.Name = "BatonTipAttachment"
	tipAtt.Position = (basis * CFrame.new(0, tipDist + 0.08, 0)).Position
	tipAtt.Parent = finalHandle

	local midAtt = Instance.new("Attachment")
	midAtt.Name = "BatonMidAttachment"
	midAtt.Position = (basis * CFrame.new(0, tipDist - totalSpan * 0.35, 0)).Position
	midAtt.Parent = finalHandle

	local baseAtt = Instance.new("Attachment")
	baseAtt.Name = "BatonBaseAttachment"
	baseAtt.Position = (basis * CFrame.new(0, tipDist - totalSpan * 0.68, 0)).Position
	baseAtt.Parent = finalHandle

	return tool
end

local function hasEquippedServerBaton(player: Player): boolean
	local character = player.Character
	if not character then
		return false
	end

	local baton = character:FindFirstChild(BATON_NAME)
	return baton ~= nil
		and baton:IsA("Tool")
		and baton:GetAttribute("FNABKServerGranted") == true
end

local function grantBaton(player: Player)
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack", 5)
	if not backpack or not backpack:IsA("Backpack") then
		return
	end

	local existingInCharacter = character and character:FindFirstChild(BATON_NAME)
	local existingInBackpack = backpack:FindFirstChild(BATON_NAME)
	if existingInCharacter or existingInBackpack then
		return
	end

	createBaton().Parent = backpack
end

local function isPlayerAlive(player: Player): (Model?, Humanoid?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil, nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if player:GetAttribute("FNABKDowned") == true or player:GetAttribute("FNABKEliminated") == true
		or character:GetAttribute("FNABKDowned") == true or character:GetAttribute("FNABKEliminated") == true
		or not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart")
	then
		return character, humanoid, nil
	end

	return character, humanoid, root
end

local FACING_DOT_MIN = 0.25

local function getTargetRoot(target: Model): BasePart?
	-- Player characters use HumanoidRootPart; NPC models keep using their PrimaryPart.
	local root = if Players:GetPlayerFromCharacter(target)
		then (target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart)
		else target.PrimaryPart
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

-- Horizontal facing: flatten Y on both vectors so looking up/down never changes the result.
local function isFacing(playerRoot: BasePart, targetRoot: BasePart): boolean
	local look = playerRoot.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local offset = targetRoot.Position - playerRoot.Position
	local flatOffset = Vector3.new(offset.X, 0, offset.Z)
	if flatLook.Magnitude < 0.01 then
		return false
	end
	if flatOffset.Magnitude < 0.01 then
		return true -- standing on the target's axis; range and LOS still apply
	end
	return flatLook.Unit:Dot(flatOffset.Unit) >= FACING_DOT_MIN
end

local function isKnownNpcType(npcType: unknown): boolean
	return npcType == "Mimic" or npcType == "Student" or npcType == "Creature" or npcType == "Machine"
end

local function isDefeatedNpc(target: Model): boolean
	return target:GetAttribute("MimicState") == "Defeated" or target:GetAttribute("EnemyState") == "Defeated"
end

local function isKnownNpc(target: Model, map: Folder): boolean
	return target:IsDescendantOf(map)
		and target.PrimaryPart ~= nil
		and isKnownNpcType(target:GetAttribute("NPCType"))
end

-- Surface-adjusted distance from playerRoot to targetRoot's oriented bounding box.
local function getSurfaceDistance(playerRoot: BasePart, targetRoot: BasePart): number
	local localPos = targetRoot.CFrame:PointToObjectSpace(playerRoot.Position)
	local half = targetRoot.Size * 0.5
	local clamped = Vector3.new(
		math.clamp(localPos.X, -half.X, half.X),
		math.clamp(localPos.Y, -half.Y, half.Y),
		math.clamp(localPos.Z, -half.Z, half.Z)
	)
	return (localPos - clamped).Magnitude
end

local function collectWorldExclusions(character: Model, target: Model, map: Folder?): { Instance }
	local excluded: { Instance } = { character, target }
	local seen: { [Instance]: boolean } = { [character] = true, [target] = true }
	local claimPoints = Workspace:FindFirstChild("FNABKBaseClaimPoints")
	if claimPoints then
		table.insert(excluded, claimPoints)
	end
	for _, otherPlayer in ipairs(Players:GetPlayers()) do
		local otherChar = otherPlayer.Character
		if otherChar and not seen[otherChar] then
			seen[otherChar] = true
			table.insert(excluded, otherChar)
		end
	end
	if map then
		for _, descendant in ipairs(map:GetDescendants()) do
			if descendant:IsA("Model") and not seen[descendant] and isKnownNpcType(descendant:GetAttribute("NPCType")) then
				seen[descendant] = true
				table.insert(excluded, descendant)
			end
		end
	end
	return excluded
end

local function hasLineOfSight(character: Model, playerRoot: BasePart, target: Model, map: Folder?): boolean
	if isDefeatedNpc(target) then
		return false
	end
	local targetRoot = getTargetRoot(target)
	if not targetRoot then
		return false
	end

	local origin = playerRoot.Position + Vector3.new(0, 1.5, 0)
	local targetPosition = targetRoot.Position + Vector3.new(0, 0.5, 0)
	local rayVector = targetPosition - origin
	if rayVector.Magnitude < 0.001 then
		return true
	end

	-- Phase A (World Occlusion): RespectCanCollide=true excluding characters/NPCs so foliage/corpses never block LOS.
	local worldParams = RaycastParams.new()
	worldParams.FilterType = Enum.RaycastFilterType.Exclude
	worldParams.FilterDescendantsInstances = collectWorldExclusions(character, target, map)
	worldParams.RespectCanCollide = true
	worldParams.IgnoreWater = true

	local worldHit = Workspace:Raycast(origin, rayVector, worldParams)
	local worldDist = if worldHit then worldHit.Distance else math.huge

	-- Phase B (Target Hitbox): RespectCanCollide=false restricted to the living target model.
	local hitboxParams = RaycastParams.new()
	hitboxParams.FilterType = Enum.RaycastFilterType.Include
	hitboxParams.FilterDescendantsInstances = { target }
	hitboxParams.RespectCanCollide = false
	hitboxParams.IgnoreWater = true

	local hitboxHit = Workspace:Raycast(origin, rayVector, hitboxParams)
	if hitboxHit then
		return hitboxHit.Distance <= worldDist
	end

	-- If origin is already inside targetRoot, Raycast may return nil; allow only when no world wall blocks the segment.
	return worldHit == nil
end

local function nearbyNpc(character: Model, root: BasePart, map: Folder, range: number): Model?
	local nearest: Model? = nil
	local nearestDistance = range
	local facing = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if facing.Magnitude < 0.01 then return nil end
	facing = facing.Unit
	for _, candidate in ipairs(map:GetDescendants()) do
		if not candidate:IsA("Model") or not isKnownNpc(candidate, map) then continue end
		if isDefeatedNpc(candidate) then continue end
		local targetRoot = candidate.PrimaryPart :: BasePart
		local offset = targetRoot.Position - root.Position
		local horizontal = Vector3.new(offset.X, 0, offset.Z)
		local distance = getSurfaceDistance(root, targetRoot)
		local facingOk = horizontal.Magnitude <= 0.01 or facing:Dot(horizontal.Unit) >= 0.5
		if distance <= nearestDistance and facingOk and hasLineOfSight(character, root, candidate, map) then
			nearest, nearestDistance = candidate, distance
		end
	end
	return nearest
end

local SurvivorHealth = require(script.Parent:WaitForChild("SurvivorHealth"))
local SurvivorDefense = require(script.Parent:WaitForChild("SurvivorDefense"))
local EnemyHealth = require(script.Parent:WaitForChild("EnemyHealth"))

local function fleeStudent(student: Model, attackerRoot: BasePart)
	local studentRoot = student.PrimaryPart
	if not studentRoot or student:GetAttribute("FleeingStarted") == true then
		return
	end
	student:SetAttribute("FleeingStarted", true)

	local away = Vector3.new(
		studentRoot.Position.X - attackerRoot.Position.X,
		0,
		studentRoot.Position.Z - attackerRoot.Position.Z
	)
	if away.Magnitude < 0.1 then
		away = Vector3.new(1, 0, 0)
	else
		away = away.Unit
	end

	local destination = studentRoot.Position + away * STUDENT_FLEE_DISTANCE
	local path = PathfindingService:CreatePath({
		AgentRadius = 1.5,
		AgentHeight = 5,
		AgentCanJump = false,
		AgentCanClimb = false,
		WaypointSpacing = 4,
	})
	local computed = pcall(function()
		path:ComputeAsync(studentRoot.Position, destination)
	end)
	if not computed or path.Status ~= Enum.PathStatus.Success then
		warn("[FNABK][Combat] Student flee path unavailable")
		student:SetAttribute("FleeingStarted", false)
		return
	end

	task.spawn(function()
		for _, waypoint in ipairs(path:GetWaypoints()) do
			if not student.Parent or not studentRoot.Parent then
				return
			end

			while student.Parent and studentRoot.Parent and student:GetAttribute("StudentState") == "Fleeing" do
				local currentPosition = studentRoot.Position
				local targetPosition = Vector3.new(waypoint.Position.X, currentPosition.Y, waypoint.Position.Z)
				local offset = Vector3.new(targetPosition.X - currentPosition.X, 0, targetPosition.Z - currentPosition.Z)
				if offset.Magnitude <= 1.5 then
					break
				end

				local deltaTime = task.wait(0.05)
				if student:GetAttribute("StudentState") ~= "Fleeing" then return end
				local direction = offset.Unit
				local step = math.min(STUDENT_FLEE_SPEED * deltaTime, offset.Magnitude)
				local nextPosition = currentPosition + direction * step
				student:PivotTo(CFrame.lookAt(nextPosition, nextPosition + direction))
			end
		end
		student:SetAttribute("FleeingStarted", false)
	end)
end

function CombatService.Start(map: Folder, mimic: Model, config: CombatConfig, applyDamage: (Player, number) -> number?)
	if started then
		return
	end
	started = true

	local remotesFolder = getOrCreateFolder(ReplicatedStorage, REMOTE_FOLDER_NAME)
	local attackRequest = makeRemote(remotesFolder, "AttackRequest")
	local attackFeedback = makeRemote(remotesFolder, "AttackFeedback")
	local combatVfx = makeRemote(remotesFolder, "CombatVFX")
	local batonSwing = makeRemote(remotesFolder, "BatonSwing")
	local roundState = getOrCreateFolder(ReplicatedStorage, ROUND_STATE_FOLDER_NAME)
	local trust = getOrCreateIntValue(roundState, "Trust", config.trustInitial)
	local alert = getOrCreateIntValue(roundState, "Alert", 0)
	mimic:SetAttribute("MimicHealth", config.mimicHealth)

	local lastRemoteAt: { [Player]: number } = {}
	local nextAttackAt: { [Player]: number } = {}
	local comboStep: { [Player]: number } = {}
	local lastSwingAt: { [Player]: number } = {}

	local function respond(player: Player, code: string, detail: string?)
		attackFeedback:FireClient(player, code, detail)
	end

	local function registerPlayer(player: Player)
		player.CharacterAdded:Connect(function()
			task.defer(grantBaton, player)
		end)
		task.defer(grantBaton, player)
	end

	Players.PlayerAdded:Connect(registerPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastRemoteAt[player] = nil
		nextAttackAt[player] = nil
		comboStep[player] = nil
		lastSwingAt[player] = nil
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		registerPlayer(player)
	end

	attackRequest.OnServerEvent:Connect(function(player: Player, targetIntent: unknown)
		local status = roundState:FindFirstChild("RoundStatus")
		if not status or not status:IsA("StringValue") or status.Value ~= "Running" then return end
		local now = os.clock()
		local previousRemoteAt = lastRemoteAt[player] or -math.huge
		if now - previousRemoteAt < REMOTE_MIN_INTERVAL_SECONDS then
			respond(player, "Rejected", "Slow down")
			return
		end
		lastRemoteAt[player] = now

		local character, _, playerRoot = isPlayerAlive(player)
		if not character or not playerRoot then
			respond(player, "Rejected", "Player is not alive")
			return
		end
		if not hasEquippedServerBaton(player) then
			respond(player, "NoBaton")
			return
		end

		local nextAllowedAt = nextAttackAt[player] or 0
		if now < nextAllowedAt then
			respond(player, "Cooldown")
			return
		end
		nextAttackAt[player] = now + config.batonCooldownSeconds
		local prevStep = comboStep[player] or 0
		local prevSwingAt = lastSwingAt[player] or -math.huge
		local step = if (now - prevSwingAt) > COMBO_RESET_SECONDS then 1 else ((prevStep % 3) + 1)
		comboStep[player] = step
		lastSwingAt[player] = now
		player:SetAttribute("FNABKSwingCombo", step)
		batonSwing:FireAllClients(player, step)
		player:SetAttribute("FNABKImmuneUntil", nil)

		-- Validate client targetIntent; if invalid/out-of-range/blocked, fall back to nearest valid in-range living NPC.
		local targetModel: Model? = nil
		local targetPlayer: Player? = nil
		local intentFailureCode: string? = nil

		if typeof(targetIntent) == "Instance" and targetIntent:IsA("Model") then
			local candidatePlayer = Players:GetPlayerFromCharacter(targetIntent)
			if candidatePlayer then
				local _, _, candidateRoot = isPlayerAlive(candidatePlayer)
				if candidatePlayer ~= player and candidateRoot and candidatePlayer.Character == targetIntent then
					local dist = getSurfaceDistance(playerRoot, candidateRoot)
					if dist > config.batonRangeStuds then
						intentFailureCode = "OutOfRange"
					elseif not isFacing(playerRoot, candidateRoot) then
						intentFailureCode = "Miss"
					elseif not hasLineOfSight(character, playerRoot, targetIntent, map) then
						intentFailureCode = "Blocked"
					else
						targetModel = targetIntent
						targetPlayer = candidatePlayer
					end
				end
			elseif isKnownNpc(targetIntent, map) and not isDefeatedNpc(targetIntent) then
				local candidateRoot = getTargetRoot(targetIntent)
				if candidateRoot then
					local dist = getSurfaceDistance(playerRoot, candidateRoot)
					if dist > config.batonRangeStuds then
						intentFailureCode = "OutOfRange"
					elseif not isFacing(playerRoot, candidateRoot) then
						intentFailureCode = "Miss"
					elseif not hasLineOfSight(character, playerRoot, targetIntent, map) then
						intentFailureCode = "Blocked"
					else
						targetModel = targetIntent
					end
				end
			end
		end

		if not targetModel then
			targetModel = nearbyNpc(character, playerRoot, map, config.batonRangeStuds)
			targetPlayer = nil
		end
		if not targetModel then
			respond(player, intentFailureCode or "Miss")
			return
		end
		local target = targetModel :: Model
		local npcType = target:GetAttribute("NPCType")
		local targetRoot = getTargetRoot(target)
		if not targetRoot then
			respond(player, "Miss")
			return
		end
		if targetPlayer then
			local before = targetPlayer.Character and targetPlayer.Character:FindFirstChildOfClass("Humanoid")
			local oldHealth = before and before.Health
			local after = applyDamage(targetPlayer, 5)
			if oldHealth and after and after < oldHealth then respond(player, "FriendlyHit", targetPlayer.DisplayName)
			else respond(player, "Miss") end
			return
		end

		if npcType == "Student" then
			if not SurvivorHealth.Hit(target, config.batonDamage) then respond(player, "Miss"); return end
			trust.Value = math.max(0, trust.Value - config.wrongfulHitTrustPenalty)
			alert.Value += config.wrongfulHitAlertIncrease
			SurvivorDefense.attacked(target, player, applyDamage)
			respond(player, "WrongfulHit", string.format("Trust %d | Alert %d", trust.Value, alert.Value))
			print(string.format("[FNABK][Combat] Wrongful hit; Trust=%d, Alert=%d", trust.Value, alert.Value))
			return
		end

		local remainingHealth = EnemyHealth.damage(target, config.batonDamage)
		if not remainingHealth then respond(player, "Miss"); return end
		if remainingHealth <= 0 then
			for _, descendant in ipairs(target:GetDescendants()) do
				if descendant:IsA("BasePart") and descendant.Name ~= "Root" then
					descendant.Color = Color3.fromRGB(35, 41, 47)
					descendant.Material = Enum.Material.Slate
				end
			end
			combatVfx:FireAllClients(player, targetRoot.Position, true, target, step)
			respond(player, "Defeated")
			print(string.format("[FNABK][Combat] %s -> Defeated", npcType))
			return
		end

		combatVfx:FireAllClients(player, targetRoot.Position, false, target, step)
		respond(player, "Hit", string.format("%d HP", remainingHealth))
		print(string.format("[FNABK][Combat] %s hit; HP=%d", npcType, remainingHealth))
	end)

	print("[FNABK][Combat] AC-04 prototype ready; server owns damage, Trust, Alert and NPC state")
end

return table.freeze(CombatService)
