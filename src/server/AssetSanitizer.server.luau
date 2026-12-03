--!strict
-- Runtime legacy asset sanitizer.
-- Cleans broken/legacy Sound, Animation, SpecialMesh, Decal, and Texture asset IDs on live instances
-- without modifying .rbxl files on disk.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local AssetSanitizerRules =
	require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("AssetSanitizerRules"))

local function isPlayerCharacterOrAnimate(inst: Instance): boolean
	local anc: Instance? = inst
	while anc ~= nil do
		if anc:IsA("Model") and Players:GetPlayerFromCharacter(anc) ~= nil then
			return true
		end
		if (anc:IsA("Script") or anc:IsA("LocalScript")) and anc.Name == "Animate" then
			return true
		end
		anc = anc.Parent
	end
	return false
end

local function clearSound(sound: Sound): boolean
	if not AssetSanitizerRules.isBlockedAssetId(sound.SoundId, "Sound") then
		return false
	end

	pcall(function()
		sound:Stop()
		sound.Playing = false
		sound.Looped = false
		sound.Volume = 0
		sound.SoundId = ""
	end)
	return true
end

local function clearAssetProperty(inst: Instance, propName: string, value: string, className: string): number
	if not AssetSanitizerRules.isBlockedAssetId(value, className) then
		return 0
	end

	local ok = pcall(function()
		(inst :: any)[propName] = ""
	end)
	return if ok then 1 else 0
end

local function sanitizeInstance(inst: Instance): (number, number)
	if isPlayerCharacterOrAnimate(inst) then
		return 0, 0
	end
	if inst:IsA("Sound") then
		return (if clearSound(inst) then 1 else 0), 0
	elseif inst:IsA("Animation") then
		return 0, clearAssetProperty(inst, "AnimationId", inst.AnimationId, "Animation")
	elseif inst:IsA("SpecialMesh") then
		local cleared = 0
		cleared += clearAssetProperty(inst, "MeshId", inst.MeshId, "SpecialMesh")
		cleared += clearAssetProperty(inst, "TextureId", inst.TextureId, "SpecialMesh")
		return 0, cleared
	elseif inst:IsA("Decal") or inst:IsA("Texture") then
		return 0, clearAssetProperty(inst, "Texture", inst.Texture, inst.ClassName)
	end

	-- MeshPart.MeshId is read-only at runtime in Luau; never attempt to mutate it.
	return 0, 0
end

local function sanitizeTree(root: Instance): (number, number)
	local clearedSounds, clearedAssetIds = sanitizeInstance(root)
	for _, descendant in root:GetDescendants() do
		local sounds, assetIds = sanitizeInstance(descendant)
		clearedSounds += sounds
		clearedAssetIds += assetIds
	end
	return clearedSounds, clearedAssetIds
end

local targetRoots: { Instance? } = {
	Workspace:FindFirstChild("FNABK_Campus_PixelBuildings_PhaseC_v6"),
	ServerStorage:FindFirstChild("FNABK_Marketplace_Roster_Gallery_20261104"),
	ServerStorage:FindFirstChild("FNABK_UserStarterTools_20261104"),
	ServerStorage:FindFirstChild("FNABK_UserAssetLibrary_20261104"),
}

local totalClearedSounds = 0
local totalClearedAssetIds = 0
local scannedRoots = 0

for _, root in targetRoots do
	if root ~= nil then
		scannedRoots += 1
		local sounds, assetIds = sanitizeTree(root)
		totalClearedSounds += sounds
		totalClearedAssetIds += assetIds
	end
end

print(
	string.format(
		"[FNABK][Sanitizer] Startup scan complete: cleared %d broken Sounds, %d broken AssetIds across %d roots.",
		totalClearedSounds,
		totalClearedAssetIds,
		scannedRoots
	)
)

Workspace.DescendantAdded:Connect(function(descendant: Instance)
	if isPlayerCharacterOrAnimate(descendant) then
		return
	end
	sanitizeInstance(descendant)
end)
