--!strict
--[[
	FNABK Live Studio Playtest QA Verification Script (Read-Only).

	HOW TO RUN:
	- Studio Playtest (Server): View > Command Bar (switch context to Server),
	  paste or require this script and execute.
	- MCP `execute_luau` on `Server` during Playtest.

	Safety:
	- Strictly READ-ONLY. Never mutates gameplay state, attributes, instances, or .rbxl files.
	- Uses FindFirstChild (never WaitForChild) so missing instances fail fast without yielding.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

type CheckLevel = "PASS" | "WARN" | "FAIL"

local lines: { string } = {}
local passedCount = 0
local warnedCount = 0
local failedCount = 0

local function record(level: CheckLevel, section: string, message: string)
	if level == "PASS" then
		passedCount += 1
	elseif level == "WARN" then
		warnedCount += 1
	else
		failedCount += 1
	end
	table.insert(lines, string.format("[FNABK][QA][%s] %s: %s", level, section, message))
end

local function isFiniteNumber(value: unknown): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function isValidCoordVector(value: unknown): boolean
	if typeof(value) ~= "Vector3" then
		return false
	end
	return isFiniteNumber(value.X)
		and isFiniteNumber(value.Y)
		and isFiniteNumber(value.Z)
		and math.abs(value.X) < 100000
		and math.abs(value.Y) < 100000
		and math.abs(value.Z) < 100000
end

local function getSharedModule(name: string): (boolean, any)
	local sharedFolder = ReplicatedStorage:FindFirstChild("FNABKShared")
	if not sharedFolder then
		return false, "ReplicatedStorage.FNABKShared not found"
	end
	local moduleScript = sharedFolder:FindFirstChild(name)
	if not moduleScript or not moduleScript:IsA("ModuleScript") then
		return false, string.format("ReplicatedStorage.FNABKShared.%s ModuleScript not found", name)
	end
	local ok, result = pcall(require, moduleScript :: any)
	if not ok then
		return false, string.format("Failed to require %s: %s", name, tostring(result))
	end
	return true, result
end

-- Runtime context check (informational)
if not RunService:IsRunning() or not RunService:IsServer() then
	record(
		"WARN",
		"Runtime",
		string.format(
			"Expected Playtest Server context (IsRunning=%s, IsServer=%s); runtime checks may fail.",
			tostring(RunService:IsRunning()),
			tostring(RunService:IsServer())
		)
	)
end

-- 1. Campus & 23 Base Claims (SURV-03)
do
	local campus = Workspace:FindFirstChild("FNABK_Campus_PixelBuildings_PhaseC_v6")
	local buildingsFolder = if campus then campus:FindFirstChild("Buildings") else nil
	if not campus or not campus:IsA("Model") or not buildingsFolder then
		record("FAIL", "SURV-03 Campus", "Workspace.FNABK_Campus_PixelBuildings_PhaseC_v6.Buildings missing")
	else
		local buildingModels = 0
		for _, child in ipairs(buildingsFolder:GetChildren()) do
			if child:IsA("Model") then
				buildingModels += 1
			end
		end
		if buildingModels == 23 then
			record("PASS", "SURV-03 Campus", "Buildings contains 23 Models")
		else
			record("FAIL", "SURV-03 Campus", string.format("Expected 23 building Models, found %d", buildingModels))
		end
	end

	local claimPoints = Workspace:FindFirstChild("FNABKBaseClaimPoints")
	if not claimPoints then
		record("FAIL", "SURV-03 BaseClaims", "Workspace.FNABKBaseClaimPoints missing")
	else
		local totalAnchors = 0
		local anchorsWithPrompt = 0
		for _, child in ipairs(claimPoints:GetChildren()) do
			totalAnchors += 1
			if child:FindFirstChildWhichIsA("ProximityPrompt") then
				anchorsWithPrompt += 1
			end
		end
		if totalAnchors == 23 and anchorsWithPrompt == 23 then
			record("PASS", "SURV-03 BaseClaims", "23 claim anchors with ProximityPrompts present")
		else
			record(
				"FAIL",
				"SURV-03 BaseClaims",
				string.format("Expected 23 claim anchors with ProximityPrompts, found %d/%d", anchorsWithPrompt, totalAnchors)
			)
		end
	end
end

local roundState = ReplicatedStorage:FindFirstChild("FNABKRoundState")

-- 2. Rescue Objectives (SURV-01)
do
	local objectives = if roundState then roundState:FindFirstChild("RescueObjectives") else nil
	if not objectives then
		record("FAIL", "SURV-01 RescueObjectives", "ReplicatedStorage.FNABKRoundState.RescueObjectives missing")
	else
		local stationSummary: { string } = {}
		local stationErrors: { string } = {}
		for _, kind in ipairs({ "Power", "Frequency", "Transmitter" }) do
			local flag = objectives:FindFirstChild(kind)
			if not flag or not flag:IsA("BoolValue") then
				table.insert(stationErrors, kind .. " BoolValue missing")
			else
				local building = flag:GetAttribute("Building")
				local position = flag:GetAttribute("Position")
				if type(building) ~= "string" or building == "" then
					table.insert(stationErrors, kind .. " missing Building attribute")
				elseif not isValidCoordVector(position) then
					table.insert(stationErrors, kind .. " invalid Position attribute")
				else
					local pos = position :: Vector3
					table.insert(
						stationSummary,
						string.format("%s@%s(%.1f,%.1f,%.1f)", kind, building, pos.X, pos.Y, pos.Z)
					)
				end
			end
		end

		local signalSent = objectives:FindFirstChild("SignalSent")
		if not signalSent or not signalSent:IsA("BoolValue") then
			table.insert(stationErrors, "SignalSent BoolValue missing")
		end

		if #stationErrors == 0 then
			local sentState = (signalSent :: BoolValue).Value
			record(
				"PASS",
				"SURV-01 RescueObjectives",
				string.format("%s; SignalSent=%s", table.concat(stationSummary, ", "), tostring(sentState))
			)
		else
			record("FAIL", "SURV-01 RescueObjectives", table.concat(stationErrors, "; "))
		end
	end
end

-- 3. Streaming-Safe Footprints (SURV-12)
do
	local footprintsValue = if roundState then roundState:FindFirstChild("CampusFootprints") else nil
	if not footprintsValue or not footprintsValue:IsA("StringValue") or footprintsValue.Value == "" then
		record("FAIL", "SURV-12 Footprints", "FNABKRoundState.CampusFootprints StringValue missing or empty")
	else
		local codecOk, codecOrErr = getSharedModule("MapFootprintCodec")
		if not codecOk then
			record("FAIL", "SURV-12 Footprints", tostring(codecOrErr))
		else
			local decodeOk, decoded = pcall(function()
				return HttpService:JSONDecode(footprintsValue.Value)
			end)
			if not decodeOk then
				record("FAIL", "SURV-12 Footprints", "JSONDecode failed: " .. tostring(decoded))
			else
				local payload = (codecOrErr :: any).normalizePayload(decoded)
				if not payload then
					record("FAIL", "SURV-12 Footprints", "MapFootprintCodec.normalizePayload returned nil")
				else
					local buildingCount = #payload.buildings
					local hasField = payload.field ~= nil
					local hasSpawn = payload.spawn ~= nil
					if buildingCount == 23 and hasField and hasSpawn then
						record("PASS", "SURV-12 Footprints", "Decoded 23 buildings + field + spawn")
					else
						record(
							"FAIL",
							"SURV-12 Footprints",
							string.format(
								"Incomplete payload (buildings=%d, field=%s, spawn=%s)",
								buildingCount,
								tostring(hasField),
								tostring(hasSpawn)
							)
						)
					end
				end
			end
		end
	end
end

-- 4. Zero Broken Legacy Assets (Sanitizer)
do
	local rulesOk, rulesOrErr = getSharedModule("AssetSanitizerRules")
	if not rulesOk then
		record("FAIL", "Sanitizer", tostring(rulesOrErr))
	else
		local isBlockedAssetId: (string, string?) -> boolean = (rulesOrErr :: any).isBlockedAssetId
		local blockedCount = 0
		local samples: { string } = {}

		local function checkProp(inst: Instance, propName: string, className: string)
			local ok, value = pcall(function()
				return (inst :: any)[propName]
			end)
			if ok and type(value) == "string" and isBlockedAssetId(value, className) then
				blockedCount += 1
				if #samples < 5 then
					table.insert(samples, string.format("%s.%s=%s", inst:GetFullName(), propName, value))
				end
			end
		end

		local function scanInstance(inst: Instance)
			if inst:IsA("Sound") then
				checkProp(inst, "SoundId", "Sound")
			elseif inst:IsA("Animation") then
				checkProp(inst, "AnimationId", "Animation")
			elseif inst:IsA("SpecialMesh") then
				checkProp(inst, "MeshId", "SpecialMesh")
				checkProp(inst, "TextureId", "SpecialMesh")
			elseif inst:IsA("Decal") or inst:IsA("Texture") then
				checkProp(inst, "Texture", inst.ClassName)
			end
		end

		for _, root in ipairs({ Workspace :: Instance, ServerStorage :: Instance }) do
			scanInstance(root)
			for _, desc in ipairs(root:GetDescendants()) do
				scanInstance(desc)
			end
		end

		if blockedCount == 0 then
			record("PASS", "Sanitizer", "0 blocked legacy assets in Workspace & ServerStorage")
		else
			record(
				"FAIL",
				"Sanitizer",
				string.format("%d blocked assets remain (e.g. %s)", blockedCount, table.concat(samples, "; "))
			)
		end
	end
end

-- 5. Release Config Guards
do
	local cfgOk, cfgOrErr = getSharedModule("GameConfig")
	if not cfgOk then
		record("FAIL", "ConfigGuards", tostring(cfgOrErr))
	else
		local config = cfgOrErr :: { [string]: any }
		if config.enableLegacyA01Missions == false then
			record("PASS", "ConfigGuards", "GameConfig.enableLegacyA01Missions == false")
		else
			record(
				"FAIL",
				"ConfigGuards",
				string.format("GameConfig.enableLegacyA01Missions is %s (expected false)", tostring(config.enableLegacyA01Missions))
			)
		end

		if config.enablePrivateCustomAnimations == false then
			record("PASS", "ConfigGuards", "GameConfig.enablePrivateCustomAnimations == false")
		else
			record(
				"FAIL",
				"ConfigGuards",
				string.format(
					"GameConfig.enablePrivateCustomAnimations is %s (expected false)",
					tostring(config.enablePrivateCustomAnimations)
				)
			)
		end

		if config.maxPlayers == 4 then
			record("PASS", "ConfigGuards", "GameConfig.maxPlayers == 4")
		else
			record(
				"FAIL",
				"ConfigGuards",
				string.format("GameConfig.maxPlayers is %s (expected 4)", tostring(config.maxPlayers))
			)
		end
	end

	if Players.MaxPlayers == 4 then
		record("PASS", "Players.MaxPlayers", "Live Players.MaxPlayers == 4")
	else
		record(
			"WARN",
			"Players.MaxPlayers",
			string.format(
				"Live Players.MaxPlayers is %d (expected 4; update in Studio Game Settings > Players)",
				Players.MaxPlayers
			)
		)
	end

	local streamingMsg = string.format(
		"StreamingEnabled=%s, StreamingMinRadius=%d, StreamingTargetRadius=%d",
		tostring(Workspace.StreamingEnabled),
		Workspace.StreamingMinRadius,
		Workspace.StreamingTargetRadius
	)
	if Workspace.StreamingEnabled then
		record("PASS", "Streaming", streamingMsg)
	else
		record("WARN", "Streaming", streamingMsg .. " (enable StreamingEnabled=true for release)")
	end
end

-- 6. Active Survival Loop Health
do
	if not roundState then
		record("FAIL", "SurvivalLoop", "ReplicatedStorage.FNABKRoundState missing")
	else
		local roundStatus = roundState:FindFirstChild("RoundStatus")
		local survivalDay = roundState:FindFirstChild("SurvivalDay")
		local survivalPhase = roundState:FindFirstChild("SurvivalPhase")

		local statusOk = roundStatus ~= nil and roundStatus:IsA("StringValue") and roundStatus.Value == "Running"
		local dayOk = survivalDay ~= nil
			and (survivalDay:IsA("IntValue") or survivalDay:IsA("NumberValue"))
			and survivalDay.Value >= 1
		local phaseOk = survivalPhase ~= nil and survivalPhase:IsA("StringValue") and survivalPhase.Value ~= ""

		local statusText = if roundStatus and roundStatus:IsA("StringValue") then roundStatus.Value else "missing"
		local dayText = if survivalDay and (survivalDay:IsA("IntValue") or survivalDay:IsA("NumberValue"))
			then tostring(survivalDay.Value)
			else "missing"
		local phaseText = if survivalPhase and survivalPhase:IsA("StringValue") then survivalPhase.Value else "missing"

		if statusOk and dayOk and phaseOk then
			record(
				"PASS",
				"SurvivalLoop",
				string.format("RoundStatus=%s, SurvivalDay=%s, SurvivalPhase=%s", statusText, dayText, phaseText)
			)
		else
			record(
				"FAIL",
				"SurvivalLoop",
				string.format(
					"Unhealthy round state (RoundStatus=%s, SurvivalDay=%s, SurvivalPhase=%s)",
					statusText,
					dayText,
					phaseText
				)
			)
		end
	end

	local graybox = Workspace:FindFirstChild("FNABKGraybox")
	if not graybox then
		record("FAIL", "GrayboxEntities", "Workspace.FNABKGraybox missing")
	else
		local hasMimic = false
		local hasCreature = false
		local hasMachine = false
		local studentCount = 0

		for _, desc in ipairs(graybox:GetDescendants()) do
			if desc:IsA("Model") then
				local npcType = desc:GetAttribute("NPCType")
				if desc.Name == "Mimic" or npcType == "Mimic" then
					hasMimic = true
				elseif desc.Name == "ListeningCreature" or npcType == "Creature" then
					hasCreature = true
				elseif desc.Name == "PatrolMachine" or npcType == "Machine" then
					hasMachine = true
				elseif npcType == "Student" then
					studentCount += 1
				end
			end
		end

		if hasMimic and hasCreature and hasMachine and studentCount >= 1 then
			record(
				"PASS",
				"GrayboxEntities",
				string.format("Mimic=true, ListeningCreature=true, PatrolMachine=true, Survivors=%d", studentCount)
			)
		else
			local missing: { string } = {}
			if not hasMimic then
				table.insert(missing, "Mimic")
			end
			if not hasCreature then
				table.insert(missing, "ListeningCreature")
			end
			if not hasMachine then
				table.insert(missing, "PatrolMachine")
			end
			if studentCount < 1 then
				table.insert(missing, "Survivor NPCs")
			end
			record("FAIL", "GrayboxEntities", "Missing in FNABKGraybox: " .. table.concat(missing, ", "))
		end
	end
end

local header = string.format(
	"[FNABK][QA] Summary: %d passed / %d warned / %d failed",
	passedCount,
	warnedCount,
	failedCount
)
local report = header .. "\n" .. table.concat(lines, "\n")
print(report)
return report
