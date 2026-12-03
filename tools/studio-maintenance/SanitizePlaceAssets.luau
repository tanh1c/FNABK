--!strict
--[[
	FNABK place asset sanitizer: MANUAL, EDIT-MODE ONLY maintenance script for the Studio place.

	HOW TO RUN (by the user, in Roblox Studio, NOT during Play):
	1. Open the FNABK place. Make a copy/backup of the .rbxl first (File > Save As).
	2. View > Command Bar, paste this whole file, press Enter.
	3. Read the Output window. The default is a DRY RUN (APPLY = false): nothing is changed.
	4. If the report looks right, set APPLY = true below, run again, then Ctrl+Z undoes the whole run
	   (changes are wrapped in ChangeHistoryService waypoints). Save the place yourself afterwards.

	Safety:
	- Zero uploads, zero network calls, never writes MeshPart.MeshId (read-only).
	- Never touches built-in rbxasset://sounds/* cues.
	- Source scripts under src/ are owned by Rojo; this script never edits Script.Source.
]]

local APPLY = false -- DRY RUN unless set to true.

local PACE_INTERVAL = 3000
local SCHEME_SEP = "://"
local HTTP_PREFIX = "http" .. SCHEME_SEP
local HTTPS_PREFIX = "https" .. SCHEME_SEP
local BUILTIN_SOUND_PREFIX = "rbxasset" .. SCHEME_SEP .. "sounds/"

local BLOCKED_NUMERIC_IDS: { [string]: string } = {
	["137948790"] = "unauthorized",
	["1489924400"] = "archived",
	["90"] = "not_found",
	["203785492"] = "type_mismatch",
}

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

if RunService:IsRunning() then
	warn("[SanitizePlaceAssets] Run this in Edit mode (stop Play first). Aborting.")
	return
end

type ContainerStats = {
	sounds: number,
	assetIds: number,
}

local function trim(raw: string): string
	if type(raw) ~= "string" then
		return ""
	end
	return (string.match(raw, "^%s*(.-)%s*$")) or ""
end

local function extractNumericId(rawId: string): string?
	local trimmed = trim(rawId)
	if trimmed == "" then
		return nil
	end

	local bareDigits = string.match(trimmed, "^(%d+)$")
	if bareDigits ~= nil then
		return bareDigits
	end

	local lower = string.lower(trimmed)
	local rbxAssetDigits = string.match(lower, "rbxassetid" .. SCHEME_SEP .. "(%d+)")
	if rbxAssetDigits ~= nil then
		return rbxAssetDigits
	end

	local queryDigits = string.match(lower, "id=(%d+)")
	if queryDigits ~= nil then
		return queryDigits
	end

	return nil
end

local function isAllowedBuiltInSound(rawId: string): boolean
	local trimmed = trim(rawId)
	if trimmed == "" then
		return false
	end
	local lower = string.lower(trimmed)
	if #lower <= #BUILTIN_SOUND_PREFIX then
		return false
	end
	return string.sub(lower, 1, #BUILTIN_SOUND_PREFIX) == BUILTIN_SOUND_PREFIX
end

local function isBlockedAssetId(rawId: string, instanceClass: string): boolean
	local trimmed = trim(rawId)
	if trimmed == "" then
		return false
	end

	if instanceClass == "Sound" and isAllowedBuiltInSound(trimmed) then
		return false
	end

	local lower = string.lower(trimmed)
	if string.find(lower, HTTP_PREFIX, 1, true) ~= nil or string.find(lower, HTTPS_PREFIX, 1, true) ~= nil then
		local numericId = extractNumericId(trimmed)
		if numericId == nil then
			return true
		end
		return BLOCKED_NUMERIC_IDS[numericId] ~= nil
	end

	local numericId = extractNumericId(trimmed)
	if numericId ~= nil and BLOCKED_NUMERIC_IDS[numericId] ~= nil then
		return true
	end

	return false
end

local function getContainerKey(instance: Instance, root: Instance, label: string): string
	local top = instance
	while top.Parent ~= nil and top.Parent ~= root do
		top = top.Parent
	end
	return `{label}.{top.Name}`
end

local byContainer: { [string]: ContainerStats } = {}
local totalSounds = 0
local totalAssetIds = 0
local failedWrites = 0
local descendantCounter = 0

local function recordFinding(instance: Instance, root: Instance, label: string, isSound: boolean)
	local key = getContainerKey(instance, root, label)
	local stats = byContainer[key]
	if stats == nil then
		stats = { sounds = 0, assetIds = 0 }
		byContainer[key] = stats
	end

	if isSound then
		stats.sounds += 1
		totalSounds += 1
	else
		stats.assetIds += 1
		totalAssetIds += 1
	end
end

local function clearSound(sound: Sound)
	local ok, err = pcall(function()
		sound:Stop()
		sound.Playing = false
		sound.Looped = false
		sound.Volume = 0
		sound.SoundId = ""
	end)
	if not ok then
		failedWrites += 1
		warn(`[SanitizePlaceAssets] Failed to clear Sound {sound:GetFullName()}: {tostring(err)}`)
	end
end

local function clearStringProperty(instance: Instance, propertyName: string)
	local ok, err = pcall(function()
		(instance :: any)[propertyName] = ""
	end)
	if not ok then
		failedWrites += 1
		warn(
			`[SanitizePlaceAssets] Failed to clear {instance.ClassName}.{propertyName} on {instance:GetFullName()}: {tostring(err)}`
		)
	end
end

local function scanContainer(root: Instance, label: string)
	for _, descendant in root:GetDescendants() do
		descendantCounter += 1
		if descendantCounter % PACE_INTERVAL == 0 then
			task.wait()
		end

		if descendant:IsA("Sound") then
			if isBlockedAssetId(descendant.SoundId, "Sound") then
				recordFinding(descendant, root, label, true)
				if APPLY then
					clearSound(descendant)
				end
			end
		elseif descendant:IsA("Animation") then
			if isBlockedAssetId(descendant.AnimationId, "Animation") then
				recordFinding(descendant, root, label, false)
				if APPLY then
					clearStringProperty(descendant, "AnimationId")
				end
			end
		elseif descendant:IsA("SpecialMesh") then
			if isBlockedAssetId(descendant.MeshId, "SpecialMesh") then
				recordFinding(descendant, root, label, false)
				if APPLY then
					clearStringProperty(descendant, "MeshId")
				end
			end
			if isBlockedAssetId(descendant.TextureId, "SpecialMesh") then
				recordFinding(descendant, root, label, false)
				if APPLY then
					clearStringProperty(descendant, "TextureId")
				end
			end
		elseif descendant:IsA("Decal") or descendant:IsA("Texture") then
			if isBlockedAssetId(descendant.Texture, descendant.ClassName) then
				recordFinding(descendant, root, label, false)
				if APPLY then
					clearStringProperty(descendant, "Texture")
				end
			end
		end
	end
end

if APPLY then
	ChangeHistoryService:SetWaypoint("SanitizePlaceAssets: before")
end

print(`[SanitizePlaceAssets] mode = {if APPLY then "APPLY" else "DRY RUN (no changes)"}`)

scanContainer(Workspace, "Workspace")
scanContainer(ServerStorage, "ServerStorage")

local keys: { string } = {}
for key in byContainer do
	table.insert(keys, key)
end
table.sort(keys)

local verb = if APPLY then "cleared" else "would clear"
print(`[SanitizePlaceAssets] Totals ({verb}): sounds={totalSounds}, assetIds={totalAssetIds}`)
for _, key in keys do
	local stats = byContainer[key]
	print(`    - {key}: sounds={stats.sounds}, assetIds={stats.assetIds}`)
end
if failedWrites > 0 then
	warn(`[SanitizePlaceAssets] {failedWrites} property write(s) failed under pcall.`)
end

if APPLY then
	ChangeHistoryService:SetWaypoint("SanitizePlaceAssets: after")
	print("[SanitizePlaceAssets] Done. Use Ctrl+Z to undo, or save the place manually if the result is correct.")
else
	print("[SanitizePlaceAssets] Dry run complete. Set APPLY = true and rerun to apply.")
end
