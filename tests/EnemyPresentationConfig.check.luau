local Config = require(game.ReplicatedStorage.FNABKShared.EnemyPresentationConfig)

local function isFinite(n: number): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- Profiles: all 4 NPC types + safe fallback
do
	for _, kind in { "Mimic", "Creature", "Machine", "Student" } do
		local profile = Config.getProfile(kind)
		assert(type(profile.displayName) == "string" and #profile.displayName > 0, `missing displayName for {kind}`)
		assert(profile.defaultMaxHealth > 0, `invalid defaultMaxHealth for {kind}`)
		assert(profile.accentColor ~= nil, `missing accentColor for {kind}`)
		assert(profile.barColor ~= nil, `missing barColor for {kind}`)
		assert(type(profile.iconKind) == "string" and #profile.iconKind > 0, `missing iconKind for {kind}`)
	end

	local fallback = Config.getProfile("UnknownType")
	assert(fallback.defaultMaxHealth > 0 and #fallback.displayName > 0, "fallback profile must be valid")
end

-- computeHpRatio: [0, 1], NaN-safe, zero/negative maxHp safe
do
	assert(Config.computeHpRatio(50, 100) == 0.5)
	assert(Config.computeHpRatio(0, 100) == 0)
	assert(Config.computeHpRatio(-10, 100) == 0)
	assert(Config.computeHpRatio(150, 100) == 1)
	assert(Config.computeHpRatio(0 / 0, 100) == 0)
	assert(Config.computeHpRatio(50, 0 / 0) == 0)
	assert(Config.computeHpRatio(50, 0) == 0)
	assert(Config.computeHpRatio(50, -20) == 0)
	assert(isFinite(Config.computeHpRatio(math.huge, math.huge)))
end

-- Mimic non-spoiler health bar rules
do
	assert(Config.shouldShowHealthBar("Mimic", "Disguise", 75, 75, 5, false) == false, "disguised full-HP Mimic must hide bar even at 5 studs")
	assert(Config.shouldShowHealthBar("Mimic", "Suspicious", 75, 75, 5, false) == false, "suspicious full-HP Mimic must hide bar even at 5 studs")
	assert(Config.shouldShowHealthBar("Mimic", "Disguise", 60, 75, 20, false) == true, "damaged Mimic must show bar")
	for _, revealedState in { "Chase", "Attack", "Search", "Stunned", "Defeated" } do
		assert(Config.shouldShowHealthBar("Mimic", revealedState, 75, 75, 30, false) == true, `revealed Mimic ({revealedState}) must show bar`)
	end
	assert(Config.shouldShowHealthBar("Mimic", "Chase", 75, 75, 69, false) == false, "Mimic beyond 68 studs must hide bar")
end

-- Student health bar rules
do
	assert(Config.shouldShowHealthBar("Student", "Idle", 100, 100, 10, false) == false, "healthy Idle Student must hide bar")
	assert(Config.shouldShowHealthBar("Student", "Idle", 80, 100, 20, false) == true, "injured Student must show bar")
	assert(Config.shouldShowHealthBar("Student", "Defending", 100, 100, 20, false) == true, "Defending Student must show bar")
	assert(Config.shouldShowHealthBar("Student", "Fleeing", 100, 100, 20, false) == true, "Fleeing Student must show bar")
	assert(Config.shouldShowHealthBar("Student", "Incapacitated", 100, 100, 20, false) == true, "Incapacitated Student must show bar")
end

-- Creature / Machine health bar rules
do
	assert(Config.shouldShowHealthBar("Creature", "Hidden", 60, 60, 40, false) == false, "far hidden full-HP Creature must hide bar")
	assert(Config.shouldShowHealthBar("Creature", "Hidden", 60, 60, 28, false) == true, "Creature within 28 studs must show bar")
	assert(Config.shouldShowHealthBar("Creature", "Hidden", 60, 60, 40, true) == true, "winding-up Creature must show bar")
	assert(Config.shouldShowHealthBar("Machine", "Patrol", 90, 90, 45, false) == false, "far patrolling full-HP Machine must hide bar")
	assert(Config.shouldShowHealthBar("Machine", "Investigate", 90, 90, 45, false) == true, "investigating Machine must show bar")
	assert(Config.shouldShowHealthBar("Machine", "Chase", 90, 90, 69, false) == false, "Machine beyond 68 studs must hide bar")
end

-- resolveStatusBadge priority: Defeated > Incapacitated > windup > Stunned > Attack > Chase > Investigate/Search > Defending > Fleeing > CRITICAL > nil
do
	local text, tone

	text, tone = Config.resolveStatusBadge("Mimic", "Defeated", 10, 75, true, 2.0)
	assert(text == "DEFEATED" and tone == "muted", "Defeated must outrank windup, stun, and critical")

	text, tone = Config.resolveStatusBadge("Student", "Incapacitated", 10, 100, true, 1.0)
	assert(text == "INCAPACITATED" and tone == "danger", "Incapacitated must outrank windup and stun")

	text, tone = Config.resolveStatusBadge("Creature", "Chase", 10, 60, true, 1.5)
	assert(text == "WINDUP" and tone == "warning", "windup must outrank Stunned, Chase, and CRITICAL")

	text, tone = Config.resolveStatusBadge("Mimic", "Chase", 10, 75, false, 1.2)
	assert(text ~= nil and string.find(text, "STUNNED", 1, true) ~= nil and tone == "uv", "Stunned must outrank Chase and CRITICAL")

	text, tone = Config.resolveStatusBadge("Machine", "Attack", 10, 90, false, 0)
	assert(text == "ATTACK" and tone == "danger", "Attack must outrank Chase and CRITICAL")

	text, tone = Config.resolveStatusBadge("Creature", "Chase", 10, 60, false, 0)
	assert(text == "CHASE" and tone == "danger", "Chase must outrank CRITICAL")

	text, tone = Config.resolveStatusBadge("Creature", "Investigate", 10, 60, false, 0)
	assert(text == "INVESTIGATE" and tone == "warning")

	text, tone = Config.resolveStatusBadge("Mimic", "Search", 10, 75, false, 0)
	assert(text == "SEARCH" and tone == "warning")

	text, tone = Config.resolveStatusBadge("Student", "Defending", 10, 100, false, 0)
	assert(text == "DEFENDING" and tone == "accent")

	text, tone = Config.resolveStatusBadge("Student", "Fleeing", 10, 100, false, 0)
	assert(text == "FLEEING" and tone == "warning")

	text, tone = Config.resolveStatusBadge("Machine", "Patrol", 30, 90, false, 0)
	assert(text == "CRITICAL" and tone == "danger", "HP ratio <= 0.35 in non-priority state must return CRITICAL")

	text, tone = Config.resolveStatusBadge("Mimic", "Disguise", 75, 75, false, 0)
	assert(text == nil and tone == "muted", "healthy disguised Mimic must have nil badge")
end

return "EnemyPresentationConfig checks passed"
