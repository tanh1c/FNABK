-- Pure-logic checks for EncounterBalance (day/night scaling, zone budgets, distance guards, deterministic picks).
local EncounterBalance = require(game.ReplicatedStorage.FNABKShared.EncounterBalance)

-- Player count scaling & Day vs Night caps.
assert(EncounterBalance.getTargetCount(0, false) == 0, "0 players should target 0 day encounters")
assert(EncounterBalance.getTargetCount(0, true) == 0, "0 players should target 0 night encounters")

local prevDay = 0
local prevNight = 0
for players = 1, 4 do
	local dayTarget = EncounterBalance.getTargetCount(players, false)
	local nightTarget = EncounterBalance.getTargetCount(players, true)
	assert(dayTarget > 0, "Day target must be positive when players >= 1")
	assert(nightTarget > dayTarget, "Night target must exceed day target")
	assert(dayTarget >= prevDay, "Day target must scale monotonically")
	assert(nightTarget >= prevNight, "Night target must scale monotonically")
	prevDay, prevNight = dayTarget, nightTarget
end

-- Cap overrides.
assert(EncounterBalance.getTargetCount(4, false, { maxActiveDay = 3 }) == 3, "Day cap override must apply")
assert(EncounterBalance.getTargetCount(4, true, { maxActiveNight = 5 }) == 5, "Night cap override must apply")
assert(EncounterBalance.getTargetCount(4, false, { maxActiveDay = 0 }) == 0, "Zero cap override must return 0")

-- Zone budgets.
assert(EncounterBalance.shouldSpawnInZone("Courtyard", 0, 0, 2, false) == true)
assert(EncounterBalance.shouldSpawnInZone("Courtyard", 2, 2, 4, false) == false, "Zone budget reached")
assert(EncounterBalance.shouldSpawnInZone("Courtyard", 2, 2, 4, true) == true, "Night budget expands zone cap")
assert(EncounterBalance.shouldSpawnInZone("Courtyard", 0, 4, 4, true) == false, "Global cap reached")
assert(EncounterBalance.shouldSpawnInZone("Courtyard", -1, 0, 4, false) == false, "Negative count rejected")

-- Deterministic encounter picks.
local seenCreature = false
local seenMachine = false
for i = 0, 11 do
	local dayPick = EncounterBalance.pickEncounterType(i, false)
	local nightPick = EncounterBalance.pickEncounterType(i, true)
	assert(dayPick == EncounterBalance.pickEncounterType(i, false), "Day pick must be deterministic")
	assert(nightPick == EncounterBalance.pickEncounterType(i, true), "Night pick must be deterministic")
	assert(dayPick == "Creature" or dayPick == "Machine")
	assert(nightPick == "Creature" or nightPick == "Machine")
	if dayPick == "Creature" or nightPick == "Creature" then
		seenCreature = true
	end
	if dayPick == "Machine" or nightPick == "Machine" then
		seenMachine = true
	end
end
assert(seenCreature and seenMachine, "Both Creature and Machine must be reachable")

-- Distance safety guards (Gate 1, players, Day ActiveBase).
assert(EncounterBalance.isSafeSpawnDistance(60, 100, 80, false) == true, "Safe distances should pass")
assert(EncounterBalance.isSafeSpawnDistance(60, 100, nil, false) == true, "Nil ActiveBase should pass")
assert(EncounterBalance.isSafeSpawnDistance(30, 100, 80, false) == false, "Too close to player must fail")
assert(EncounterBalance.isSafeSpawnDistance(60, 50, 80, false) == false, "Too close to Gate 1 must fail")
assert(EncounterBalance.isSafeSpawnDistance(60, 500, 80, false) == false, "Beyond max Gate 1 range must fail")
assert(EncounterBalance.isSafeSpawnDistance(60, 100, 30, false) == false, "Too close to Day ActiveBase must fail")
assert(EncounterBalance.isSafeSpawnDistance(60, 100, 30, true) == false, "Too close to Night ActiveBase must fail")

-- Replenish cooldown.
assert(EncounterBalance.canReplenish(1, 3, 100, 105, 12) == false, "Cooldown not elapsed")
assert(EncounterBalance.canReplenish(1, 3, 100, 112, 12) == true, "Cooldown elapsed and under cap")
assert(EncounterBalance.canReplenish(3, 3, 100, 120, 12) == false, "At target cap")

print("EncounterBalance checks passed")
