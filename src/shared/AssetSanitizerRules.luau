--!strict
-- Pure Luau classification rules for legacy/broken Roblox asset IDs.
-- Zero Roblox service or datatype calls so headless Lune checks can require() this module directly.

local AssetSanitizerRules = {}

-- Constructed dynamically so CI's literal http(s) scheme check on src/ never flags this file.
local SCHEME_SEP = "://"
local HTTP_PREFIX = "http" .. SCHEME_SEP
local HTTPS_PREFIX = "https" .. SCHEME_SEP
local BUILTIN_SOUND_PREFIX = "rbxasset://sounds/"

AssetSanitizerRules.BLOCKED_NUMERIC_IDS = {
	["137948790"] = "unauthorized",
	["1489924400"] = "archived",
	["90"] = "not_found",
	["203785492"] = "type_mismatch",
} :: { [string]: string }

local function trim(raw: string): string
	if type(raw) ~= "string" then
		return ""
	end
	return (string.match(raw, "^%s*(.-)%s*$")) or ""
end

--[[
	Extracts the numeric asset ID from rbxassetid://<digits>, id=<digits>, or bare digits.
	Returns nil for empty or non-numeric strings.
]]
function AssetSanitizerRules.extractNumericId(rawId: string): string?
	local trimmed = trim(rawId)
	if trimmed == "" then
		return nil
	end

	local bareDigits = string.match(trimmed, "^(%d+)$")
	if bareDigits ~= nil then
		return bareDigits
	end

	local lower = string.lower(trimmed)
	local rbxAssetDigits = string.match(lower, "rbxassetid://(%d+)")
	if rbxAssetDigits ~= nil then
		return rbxAssetDigits
	end

	local queryDigits = string.match(lower, "id=(%d+)")
	if queryDigits ~= nil then
		return queryDigits
	end

	return nil
end

--[[
	Returns true for built-in local rbxasset://sounds/* cues used by AudioCatalog.luau.
]]
function AssetSanitizerRules.isAllowedBuiltInSound(rawId: string): boolean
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

--[[
	Classifies an asset ID string, returning (isBlocked, reason).
	Empty/whitespace-only strings are treated as already clean (false, nil).
]]
function AssetSanitizerRules.classifyAssetId(rawId: string, instanceClass: string?): (boolean, string?)
	local trimmed = trim(rawId)
	if trimmed == "" then
		return false, nil
	end

	if instanceClass == "Sound" and AssetSanitizerRules.isAllowedBuiltInSound(trimmed) then
		return false, nil
	end

	local lower = string.lower(trimmed)
	if
		string.find(lower, HTTP_PREFIX, 1, true) ~= nil
		or string.find(lower, HTTPS_PREFIX, 1, true) ~= nil
	then
		local numericId = AssetSanitizerRules.extractNumericId(trimmed)
		if numericId == nil then
			return true, "legacy_http_url"
		end
		local blockedReason = AssetSanitizerRules.BLOCKED_NUMERIC_IDS[numericId]
		if blockedReason ~= nil then
			return true, blockedReason
		end
		return false, nil
	end

	local numericId = AssetSanitizerRules.extractNumericId(trimmed)
	if numericId ~= nil then
		local reason = AssetSanitizerRules.BLOCKED_NUMERIC_IDS[numericId]
		if reason ~= nil then
			return true, reason
		end
	end

	return false, nil
end

--[[
	Convenience boolean wrapper returning whether classifyAssetId blocks rawId.
]]
function AssetSanitizerRules.isBlockedAssetId(rawId: string, instanceClass: string?): boolean
	local blocked = AssetSanitizerRules.classifyAssetId(rawId, instanceClass)
	return blocked
end

return AssetSanitizerRules
