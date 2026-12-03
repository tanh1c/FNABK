--!strict
-- Pure Luau encounter cap scaling, respawn cooldowns, zone budgets, and spawn safety rules.
-- Zero Roblox globals or datatypes so `luau-lsp analyze --platform=standard` and Lune pass cleanly.

export type CapOverrides = {
	maxActiveDay: number?,
	maxActiveNight: number?,
}

export type DistanceLimits = {
	minPlayerDistance: number?,
	minGateDistance: number?,
	minBaseDistance: number?,
	maxGateDistance: number?,
}

export type EncounterKind = "Creature" | "Machine"

local EncounterBalance = {}

EncounterBalance.DEFAULT_INTERVAL_SECONDS = 12
EncounterBalance.DEFAULT_MIN_PLAYER_DISTANCE = 45
EncounterBalance.DEFAULT_MIN_GATE_DISTANCE = 75
EncounterBalance.DEFAULT_MIN_BASE_DISTANCE = 55
EncounterBalance.DEFAULT_MAX_GATE_DISTANCE = 450
EncounterBalance.DEFAULT_MAX_ACTIVE_DAY = 5
EncounterBalance.DEFAULT_MAX_ACTIVE_NIGHT = 8

local DAY_BASE_COUNT = 2
local NIGHT_BASE_COUNT = 4

local ZONE_BUDGETS: { [string]: number } = table.freeze({
	Courtyard = 2,
	NorthPerimeter = 2,
	EastWalkway = 2,
	WestWalkway = 2,
	SouthPlaza = 2,
})
local DEFAULT_ZONE_BUDGET = 2

local function clampPlayers(playerCount: number): number
	if type(playerCount) ~= "number" or playerCount <= 0 then
		return 0
	end
	return math.clamp(math.floor(playerCount), 1, 4)
end

function EncounterBalance.getTargetCount(playerCount: number, isNight: boolean, overrides: CapOverrides?): number
	local players = clampPlayers(playerCount)
	if players == 0 then
		return 0
	end

	local base = if isNight then NIGHT_BASE_COUNT else DAY_BASE_COUNT
	local scaled = base + (players - 1)
	local cap = if isNight
		then (if overrides and overrides.maxActiveNight ~= nil then overrides.maxActiveNight else EncounterBalance.DEFAULT_MAX_ACTIVE_NIGHT)
		else (if overrides and overrides.maxActiveDay ~= nil then overrides.maxActiveDay else EncounterBalance.DEFAULT_MAX_ACTIVE_DAY)

	if cap <= 0 then
		return 0
	end
	return math.min(scaled, cap)
end

function EncounterBalance.getZoneBudget(zoneName: string, isNight: boolean): number
	local base = ZONE_BUDGETS[zoneName] or DEFAULT_ZONE_BUDGET
	return if isNight then base + 1 else base
end

function EncounterBalance.shouldSpawnInZone(
	zoneName: string,
	currentInZone: number,
	totalActive: number,
	targetTotal: number,
	isNight: boolean,
	explicitBudget: number?
): boolean
	if targetTotal <= 0 or totalActive >= targetTotal then
		return false
	end
	if currentInZone < 0 then
		return false
	end
	local budget = explicitBudget or EncounterBalance.getZoneBudget(zoneName, isNight)
	return currentInZone < budget
end

function EncounterBalance.pickEncounterType(seedIndex: number, isNight: boolean): EncounterKind
	local normalized = math.abs(math.floor(seedIndex))
	if isNight then
		if normalized % 2 == 0 then
			return "Machine"
		end
		return "Creature"
	end
	if normalized % 3 == 0 then
		return "Machine"
	end
	return "Creature"
end

function EncounterBalance.isSafeSpawnDistance(
	distToNearestPlayer: number,
	distToGate: number,
	distToActiveBase: number?,
	_isNight: boolean,
	limits: DistanceLimits?
): boolean
	local minPlayer = if limits and limits.minPlayerDistance ~= nil
		then limits.minPlayerDistance
		else EncounterBalance.DEFAULT_MIN_PLAYER_DISTANCE
	local minGate = if limits and limits.minGateDistance ~= nil
		then limits.minGateDistance
		else EncounterBalance.DEFAULT_MIN_GATE_DISTANCE
	local minBase = if limits and limits.minBaseDistance ~= nil
		then limits.minBaseDistance
		else EncounterBalance.DEFAULT_MIN_BASE_DISTANCE
	local maxGate = if limits and limits.maxGateDistance ~= nil
		then limits.maxGateDistance
		else EncounterBalance.DEFAULT_MAX_GATE_DISTANCE

	if distToNearestPlayer < minPlayer then
		return false
	end
	if distToGate < minGate or distToGate > maxGate then
		return false
	end
	if distToActiveBase ~= nil and distToActiveBase < minBase then
		return false
	end
	return true
end

function EncounterBalance.canReplenish(
	activeCount: number,
	targetCount: number,
	lastSpawnAt: number,
	now: number,
	cooldownSeconds: number?
): boolean
	if activeCount >= targetCount or targetCount <= 0 then
		return false
	end
	local cooldown = if cooldownSeconds ~= nil then cooldownSeconds else EncounterBalance.DEFAULT_INTERVAL_SECONDS
	return (now - lastSpawnAt) >= cooldown
end

return table.freeze(EncounterBalance)
