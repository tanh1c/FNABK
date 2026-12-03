--!strict
-- Server-owned ambient campus encounter spawner across exterior/courtyard zones (GDD §4.2, §5.4).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local AmbushCreature = require(script.Parent:WaitForChild("AmbushCreature"))
local PatrolMachine = require(script.Parent:WaitForChild("PatrolMachine"))
local EncounterBalance = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("EncounterBalance"))

type TrackedEncounter = {
	model: Model,
	zone: string,
	kind: string,
}

type ZoneSpec = {
	name: string,
	anchor: Vector3,
	radiusMin: number,
	radiusMax: number,
}

local CampusEncounterService = {}

local function resolveGatePosition(map: Folder, campus: Model): Vector3?
	local boundary = campus:FindFirstChild("CampusBoundaryAndGates_v1")
	local edge = boundary and boundary:FindFirstChild("BoundaryEdge_1")
	local gate = edge and edge:FindFirstChild("CampusGate_1")
	if gate then
		local sum = Vector3.zero
		local count = 0
		for _, item in ipairs(gate:GetChildren()) do
			if item.Name == "GatePillar" and item:IsA("BasePart") then
				sum += item.Position
				count += 1
			end
		end
		if count > 0 then
			return sum / count
		end
	end
	local spawn = map:FindFirstChild("PlayerSpawn")
	if spawn and spawn:IsA("BasePart") then
		return spawn.Position
	end
	return nil
end

local function resolveActiveBasePosition(roundState: Folder): Vector3?
	local active = roundState:FindFirstChild("ActiveBase")
	if not active or not active:IsA("StringValue") or active.Value == "" then
		return nil
	end
	local points = Workspace:FindFirstChild("FNABKBaseClaimPoints")
	local point = points and points:FindFirstChild(active.Value)
	if point and point:IsA("BasePart") then
		return point.Position
	end
	return nil
end

local function nearestPlayerDistance(position: Vector3): number
	local best = math.huge
	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local dist = (root.Position - position).Magnitude
			if dist < best then
				best = dist
			end
		end
	end
	return best
end

local function activePlayerCount(): number
	local count = 0
	for _, player in ipairs(Players:GetPlayers()) do
		if player:GetAttribute("FNABKEliminated") ~= true then
			count += 1
		end
	end
	return count
end

local function buildZones(campus: Model): { ZoneSpec }
	local cf, size = campus:GetBoundingBox()
	local center = cf.Position
	local spreadX = math.max(80, size.X * 0.25)
	local spreadZ = math.max(80, size.Z * 0.25)
	return {
		{ name = "Courtyard", anchor = center, radiusMin = 15, radiusMax = 70 },
		{ name = "NorthPerimeter", anchor = center + Vector3.new(0, 0, -spreadZ), radiusMin = 20, radiusMax = 80 },
		{ name = "SouthPlaza", anchor = center + Vector3.new(0, 0, spreadZ), radiusMin = 20, radiusMax = 80 },
		{ name = "EastWalkway", anchor = center + Vector3.new(spreadX, 0, 0), radiusMin = 20, radiusMax = 80 },
		{ name = "WestWalkway", anchor = center + Vector3.new(-spreadX, 0, 0), radiusMin = 20, radiusMax = 80 },
	}
end

function CampusEncounterService.Start(
	map: Folder,
	campus: Model,
	config: { [string]: any },
	applyDamage: (Player, number) -> number?,
	gunshot: BindableEvent
)
	local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState") :: Folder
	local roundStatus = roundState:WaitForChild("RoundStatus") :: StringValue
	local survivalPhase = roundState:WaitForChild("SurvivalPhase") :: StringValue
	local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
	local waveNotice = remotes:WaitForChild("WaveNotice") :: RemoteEvent

	local intervalSeconds = if type(config.campusEncounterIntervalSeconds) == "number"
		then config.campusEncounterIntervalSeconds
		else EncounterBalance.DEFAULT_INTERVAL_SECONDS
	local limits: EncounterBalance.DistanceLimits = {
		minPlayerDistance = if type(config.campusEncounterMinPlayerDistance) == "number"
			then config.campusEncounterMinPlayerDistance
			else nil,
		minGateDistance = if type(config.campusEncounterMinGateDistance) == "number"
			then config.campusEncounterMinGateDistance
			else nil,
		minBaseDistance = if type(config.campusEncounterMinBaseDistance) == "number"
			then config.campusEncounterMinBaseDistance
			else nil,
	}
	local capOverrides: EncounterBalance.CapOverrides = {
		maxActiveDay = if type(config.campusEncounterMaxActiveDay) == "number"
			then config.campusEncounterMaxActiveDay
			else nil,
		maxActiveNight = if type(config.campusEncounterMaxActiveNight) == "number"
			then config.campusEncounterMaxActiveNight
			else nil,
	}

	local buildings = campus:FindFirstChild("Buildings")
	local zones = buildZones(campus)
	local active: { TrackedEncounter } = {}
	local lastSpawnAt = -math.huge
	local spawnSeq = 0

	local function pruneDefeated(): { [string]: number }
		local zoneCounts: { [string]: number } = {}
		for i = #active, 1, -1 do
			local entry = active[i]
			if not entry.model.Parent or entry.model:GetAttribute("EnemyState") == "Defeated" then
				if entry.model.Parent then
					entry.model:Destroy()
				end
				table.remove(active, i)
			else
				zoneCounts[entry.zone] = (zoneCounts[entry.zone] or 0) + 1
			end
		end
		return zoneCounts
	end

	local function findSafeGroundInZone(
		zone: ZoneSpec,
		gatePos: Vector3?,
		basePos: Vector3?,
		isNight: boolean,
		seed: number
	): Vector3?
		local ignored: { Instance } = {}
		for _, entry in ipairs(active) do
			table.insert(ignored, entry.model)
		end
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Character then
				table.insert(ignored, player.Character)
			end
		end

		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		rayParams.FilterDescendantsInstances = ignored
		rayParams.RespectCanCollide = true

		local overlapParams = OverlapParams.new()
		overlapParams.FilterType = Enum.RaycastFilterType.Exclude
		overlapParams.FilterDescendantsInstances = ignored
		overlapParams.RespectCanCollide = true

		for attempt = 0, 11 do
			local angle = (seed * 2.39996 + attempt * (math.pi / 6))
			local t = (attempt % 3) / 2
			local radius = zone.radiusMin + (zone.radiusMax - zone.radiusMin) * t
			local candidate = zone.anchor + Vector3.new(math.cos(angle) * radius, 30, math.sin(angle) * radius)
			local hit = Workspace:Raycast(candidate, Vector3.new(0, -80, 0), rayParams)
			if not hit or not hit.Instance:IsDescendantOf(campus) then
				continue
			end
			if buildings and hit.Instance:IsDescendantOf(buildings) then
				continue
			end
			if hit.Normal.Y < 0.7 then
				continue
			end

			local groundPos = hit.Position
			local distPlayer = nearestPlayerDistance(groundPos)
			local distGate = if gatePos then (groundPos - gatePos).Magnitude else 100
			local distBase = if basePos then (groundPos - basePos).Magnitude else nil

			if not EncounterBalance.isSafeSpawnDistance(distPlayer, distGate, distBase, isNight, limits) then
				continue
			end

			local clearancePos = groundPos + Vector3.new(0, 2.2, 0)
			if #Workspace:GetPartBoundsInBox(CFrame.new(clearancePos), Vector3.new(2, 4, 2), overlapParams) == 0 then
				return groundPos
			end
		end

		return nil
	end

	task.spawn(function()
		while true do
			pruneDefeated()

			if roundStatus.Value == "Won" or roundStatus.Value == "Lost" then
				for _, entry in ipairs(active) do
					if entry.model.Parent then
						entry.model:Destroy()
					end
				end
				table.clear(active)
				break
			end

			if roundStatus.Value == "Running" then
				local zoneCounts = pruneDefeated()
				local isNight = survivalPhase.Value == "Night" or survivalPhase.Value == "SignalGrace"
				local targetCount = EncounterBalance.getTargetCount(activePlayerCount(), isNight, capOverrides)
				local now = os.clock()

				if EncounterBalance.canReplenish(#active, targetCount, lastSpawnAt, now, intervalSeconds) then
					local gatePos = resolveGatePosition(map, campus)
					local basePos = resolveActiveBasePosition(roundState)
					local startZoneIdx = (spawnSeq % #zones) + 1

					for offset = 0, #zones - 1 do
						local zone = zones[((startZoneIdx - 1 + offset) % #zones) + 1]
						local inZone = zoneCounts[zone.name] or 0
						if not EncounterBalance.shouldSpawnInZone(zone.name, inZone, #active, targetCount, isNight) then
							continue
						end

						local groundPos = findSafeGroundInZone(zone, gatePos, basePos, isNight, spawnSeq + offset)
						if groundPos then
							local kind = EncounterBalance.pickEncounterType(spawnSeq, isNight)
							local model: Model
							if kind == "Machine" then
								model = PatrolMachine.Start(
									map,
									groundPos + Vector3.new(0, 2.1, 0),
									applyDamage,
									gunshot,
									waveNotice,
									roundStatus
								)
							else
								model = AmbushCreature.Start(
									map,
									groundPos + Vector3.new(0, 1.6, 0),
									applyDamage,
									gunshot,
									waveNotice,
									roundStatus
								)
							end
							model:SetAttribute("CampusZone", zone.name)
							model:SetAttribute("CampusEncounter", true)
							table.insert(active, { model = model, zone = zone.name, kind = kind })
							lastSpawnAt = now
							spawnSeq += 1
							break
						end
					end
				end
			end

			task.wait(1)
		end
	end)
end

return table.freeze(CampusEncounterService)
