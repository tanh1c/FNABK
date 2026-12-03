--!strict
-- Server-authoritative enemy hitbox sizing and defeat cleanup.
local EnemyHitbox = {}

export type HitboxProfile = {
	size: Vector3,
	verticalOffset: number,
}

local PROFILES: { [string]: HitboxProfile } = {
	AmbushCreature = {
		size = Vector3.new(3.2, 5.2, 3.0),
		verticalOffset = 1.1,
	},
	PatrolMachine = {
		size = Vector3.new(3.0, 4.4, 3.0),
		verticalOffset = 0.2,
	},
	Mimic = {
		size = Vector3.new(2.8, 5.2, 2.4),
		verticalOffset = 0,
	},
}

function EnemyHitbox.configure(root: BasePart, size: Vector3, verticalOffset: number?)
	root.Size = size
	root.CanQuery = true
	root.CanTouch = true
	root.CanCollide = true
	if verticalOffset and verticalOffset ~= 0 then
		root.CFrame = root.CFrame + Vector3.new(0, verticalOffset, 0)
	end
end

function EnemyHitbox.apply(root: BasePart, profileName: string, verticalOffset: number?)
	local profile = PROFILES[profileName]
	assert(profile, string.format("Unknown EnemyHitbox profile: %s", tostring(profileName)))
	local offset = if verticalOffset ~= nil then verticalOffset else profile.verticalOffset
	EnemyHitbox.configure(root, profile.size, offset)
end

function EnemyHitbox.disableOnDefeat(model: Model)
	local primary = model.PrimaryPart
	if primary and primary:IsA("BasePart") then
		primary.CanQuery = false
		primary.CanTouch = false
		primary.CanCollide = false
	end
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanQuery = false
			desc.CanTouch = false
			desc.CanCollide = false
		end
	end
end

return table.freeze(EnemyHitbox)
