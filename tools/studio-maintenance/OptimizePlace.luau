--[[
	FNABK place optimizer: MANUAL, EDIT-MODE ONLY maintenance script for the Studio place.

	HOW TO RUN (by the user, in Roblox Studio, NOT during Play):
	1. Open the FNABK place. Make a copy/backup of the .rbxl first (File > Save As).
	2. View > Command Bar, paste this whole file, press Enter.
	3. Read the Output window. The default is a DRY RUN (APPLY = false): nothing is changed.
	4. If the report looks right, set APPLY = true below, run again, then Ctrl+Z undoes the whole run
	   (changes are wrapped in ChangeHistoryService waypoints). Save the place yourself afterwards.

	Safety:
	- Nothing here uploads, publishes, or contacts any web service. It only reads/edits instances in the open place.
	- Nothing is destroyed unless you ALSO set DESTROY_STARTER_SCRIPTS = true (default: scripts are only disabled).
	- Archive folders in ServerStorage are only REPORTED, never touched.
	- Source scripts under src/ are owned by Rojo; this script never edits Script.Source.

	What it covers:
	A. ServerStorage.FNABK_UserStarterTools_20261104: reports the enabled Scripts/LocalScripts inside (expected: 72);
	   with APPLY it sets Enabled = false (or destroys them if DESTROY_STARTER_SCRIPTS).
	B. Reports archive containers in ServerStorage (PhaseC_v1..v4, FNABK_Archived_*, FNABKInspect_*, *_Before*_v1,
	   UserAssetLibrary) with descendant counts, so you can decide to move them out of the shipping place by hand.
	C. Sets CastShadow = false on foliage / decorative prop parts in Workspace (name or ancestor name matches
	   FOLIAGE_PATTERNS) and Shadows = false on lights that sit inside such props.
	D. SurfaceGuis for rooms/doors/labels: MaxDistance = 45; AlwaysOnTop = false on "ReadableLabel" GUIs.
	E. Reminder: Players.MaxPlayers should be 4 (set in Game Settings > Players; not editable from the command bar).
]]

local APPLY = false -- DRY RUN unless you change this to true.
local DESTROY_STARTER_SCRIPTS = false -- only used when APPLY is true; false = just disable.

local STARTER_TOOLS_NAME = "FNABK_UserStarterTools_20261104"
local EXPECTED_STARTER_SCRIPTS = 72
local SURFACE_GUI_MAX_DISTANCE = 45
local EXPECTED_MAX_PLAYERS = 4

local ARCHIVE_PATTERNS = {
	"^PhaseC_v[1-4]$",
	"^FNABK_Campus_PixelBuildings_PhaseC_v[1-5]$",
	"^FNABK_Archived_",
	"^FNABKInspect_",
	"_Before.*_v1$",
	"^UserAssetLibrary$",
	"^FNABK_UserAssetLibrary_",
}

-- Lowercase substrings; matched against the part's name and its ancestor names inside Workspace.
local FOLIAGE_PATTERNS = {
	"tree",
	"leaf",
	"leaves",
	"bush",
	"shrub",
	"grass",
	"flower",
	"plant",
	"foliage",
	"hedge",
	"vine",
	"vegetation",
	"park",
	"landscape",
	"decor",
	"prop",
	"pebble",
	"rubble",
	"litter",
	"banner",
	"useritem",
	"userlab",
	"uservending",
}

local BROKEN_SOUND_IDS = {
	["137948790"] = true,
	["1489924400"] = true,
	["90"] = true,
	["203785492"] = true,
}

-- Never touch anything under these (gameplay-relevant lighting / collision); matched against ancestor names.
local PROTECTED_PATTERNS = { "streetlamp", "streetlight", "stadium", "spawn", "generator", "barricade", "door" }

local ROOM_GUI_PATTERNS = { "room", "door", "label", "sign", "readable" }

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")

local RunService = game:GetService("RunService")
if RunService:IsRunning() then
	warn("[OptimizePlace] Run this in Edit mode (stop Play first). Aborting.")
	return
end

local report = {
	starterEnabled = 0,
	starterChanged = 0,
	archives = 0,
	castShadow = 0,
	lightShadows = 0,
	surfaceMaxDistance = 0,
	alwaysOnTop = 0,
}

local function nameMatches(name: string, patterns: { string }, lower: boolean): boolean
	local text = if lower then string.lower(name) else name
	for _, pattern in patterns do
		if lower then
			if string.find(text, pattern, 1, true) then
				return true
			end
		elseif string.find(text, pattern) then
			return true
		end
	end
	return false
end

-- Checks the instance and every ancestor below `root` (exclusive).
local function ancestryMatches(instance: Instance, root: Instance, patterns: { string }): boolean
	local current: Instance? = instance
	while current ~= nil and current ~= root do
		if nameMatches(current.Name, patterns, true) then
			return true
		end
		current = current.Parent
	end
	return false
end

local function setProperty(instance: Instance, property: string, value: any)
	if APPLY then
		(instance :: any)[property] = value
	end
end

local function pace(counter: number): number
	if counter % 4000 == 0 then
		task.wait()
	end
	return counter + 1
end

if APPLY then
	ChangeHistoryService:SetWaypoint("OptimizePlace: before")
end
print(`[OptimizePlace] mode = {if APPLY then "APPLY" else "DRY RUN (no changes)"}`)

-- A. Starter tools ---------------------------------------------------------------------------------------------------
local starterTools = ServerStorage:FindFirstChild(STARTER_TOOLS_NAME)
if starterTools then
	local toDestroy: { Instance } = {}
	for _, descendant in starterTools:GetDescendants() do
		if (descendant:IsA("Script") or descendant:IsA("LocalScript")) and (descendant :: any).Enabled then
			report.starterEnabled += 1
			if APPLY then
				if DESTROY_STARTER_SCRIPTS then
					table.insert(toDestroy, descendant)
				else
					(descendant :: any).Enabled = false
				end
				report.starterChanged += 1
			end
		end
	end
	for _, script in toDestroy do
		script:Destroy()
	end
	print(
		`[A] ServerStorage.{STARTER_TOOLS_NAME}: {report.starterEnabled} enabled scripts (expected {EXPECTED_STARTER_SCRIPTS})`
			.. (
				if APPLY
					then `; {if DESTROY_STARTER_SCRIPTS then "destroyed" else "disabled"} {report.starterChanged}`
					else ""
			)
	)
	if report.starterEnabled ~= EXPECTED_STARTER_SCRIPTS and not APPLY then
		warn(`[A] count differs from the expected {EXPECTED_STARTER_SCRIPTS}; review before applying.`)
	end
else
	print(`[A] ServerStorage.{STARTER_TOOLS_NAME} not found (nothing to do).`)
end

-- B. Archive folders (report only) -----------------------------------------------------------------------------------
for _, child in ServerStorage:GetChildren() do
	if nameMatches(child.Name, ARCHIVE_PATTERNS, false) then
		report.archives += 1
		print(
			`[B] archive candidate: ServerStorage.{child.Name} ({child.ClassName}, {#child:GetDescendants()} descendants) - NOT modified`
		)
	end
end
if report.archives == 0 then
	print("[B] no archive containers matched in ServerStorage.")
end

-- C/D. Workspace pass --------------------------------------------------------------------------------------------------
local counter = 1
for _, descendant in workspace:GetDescendants() do
	counter = pace(counter)
	if descendant:IsA("BasePart") then
		if
			descendant.CastShadow
			and ancestryMatches(descendant, workspace, FOLIAGE_PATTERNS)
			and not ancestryMatches(descendant, workspace, PROTECTED_PATTERNS)
		then
			report.castShadow += 1
			setProperty(descendant, "CastShadow", false)
		end
	elseif descendant:IsA("Light") then
		if
			descendant.Shadows
			and ancestryMatches(descendant, workspace, FOLIAGE_PATTERNS)
			and not ancestryMatches(descendant, workspace, PROTECTED_PATTERNS)
		then
			report.lightShadows += 1
			setProperty(descendant, "Shadows", false)
		end
	elseif descendant:IsA("SurfaceGui") then
		local isReadable = descendant.Name == "ReadableLabel"
			or (descendant.Parent ~= nil and descendant.Parent.Name == "ReadableLabel")
		if isReadable and descendant.AlwaysOnTop then
			report.alwaysOnTop += 1
			setProperty(descendant, "AlwaysOnTop", false)
		end
		local isRoomGui = isReadable
			or nameMatches(descendant.Name, ROOM_GUI_PATTERNS, true)
			or (descendant.Parent ~= nil and nameMatches(descendant.Parent.Name, ROOM_GUI_PATTERNS, true))
		if isRoomGui and descendant.MaxDistance ~= SURFACE_GUI_MAX_DISTANCE then
			report.surfaceMaxDistance += 1
			setProperty(descendant, "MaxDistance", SURFACE_GUI_MAX_DISTANCE)
		end
	end
end

local verb = if APPLY then "changed" else "would change"
print(`[C] CastShadow -> false on foliage/decor parts: {verb} {report.castShadow}`)
print(`[C] Shadows -> false on prop lights: {verb} {report.lightShadows}`)
print(`[D] SurfaceGui.MaxDistance -> {SURFACE_GUI_MAX_DISTANCE}: {verb} {report.surfaceMaxDistance}`)
print(`[D] ReadableLabel AlwaysOnTop -> false: {verb} {report.alwaysOnTop}`)

-- E. Reminder ----------------------------------------------------------------------------------------------------------
print(
	`[E] Players.MaxPlayers is currently {Players.MaxPlayers}; FNABK targets {EXPECTED_MAX_PLAYERS}. `
		.. "Set it in Home > Game Settings > Players (cannot be changed from the command bar)."
)

-- F. Broken Sound Audit (report-only) ----------------------------------------------------------------------------------
local brokenByRoot: { [string]: number } = {}
local totalBrokenSounds = 0
local function scanBrokenSounds(container: Instance, label: string)
	for _, desc in container:GetDescendants() do
		if desc:IsA("Sound") then
			local sid = desc.SoundId
			local numId = string.match(sid, "(%d+)%s*$")
			if sid == "" or string.find(sid, "asset/%?id=%s*$") or (numId ~= nil and BROKEN_SOUND_IDS[numId]) then
				totalBrokenSounds += 1
				local top = desc
				while top.Parent ~= nil and top.Parent ~= container do
					top = top.Parent
				end
				local key = `{label}.{top.Name}`
				brokenByRoot[key] = (brokenByRoot[key] or 0) + 1
			end
		end
	end
end
scanBrokenSounds(workspace, "Workspace")
scanBrokenSounds(ServerStorage, "ServerStorage")
print(`[F] Broken/empty Sound audit (report-only): {totalBrokenSounds} total`)
for key, count in brokenByRoot do
	print(`    - {key}: {count}`)
end

if APPLY then
	ChangeHistoryService:SetWaypoint("OptimizePlace: after")
	print("[OptimizePlace] Done. Use Ctrl+Z to undo, or save the place manually if the result is correct.")
else
	print("[OptimizePlace] Dry run complete. Set APPLY = true and rerun to apply.")
end
