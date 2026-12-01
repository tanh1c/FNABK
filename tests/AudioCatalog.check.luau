--!strict
local AudioCatalog = require(game:GetService("ReplicatedStorage").FNABKShared.AudioCatalog)

local valid, reason = AudioCatalog.validate()
assert(valid, "AudioCatalog validation failed: " .. tostring(reason))

local requiredIds = {
	"WaveWarning",
	"PistolFire",
	"RifleFire",
	"ShotgunFire",
	"BatonHit",
	"Pickup",
	"AmbienceDay",
	"AmbienceNight",
	"UIClick",
}

for _, id in ipairs(requiredIds) do
	local cue = AudioCatalog.get(id)
	assert(cue ~= nil, "Missing required audio cue: " .. id)
	assert(not string.find(cue.soundId, "http", 1, true), "External URL not allowed: " .. cue.soundId)
	assert(not string.find(cue.soundId, "rbxassetid://", 1, true), "Cloud asset ID not allowed: " .. cue.soundId)
end

return string.format("AudioCatalog valid (%d cues)", #AudioCatalog.listIds())
