--!strict
-- Pure Luau enemy presentation profiles, health-bar visibility rules, and status badge priority.
-- Zero Roblox service dependencies so headless Lune tests can require this module directly.

export type EnemyProfile = {
	displayName: string,
	defaultMaxHealth: number,
	accentColor: Color3,
	barColor: Color3,
	iconKind: string,
}

export type BadgeTone = "danger" | "warning" | "uv" | "accent" | "muted"

local MAX_HEALTH_BAR_DISTANCE = 68
local PROXIMITY_REVEAL_DISTANCE = 28
local CRITICAL_HP_RATIO = 0.35

local PROFILES: { [string]: EnemyProfile } = table.freeze({
	Mimic = table.freeze({
		displayName = "Mimic",
		defaultMaxHealth = 75,
		accentColor = Color3.fromRGB(220, 74, 72),
		barColor = Color3.fromRGB(220, 74, 72),
		iconKind = "mimic",
	}),
	Creature = table.freeze({
		displayName = "Ambush Creature",
		defaultMaxHealth = 60,
		accentColor = Color3.fromRGB(224, 132, 62),
		barColor = Color3.fromRGB(224, 114, 62),
		iconKind = "creature",
	}),
	Machine = table.freeze({
		displayName = "Patrol Machine",
		defaultMaxHealth = 90,
		accentColor = Color3.fromRGB(72, 178, 226),
		barColor = Color3.fromRGB(224, 164, 72),
		iconKind = "machine",
	}),
	Student = table.freeze({
		displayName = "Survivor",
		defaultMaxHealth = 100,
		accentColor = Color3.fromRGB(34, 193, 168),
		barColor = Color3.fromRGB(94, 184, 118),
		iconKind = "student",
	}),
})

local DEFAULT_PROFILE: EnemyProfile = table.freeze({
	displayName = "Hostile",
	defaultMaxHealth = 75,
	accentColor = Color3.fromRGB(220, 74, 72),
	barColor = Color3.fromRGB(220, 74, 72),
	iconKind = "hostile",
})

local EnemyPresentationConfig = {}

function EnemyPresentationConfig.getProfile(npcType: string): EnemyProfile
	local profile = PROFILES[npcType]
	if profile ~= nil then
		return profile
	end
	return DEFAULT_PROFILE
end

function EnemyPresentationConfig.computeHpRatio(hp: number, maxHp: number): number
	if hp ~= hp or maxHp ~= maxHp or maxHp <= 0 then
		return 0
	end
	local ratio = hp / maxHp
	if ratio ~= ratio then
		return 0
	end
	return math.clamp(ratio, 0, 1)
end

function EnemyPresentationConfig.shouldShowHealthBar(
	npcType: string,
	state: string,
	hp: number,
	maxHp: number,
	distance: number,
	windup: boolean
): boolean
	if distance ~= distance or distance > MAX_HEALTH_BAR_DISTANCE then
		return false
	end

	local damaged = hp == hp and maxHp == maxHp and hp < maxHp

	if npcType == "Mimic" then
		-- Strict non-spoiler rule: never reveal a disguised/suspicious full-HP Mimic.
		if (state == "Disguise" or state == "Suspicious") and not damaged then
			return false
		end
		return damaged
			or state == "Chase"
			or state == "Attack"
			or state == "Search"
			or state == "Stunned"
			or state == "Defeated"
			or state == "Retreat"
	elseif npcType == "Student" then
		if state == "Idle" and not damaged then
			return false
		end
		return damaged
			or state == "Defending"
			or state == "Fleeing"
			or state == "Incapacitated"
	end

	-- Creature, Machine, and any fallback hostile NPC.
	return damaged
		or windup
		or state == "Chase"
		or state == "Investigate"
		or state == "Attack"
		or state == "Stunned"
		or distance <= PROXIMITY_REVEAL_DISTANCE
end

function EnemyPresentationConfig.resolveStatusBadge(
	_npcType: string,
	state: string,
	hp: number,
	maxHp: number,
	windup: boolean,
	stunRemaining: number
): (string?, BadgeTone)
	if state == "Defeated" then
		return "DEFEATED", "muted"
	end
	if state == "Incapacitated" then
		return "INCAPACITATED", "danger"
	end
	if windup then
		return "WINDUP", "warning"
	end
	if state == "Stunned" or (stunRemaining == stunRemaining and stunRemaining > 0) then
		if stunRemaining == stunRemaining and stunRemaining > 0 then
			return string.format("STUNNED %.1fs", stunRemaining), "uv"
		end
		return "STUNNED", "uv"
	end
	if state == "Attack" then
		return "ATTACK", "danger"
	end
	if state == "Chase" then
		return "CHASE", "danger"
	end
	if state == "Investigate" or state == "Search" then
		return string.upper(state), "warning"
	end
	if state == "Defending" then
		return "DEFENDING", "accent"
	end
	if state == "Fleeing" then
		return "FLEEING", "warning"
	end

	local ratio = EnemyPresentationConfig.computeHpRatio(hp, maxHp)
	if ratio <= CRITICAL_HP_RATIO then
		return "CRITICAL", "danger"
	end

	return nil, "muted"
end

return table.freeze(EnemyPresentationConfig)
