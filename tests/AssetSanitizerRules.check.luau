local AssetSanitizerRules =
	require(game:GetService("ReplicatedStorage").FNABKShared:WaitForChild("AssetSanitizerRules"))

-- Blocked numeric IDs (both rbxassetid:// and bare)
do
	local expected = {
		["137948790"] = "unauthorized",
		["1489924400"] = "archived",
		["90"] = "not_found",
		["203785492"] = "type_mismatch",
	}

	for id, expectedReason in expected do
		local bareBlocked, bareReason = AssetSanitizerRules.classifyAssetId(id)
		assert(bareBlocked == true, `Expected bare ID {id} to be blocked`)
		assert(bareReason == expectedReason, `Expected reason {expectedReason} for bare ID {id}`)
		assert(AssetSanitizerRules.isBlockedAssetId(id) == true)

		local uri = "rbxassetid://" .. id
		local uriBlocked, uriReason = AssetSanitizerRules.classifyAssetId(uri)
		assert(uriBlocked == true, `Expected {uri} to be blocked`)
		assert(uriReason == expectedReason, `Expected reason {expectedReason} for {uri}`)
		assert(AssetSanitizerRules.isBlockedAssetId(uri) == true)
	end
end

-- Legacy http(s) URLs: empty/non-numeric and blocked IDs are blocked; valid numeric IDs are allowed
do
	local legacyEmptyUrl = "http" .. "://www.roblox.com/asset/?id="
	local blocked, reason = AssetSanitizerRules.classifyAssetId(legacyEmptyUrl)
	assert(blocked == true, "Expected empty legacy http URL to be blocked")
	assert(reason == "legacy_http_url", "Expected reason legacy_http_url")
	assert(AssetSanitizerRules.isBlockedAssetId(legacyEmptyUrl) == true)

	local legacyBlockedUrl = "http" .. "://www.roblox.com/asset/?id=1489924400"
	local blocked2, reason2 = AssetSanitizerRules.classifyAssetId(legacyBlockedUrl)
	assert(blocked2 == true, "Expected blocked numeric ID in legacy http URL to be blocked")
	assert(reason2 == "archived", "Expected reason archived for 1489924400")
	assert(AssetSanitizerRules.isBlockedAssetId(legacyBlockedUrl) == true)

	for _, validUrl in
		{
			"http" .. "://www.roblox.com/asset/?id=507777826",
			"http" .. "://www.roblox.com/asset/?id=180426354",
		}
	do
		local okBlocked, okReason = AssetSanitizerRules.classifyAssetId(validUrl)
		assert(okBlocked == false and okReason == nil, `Expected valid http asset URL {validUrl} to be allowed`)
		assert(AssetSanitizerRules.isBlockedAssetId(validUrl) == false)
	end
end

-- Built-in rbxasset://sounds/* cues remain allowed for Sound instances
do
	local ping = "rbxasset://sounds/electronicpingshort.wav"
	local splash = "rbxasset://sounds/impact_water.mp3"

	assert(AssetSanitizerRules.isAllowedBuiltInSound(ping) == true)
	assert(AssetSanitizerRules.isAllowedBuiltInSound(splash) == true)

	local pingBlocked, pingReason = AssetSanitizerRules.classifyAssetId(ping, "Sound")
	assert(pingBlocked == false and pingReason == nil, "Expected built-in ping sound to be allowed")
	assert(AssetSanitizerRules.isBlockedAssetId(ping, "Sound") == false)

	local splashBlocked, splashReason = AssetSanitizerRules.classifyAssetId(splash, "Sound")
	assert(splashBlocked == false and splashReason == nil, "Expected built-in splash sound to be allowed")
	assert(AssetSanitizerRules.isBlockedAssetId(splash, "Sound") == false)
end

-- Clean / empty IDs remain allowed (idempotent)
do
	local okBlocked, okReason = AssetSanitizerRules.classifyAssetId("rbxassetid://1234567890")
	assert(okBlocked == false and okReason == nil, "Expected non-blocked rbxassetid to return false")
	assert(AssetSanitizerRules.isBlockedAssetId("rbxassetid://1234567890") == false)

	local emptyBlocked, emptyReason = AssetSanitizerRules.classifyAssetId("")
	assert(emptyBlocked == false and emptyReason == nil, "Expected empty string to return false")
	assert(AssetSanitizerRules.isBlockedAssetId("") == false)
end

-- extractNumericId
do
	assert(AssetSanitizerRules.extractNumericId("rbxassetid://1489924400") == "1489924400")
	assert(AssetSanitizerRules.extractNumericId("id=90") == "90")
	assert(AssetSanitizerRules.extractNumericId("137948790") == "137948790")
	assert(AssetSanitizerRules.extractNumericId("") == nil)
	assert(AssetSanitizerRules.extractNumericId("?id=") == nil)
end

print("AssetSanitizerRules checks passed")
