--!strict
-- Pure-Luau audio cue catalog (SURV-12) using verified local built-in rbxasset://sounds/* files.
-- No Roblox service calls so headless Lune checks can require() this module directly.

export type SoundGroupName = "SFX" | "Ambience" | "UI"

export type CueSpec = {
	soundId: string,
	group: SoundGroupName,
	volume: number,
	playbackSpeed: number,
	looped: boolean?,
	rollOffMaxDistance: number?,
}

local CUES: { [string]: CueSpec } = {
	-- Combat / Firearms
	PistolFire = {
		soundId = "rbxasset://sounds/impact_explosion_03.mp3",
		group = "SFX",
		volume = 0.45,
		playbackSpeed = 1.65,
		rollOffMaxDistance = 120,
	},
	RifleFire = {
		soundId = "rbxasset://sounds/impact_explosion_03.mp3",
		group = "SFX",
		volume = 0.5,
		playbackSpeed = 1.95,
		rollOffMaxDistance = 120,
	},
	ShotgunFire = {
		soundId = "rbxasset://sounds/impact_explosion_03.mp3",
		group = "SFX",
		volume = 0.6,
		playbackSpeed = 0.95,
		rollOffMaxDistance = 120,
	},
	ReloadTick = {
		soundId = "rbxasset://sounds/action_get_up.mp3",
		group = "SFX",
		volume = 0.35,
		playbackSpeed = 1.5,
	},
	BatonHit = {
		soundId = "rbxasset://sounds/action_jump_land.mp3",
		group = "SFX",
		volume = 0.5,
		playbackSpeed = 1.15,
	},
	BatonMiss = {
		soundId = "rbxasset://sounds/action_jump.mp3",
		group = "SFX",
		volume = 0.25,
		playbackSpeed = 1.4,
	},
	EnemyDefeated = {
		soundId = "rbxasset://sounds/impact_explosion_03.mp3",
		group = "SFX",
		volume = 0.4,
		playbackSpeed = 0.8,
	},
	WrongfulHit = {
		soundId = "rbxasset://sounds/oof.ogg",
		group = "SFX",
		volume = 0.45,
		playbackSpeed = 0.85,
	},
	PlayerHurt = {
		soundId = "rbxasset://sounds/ouch.ogg",
		group = "SFX",
		volume = 0.4,
		playbackSpeed = 1.0,
	},

	-- Tools / Survival
	UVStun = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "SFX",
		volume = 0.45,
		playbackSpeed = 1.8,
	},
	ScanStart = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "SFX",
		volume = 0.3,
		playbackSpeed = 1.35,
	},
	ScanAnomaly = {
		soundId = "rbxasset://sounds/ouch.ogg",
		group = "SFX",
		volume = 0.35,
		playbackSpeed = 0.7,
	},
	ScanClear = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "SFX",
		volume = 0.35,
		playbackSpeed = 1.6,
	},
	Pickup = {
		soundId = "rbxasset://sounds/action_get_up.mp3",
		group = "SFX",
		volume = 0.35,
		playbackSpeed = 1.25,
	},
	MedkitUse = {
		soundId = "rbxasset://sounds/action_swim.mp3",
		group = "SFX",
		volume = 0.4,
		playbackSpeed = 1.3,
	},
	Revive = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "SFX",
		volume = 0.45,
		playbackSpeed = 1.2,
	},
	Heartbeat = {
		soundId = "rbxasset://sounds/action_jump_land.mp3",
		group = "SFX",
		volume = 0.3,
		playbackSpeed = 0.55,
	},

	-- Alerts / Rounds
	WaveWarning = {
		soundId = "rbxasset://sounds/impact_explosion_03.mp3",
		group = "SFX",
		volume = 0.45,
		playbackSpeed = 0.6,
	},
	MachineAlert = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "SFX",
		volume = 0.45,
		playbackSpeed = 1.65,
	},
	CreatureAlert = {
		soundId = "rbxasset://sounds/ouch.ogg",
		group = "SFX",
		volume = 0.45,
		playbackSpeed = 0.65,
	},
	BaseConfirmed = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "SFX",
		volume = 0.45,
		playbackSpeed = 1.1,
	},
	BaseNotice = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "SFX",
		volume = 0.3,
		playbackSpeed = 0.95,
	},
	RoundWon = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "SFX",
		volume = 0.5,
		playbackSpeed = 1.5,
	},
	RoundLost = {
		soundId = "rbxasset://sounds/impact_explosion_03.mp3",
		group = "SFX",
		volume = 0.45,
		playbackSpeed = 0.5,
	},

	-- UI
	UIClick = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "UI",
		volume = 0.3,
		playbackSpeed = 1.25,
	},
	UIConfirm = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "UI",
		volume = 0.4,
		playbackSpeed = 1.45,
	},
	UIError = {
		soundId = "rbxasset://sounds/volume_slider.ogg",
		group = "UI",
		volume = 0.35,
		playbackSpeed = 0.7,
	},

	-- Ambience (looped)
	AmbienceDay = {
		soundId = "rbxasset://sounds/action_falling.ogg",
		group = "Ambience",
		volume = 0.14,
		playbackSpeed = 0.55,
		looped = true,
	},
	AmbienceNight = {
		soundId = "rbxasset://sounds/action_falling.ogg",
		group = "Ambience",
		volume = 0.24,
		playbackSpeed = 0.35,
		looped = true,
	},
	AmbienceNightLayer = {
		soundId = "rbxasset://sounds/impact_water.mp3",
		group = "Ambience",
		volume = 0.10,
		playbackSpeed = 0.45,
		looped = true,
	},
}

local AudioCatalog = {}

AudioCatalog.GROUPS = table.freeze({
	Master = "FNABKMaster",
	SFX = "FNABKSFX",
	Ambience = "FNABKAmbience",
	UI = "FNABKUI",
})

AudioCatalog.DEFAULTS = table.freeze({
	masterVolume = 0.85,
	sfxVolume = 0.9,
	ambienceVolume = 0.65,
	reducedFlash = false,
})

function AudioCatalog.get(id: string): CueSpec?
	return CUES[id]
end

function AudioCatalog.listIds(): { string }
	local ids: { string } = {}
	for id in pairs(CUES) do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

function AudioCatalog.validate(): (boolean, string?)
	for id, cue in pairs(CUES) do
		if type(id) ~= "string" or id == "" then
			return false, "Empty cue id"
		end
		if type(cue.soundId) ~= "string" or not string.match(cue.soundId, "^rbxasset://sounds/[%w_%-]+%.%w+$") then
			return false, "Invalid local soundId for " .. id .. ": " .. tostring(cue.soundId)
		end
		if cue.group ~= "SFX" and cue.group ~= "Ambience" and cue.group ~= "UI" then
			return false, "Invalid group for " .. id .. ": " .. tostring(cue.group)
		end
		if type(cue.volume) ~= "number" or cue.volume ~= cue.volume or cue.volume < 0 or cue.volume > 1 then
			return false, "Invalid volume for " .. id
		end
		if type(cue.playbackSpeed) ~= "number" or cue.playbackSpeed ~= cue.playbackSpeed or cue.playbackSpeed < 0.25 or cue.playbackSpeed > 3 then
			return false, "Invalid playbackSpeed for " .. id
		end
	end
	return true, nil
end

return table.freeze(AudioCatalog)
