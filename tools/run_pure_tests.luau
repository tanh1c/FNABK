--[[
	Headless runner for FNABK's pure-logic checks (tests/*.check.luau). Run from the repository root:

		lune run tools/run_pure_tests.luau

	What it does (no Roblox Studio, no network, no Roblox services touched):
	- Builds a tiny fake `game` whose
	    game.ServerScriptService.FNABKServer -> src/server/*.luau
	    game.ReplicatedStorage.FNABKShared   -> src/shared/*.luau
	  are lazily read from disk, plus a fake HttpService (JSONEncode/JSONDecode via @lune/serde, GenerateGUID).
	- Supports the two require styles used in the source:
	    require(script.Parent:WaitForChild("Name")) / require(script.Parent.Name)
	    require(game.ServerScriptService.FNABKServer.Name)
	- Vector3/CFrame come from @lune/roblox (pure datatypes, they never contact Roblox).
	- Runs only the allow-listed checks below (checks that need live Studio instances are excluded).
	- Prints a pass/fail summary and exits with code 1 if any check fails.

	This verifies pure logic only. Gameplay, UI, physics and multiplayer behavior still need Studio playtests.
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local CHECKS = {
	"AnimationCurves",
	"AssetSanitizerRules",
	"AudioCatalog",
	"BagLocation",
	"BandageCraft",
	"Barricade",
	"BaseProposal",
	"ClockSnapshot",
	"EncounterBalance",
	"EnemyPresentationConfig",
	"Firearm",
	"HostIdentity",
	"Inventory",
	"InventorySnapshot",
	"LobbyRoomState",
	"MapBounds",
	"MapFootprintCodec",
	"Needs",
	"RescueHint",
	"ReviveSettings",
	"SessionLease",
	"StorageCapacity",
	"SurvivalClock",
	"SurvivorTrade",
}

local MODULE_SUFFIXES = { ".server.luau", ".luau", ".lua" }

-- Fake Instances ------------------------------------------------------------------------------------------------

local moduleCache: { [string]: any } = {}
local moduleLoading: { [string]: boolean } = {}
local sources: { [string]: string } = {}
local instanceInfo = setmetatable({}, { __mode = "k" }) :: { [any]: { kind: string, path: string?, children: { [string]: any }? } }

local newFolder, newModule

local function stripSuffix(fileName: string): string?
	for _, suffix in MODULE_SUFFIXES do
		if string.sub(fileName, -#suffix) == suffix then
			return string.sub(fileName, 1, #fileName - #suffix)
		end
	end
	return nil
end

local function makeInstance(name: string, parent: any, kind: string, path: string?)
	local instance = {}
	local info = { kind = kind, path = path, children = nil :: { [string]: any }? }
	instanceInfo[instance] = info

	-- fs.* yields in Lune, which is illegal inside __index metamethods, so the tree is scanned eagerly here.
	local built: { [string]: any } = {}
	info.children = built
	if kind == "Folder" and path ~= nil and fs.isDir(path) then
		for _, entry in fs.readDir(path) do
			local full = path .. "/" .. entry
			if fs.isDir(full) then
				built[entry] = newFolder(entry, instance, full)
			else
				local moduleName = stripSuffix(entry)
				if moduleName ~= nil and built[moduleName] == nil then
					sources[full] = fs.readFile(full)
					built[moduleName] = newModule(moduleName, instance, full)
				end
			end
		end
	end

	local function children(): { [string]: any }
		return built
	end

	local function findChild(_self: any, childName: string)
		return children()[childName]
	end

	local function waitForChild(_self: any, childName: string)
		local child = children()[childName]
		if child == nil then
			error(
				`WaitForChild: '{childName}' not found under '{name}' (headless runner would hang forever in Studio)`,
				2
			)
		end
		return child
	end

	return setmetatable(instance, {
		__index = function(_, key: any)
			if key == "Name" then
				return name
			elseif key == "Parent" then
				return parent
			elseif key == "FindFirstChild" then
				return findChild
			elseif key == "WaitForChild" then
				return waitForChild
			end
			local child = children()[key]
			if child == nil then
				error(`'{tostring(key)}' is not a valid member of '{name}'`, 2)
			end
			return child
		end,
		__newindex = function()
			error("fake instances are read-only", 2)
		end,
		__tostring = function()
			return name
		end,
	})
end

function newFolder(name: string, parent: any, path: string)
	return makeInstance(name, parent, "Folder", path)
end

function newModule(name: string, parent: any, path: string)
	return makeInstance(name, parent, "ModuleScript", path)
end

-- Fake services ---------------------------------------------------------------------------------------------------

local guidCounter = 0
local HttpService = {
	JSONEncode = function(_self: any, value: any): string
		return serde.encode("json", value)
	end,
	JSONDecode = function(_self: any, text: string): any
		return serde.decode("json", text)
	end,
	GenerateGUID = function(_self: any, wrapInCurlyBraces: boolean?): string
		guidCounter += 1
		local hex = string.format("%08x-0000-4000-8000-%012x", guidCounter, os.time() * 1000 + guidCounter)
		if wrapInCurlyBraces == false then
			return hex
		end
		return "{" .. hex .. "}"
	end,
}

local serverFolder = newFolder("FNABKServer", nil, "src/server")
local sharedFolder = newFolder("FNABKShared", nil, "src/shared")

local fakeGame = {}
local services = {
	ServerScriptService = { FNABKServer = serverFolder },
	ReplicatedStorage = { FNABKShared = sharedFolder },
	HttpService = HttpService,
}
setmetatable(fakeGame, {
	__index = function(_, key: any)
		if key == "GetService" then
			return function(_self: any, serviceName: string)
				local service = services[serviceName]
				if service == nil then
					error(`Service '{serviceName}' is not available in the headless runner`, 2)
				end
				return service
			end
		end
		local service = services[key]
		if service == nil then
			error(`'{tostring(key)}' is not a valid member of DataModel in the headless runner`, 2)
		end
		return service
	end,
})

-- Loading / require -------------------------------------------------------------------------------------------------

local function buildEnvironment(scriptInstance: any)
	local environment: { [string]: any } = {
		game = fakeGame,
		script = scriptInstance,
		Vector3 = roblox.Vector3,
		Vector2 = roblox.Vector2,
		CFrame = roblox.CFrame,
		Color3 = roblox.Color3,
		UDim2 = roblox.UDim2,
		UDim = roblox.UDim,
	}
	environment.require = function(target: any)
		local info = instanceInfo[target]
		if info == nil or info.kind ~= "ModuleScript" or info.path == nil then
			error("require() in the headless runner only supports fake ModuleScripts", 2)
		end
		local path = info.path :: string
		if moduleCache[path] ~= nil then
			return moduleCache[path]
		end
		if moduleLoading[path] then
			error(`cyclic require detected: {path}`, 2)
		end
		moduleLoading[path] = true
		-- Give each module its own `script`.
		local moduleEnv = buildEnvironment(target)
		local chunk = luau.load(sources[path], { debugName = path, environment = moduleEnv :: any })
		local result = chunk()
		moduleLoading[path] = nil
		moduleCache[path] = result
		return result
	end
	return environment
end

-- Runner ------------------------------------------------------------------------------------------------------------

local function runCheck(name: string): (boolean, string)
	local path = `tests/{name}.check.luau`
	if not fs.isFile(path) then
		return false, "missing test file " .. path
	end
	-- Fresh module state for each check so tests cannot leak into each other.
	table.clear(moduleCache)
	table.clear(moduleLoading)
	local scriptInstance = makeInstance(name, nil, "Script", path)
	local environment = buildEnvironment(scriptInstance)
	local loaded, chunk = pcall(luau.load, fs.readFile(path), { debugName = path, environment = environment :: any })
	if not loaded then
		return false, "load error: " .. tostring(chunk)
	end
	local ok, result = pcall(chunk :: any)
	if not ok then
		return false, tostring(result)
	end
	return true, if result ~= nil then tostring(result) else ""
end

local passed, failed = 0, 0
local failures: { string } = {}
for _, name in CHECKS do
	local ok, detail = runCheck(name)
	if ok then
		passed += 1
		print(`PASS  {name}` .. (if detail ~= "" then ` - {detail}` else ""))
	else
		failed += 1
		table.insert(failures, name)
		print(`FAIL  {name}\n      {detail}`)
	end
end

print(string.rep("-", 60))
print(`Pure-logic checks: {passed} passed, {failed} failed, {#CHECKS} total`)
print("Scope: pure logic only; Roblox Studio gameplay/multiplayer NOT tested here.")
if failed > 0 then
	print("Failed: " .. table.concat(failures, ", "))
	process.exit(1)
end
process.exit(0)
