--!strict
-- Replicates lightweight player presence (5 Hz position/yaw + ProximityPrompt hold/tap state)
-- via Player attributes so client systems (map, procedural interaction poses) stay in sync.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")

local SYNC_INTERVAL = 0.2 -- 5 Hz
local POS_THRESHOLD = 0.35 -- studs
local YAW_THRESHOLD = 0.08 -- radians

type PresenceCache = {
	lastPos: Vector3?,
	lastYaw: number?,
	tapSeq: number,
	conns: { RBXScriptConnection },
	diedConn: RBXScriptConnection?,
}

local playerCaches: { [Player]: PresenceCache } = {}

local function angleDelta(a: number, b: number): number
	local diff = a - b
	if diff > math.pi then
		diff -= 2 * math.pi
	elseif diff < -math.pi then
		diff += 2 * math.pi
	end
	return math.abs(diff)
end

local function classifyPrompt(prompt: ProximityPrompt): "Kneel" | "Reach"
	local lowerName = string.lower(prompt.Name)
	if
		string.find(lowerName, "revive", 1, true) ~= nil
		or string.find(lowerName, "generator", 1, true) ~= nil
		or string.find(lowerName, "restorepower", 1, true) ~= nil
		or string.find(lowerName, "barricade", 1, true) ~= nil
		or string.find(lowerName, "repair", 1, true) ~= nil
	then
		return "Kneel"
	end
	return "Reach"
end

local function clearPromptHold(player: Player)
	if player:GetAttribute("FNABKPromptHold") ~= "" then
		player:SetAttribute("FNABKPromptHold", "")
	end
end

local function bindCharacter(player: Player, cache: PresenceCache, character: Model)
	if cache.diedConn ~= nil then
		cache.diedConn:Disconnect()
		cache.diedConn = nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid ~= nil then
		cache.diedConn = humanoid.Died:Connect(function()
			clearPromptHold(player)
		end)
	end
end

local function watchPlayer(player: Player)
	if playerCaches[player] ~= nil then
		return
	end

	player:SetAttribute("FNABKPromptHold", "")
	player:SetAttribute("FNABKPromptTapSeq", 0)

	local cache: PresenceCache = {
		lastPos = nil,
		lastYaw = nil,
		tapSeq = 0,
		conns = {},
		diedConn = nil,
	}

	local addedConn = player.CharacterAdded:Connect(function(character: Model)
		cache.lastPos = nil
		cache.lastYaw = nil
		clearPromptHold(player)
		bindCharacter(player, cache, character)
	end)

	local removingConn = player.CharacterRemoving:Connect(function()
		if cache.diedConn ~= nil then
			cache.diedConn:Disconnect()
			cache.diedConn = nil
		end
		cache.lastPos = nil
		cache.lastYaw = nil
		clearPromptHold(player)
	end)

	cache.conns = { addedConn, removingConn }
	playerCaches[player] = cache

	if player.Character ~= nil then
		bindCharacter(player, cache, player.Character)
	end
end

local function unwatchPlayer(player: Player)
	local cache = playerCaches[player]
	if cache == nil then
		return
	end
	playerCaches[player] = nil
	if cache.diedConn ~= nil then
		cache.diedConn:Disconnect()
		cache.diedConn = nil
	end
	for _, conn in ipairs(cache.conns) do
		conn:Disconnect()
	end
	clearPromptHold(player)
end

for _, player in ipairs(Players:GetPlayers()) do
	watchPlayer(player)
end
Players.PlayerAdded:Connect(watchPlayer)
Players.PlayerRemoving:Connect(unwatchPlayer)

ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt: ProximityPrompt, player: Player)
	if playerCaches[player] == nil then
		return
	end
	player:SetAttribute("FNABKPromptHold", classifyPrompt(prompt))
end)

ProximityPromptService.PromptButtonHoldEnded:Connect(function(_prompt: ProximityPrompt, player: Player)
	if playerCaches[player] == nil then
		return
	end
	clearPromptHold(player)
end)

ProximityPromptService.PromptTriggered:Connect(function(_prompt: ProximityPrompt, player: Player)
	local cache = playerCaches[player]
	if cache == nil then
		return
	end
	clearPromptHold(player)
	cache.tapSeq += 1
	player:SetAttribute("FNABKPromptTapSeq", cache.tapSeq)
end)

local elapsed = 0
RunService.Heartbeat:Connect(function(dt: number)
	elapsed += dt
	if elapsed < SYNC_INTERVAL then
		return
	end
	elapsed -= SYNC_INTERVAL
	if elapsed >= SYNC_INTERVAL then
		elapsed = 0
	end

	for _, player in ipairs(Players:GetPlayers()) do
		local cache = playerCaches[player]
		local character = player.Character
		if cache ~= nil and character ~= nil then
			local hrp = character:FindFirstChild("HumanoidRootPart")
			if hrp ~= nil and hrp:IsA("BasePart") then
				local pos = hrp.Position
				local _, yaw, _ = hrp.CFrame:ToOrientation()
				local moved = cache.lastPos == nil or (pos - cache.lastPos).Magnitude > POS_THRESHOLD
				local turned = cache.lastYaw == nil or angleDelta(yaw, cache.lastYaw) > YAW_THRESHOLD
				if moved or turned then
					cache.lastPos = pos
					cache.lastYaw = yaw
					player:SetAttribute("FNABKMapPos", pos)
					player:SetAttribute("FNABKMapYaw", yaw)
				end
			end
		end
	end
end)
