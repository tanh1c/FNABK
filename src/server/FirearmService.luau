--!strict
-- Server-owned firearm pickups, reload/fire validation, reconnect grace, and hit processing.
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local AudioCatalog = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("AudioCatalog"))
local EnemyHealth = require(script.Parent:WaitForChild("EnemyHealth"))
local Firearm = require(script.Parent:WaitForChild("Firearm"))
local Inventory = require(script.Parent:WaitForChild("Inventory"))
local PickupVisuals = require(script.Parent:WaitForChild("PickupVisuals"))
local SurvivorDefense = require(script.Parent:WaitForChild("SurvivorDefense"))
local SurvivorHealth = require(script.Parent:WaitForChild("SurvivorHealth"))

export type FirearmEntry = {
	id: string,
	tool: Tool,
	state: Firearm.State,
	reloadVersion: number,
}

export type FirearmConfig = {
	wrongfulHitTrustPenalty: number?,
	wrongfulHitAlertIncrease: number?,
}

export type Context = {
	map: Folder,
	config: FirearmConfig,
	roundState: Folder,
	roundStatus: StringValue,
	trust: IntValue,
	gunRequest: RemoteEvent,
	feedback: RemoteEvent,
	applyDamage: (Player, number, boolean?) -> number?,
	gunshot: BindableEvent,
	inventories: { [Player]: Inventory.Slots },
	activeCharacter: (Player) -> (Model?, Humanoid?, BasePart?),
	refresh: (Player) -> (),
	resolveDropPosition: (Vector3?) -> Vector3?,
}

local FirearmService = {}

function FirearmService.Start(ctx: Context)
	local map = ctx.map
	local config = ctx.config
	local roundState = ctx.roundState
	local roundStatus = ctx.roundStatus
	local trust = ctx.trust
	local gunRequest = ctx.gunRequest
	local feedback = ctx.feedback
	local applyDamage = ctx.applyDamage
	local gunshot = ctx.gunshot
	local inventories = ctx.inventories
	local activeCharacter = ctx.activeCharacter
	local refresh = ctx.refresh
	local resolveDropPosition = ctx.resolveDropPosition

	local lastGun: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
	local firearms: { [Player]: { [string]: FirearmEntry } } = {}
	local absentFirearms: { [number]: { [string]: FirearmEntry } } = {}
	local absentTokens: { [number]: number } = {}
	local worldWeapons: { [BasePart]: { id: string, kind: string, entry: FirearmEntry? } } = {}

	local heldWeapons = Instance.new("Folder")
	heldWeapons.Name = "FNABKDisconnectedFirearms"
	heldWeapons.Parent = ServerStorage

	local remotesFolder = ReplicatedStorage:FindFirstChild("FNABKRemotes")
	if not remotesFolder then
		local folder = Instance.new("Folder")
		folder.Name = "FNABKRemotes"
		folder.Parent = ReplicatedStorage
		remotesFolder = folder
	end
	local existingFirearmVfx = remotesFolder:FindFirstChild("FirearmVFX")
	local firearmVfx: RemoteEvent
	if existingFirearmVfx and existingFirearmVfx:IsA("RemoteEvent") then
		firearmVfx = existingFirearmVfx
	else
		local created = Instance.new("RemoteEvent")
		created.Name = "FirearmVFX"
		created.Parent = remotesFolder
		firearmVfx = created
	end

	local ammunition = Instance.new("Folder")
	ammunition.Name = "Ammunition"
	ammunition.Parent = map

	local function spawnWeaponPickup(kind: string, position: Vector3, asset: string?, existing: FirearmEntry?)
		local pickup = Instance.new("Part")
		local weaponId = if existing then existing.id else HttpService:GenerateGUID(false)
		worldWeapons[pickup] = { id = weaponId, kind = kind, entry = existing }
		pickup.Destroying:Connect(function()
			worldWeapons[pickup] = nil
		end)
		pickup.Name = kind .. "Pickup"
		pickup.Size = Vector3.new(1.5, 1, 1)
		pickup.Position = position
		pickup.Anchored = true
		pickup.CanCollide = false
		pickup.CastShadow = false
		pickup.Color = Color3.fromRGB(45, 47, 51)
		pickup.Parent = ammunition
		if existing then
			existing.reloadVersion += 1
			Firearm.cancelReload(existing.state)
			existing.tool:SetAttribute("Reloading", false)
			existing.tool.Parent = pickup
		end
		PickupVisuals.attachWeaponDisplay(pickup, kind, asset)

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Pick up"
		prompt.ObjectText = kind
		prompt.MaxActivationDistance = 6
		prompt.RequiresLineOfSight = false
		prompt.Parent = pickup
		prompt.Triggered:Connect(function(player)
			local owned = firearms[player]
			if not owned or owned[kind] or not pickup.Parent or roundStatus.Value ~= "Running" then
				return
			end
			local character, _, root = activeCharacter(player)
			if not character or not root or (root.Position - pickup.Position).Magnitude > 6 then
				return
			end
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { character }
			local origin = root.Position + Vector3.new(0, 1.5, 0)
			local hit = Workspace:Raycast(origin, pickup.Position - origin, params)
			if not hit or hit.Instance ~= pickup then
				return
			end
			local backpack = player:FindFirstChildOfClass("Backpack")
			if not backpack then
				return
			end
			if existing then
				owned[kind] = existing
				existing.tool.Parent = backpack
			else
				local tool = Instance.new("Tool")
				tool.Name = kind
				tool.CanBeDropped = false
				PickupVisuals.buildWeaponTool(tool, kind, asset)
				local state = Firearm.new(kind)
				local entry: FirearmEntry = { id = weaponId, tool = tool, state = state, reloadVersion = 0 }
				owned[kind] = entry
				tool:SetAttribute("Loaded", 0)
				tool.Unequipped:Connect(function()
					entry.reloadVersion += 1
					Firearm.cancelReload(state)
					tool:SetAttribute("Reloading", false)
				end)
				tool.Parent = backpack
			end
			pickup:Destroy()
		end)
	end

	local function registerPlayer(player: Player)
		absentTokens[player.UserId] = (absentTokens[player.UserId] or 0) + 1
		local restored = absentFirearms[player.UserId] or {}
		absentFirearms[player.UserId] = nil
		firearms[player] = restored
		task.spawn(function()
			local backpack = player:WaitForChild("Backpack", 10)
			if not backpack or not backpack:IsA("Backpack") or firearms[player] ~= restored then
				return
			end
			for _, entry in pairs(restored) do
				if entry.tool.Parent == heldWeapons then
					entry.tool.Parent = backpack
				end
			end
		end)
	end

	local function handlePlayerRemoving(player: Player)
		local owned = firearms[player]
		if owned and next(owned) ~= nil then
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local lastPosition = if root and root:IsA("BasePart") then root.Position else nil
			for _, entry in pairs(owned) do
				entry.reloadVersion += 1
				Firearm.cancelReload(entry.state)
				entry.tool:SetAttribute("Reloading", false)
				entry.tool.Parent = heldWeapons
			end
			local userId = player.UserId
			local token = (absentTokens[userId] or 0) + 1
			absentTokens[userId] = token
			absentFirearms[userId] = owned
			-- 60s reconnect grace before releasing unique firearms back into the world.
			task.delay(60, function()
				if absentTokens[userId] ~= token or absentFirearms[userId] ~= owned or not map.Parent then
					return
				end
				absentFirearms[userId] = nil
				local dropBase = resolveDropPosition(lastPosition)
				if not dropBase then
					warn("[FNABK] Absent firearms retained: no safe drop location")
					absentFirearms[userId] = owned
					return
				end
				local index = 0
				for kind, entry in pairs(owned) do
					owned[kind] = nil
					spawnWeaponPickup(kind, dropBase + Vector3.new(index * 2, 0, 0), nil, entry)
					index += 1
				end
			end)
		end
		lastGun[player] = nil
		firearms[player] = nil
	end

	local function cancelBoxReload(player: Player, itemId: string)
		for _, entry in pairs(firearms[player] or {}) do
			if entry.state.reloadBox == itemId then
				entry.reloadVersion += 1
				Firearm.cancelReload(entry.state)
				entry.tool:SetAttribute("Reloading", false)
			end
		end
	end

	gunRequest.OnServerEvent:Connect(function(player, action, direction)
		local now = os.clock()
		if now - (lastGun[player] or -math.huge) < 0.15 then
			return
		end
		lastGun[player] = now
		local owned, slots = firearms[player], inventories[player]
		local character, _, root = activeCharacter(player)
		if roundStatus.Value ~= "Running" or not owned or not slots or not character or not root then
			return
		end
		local entry = if owned.Pistol and owned.Pistol.tool.Parent == character
			then owned.Pistol
			elseif owned.Rifle and owned.Rifle.tool.Parent == character then owned.Rifle
			elseif owned.Shotgun and owned.Shotgun.tool.Parent == character then owned.Shotgun
			else nil
		if not entry then
			return
		end
		local state = entry.state
		if action == "Reload" then
			local chosen
			for _, stack in ipairs(slots) do
				if stack[1].kind == state.kind .. "Ammo" then
					for _, item in ipairs(stack) do
						if item.rounds and item.rounds > 0 then
							chosen = item
							break
						end
					end
				end
				if chosen then
					break
				end
			end
			if not chosen or not Firearm.startReload(state, chosen :: any, os.clock()) then
				return
			end
			entry.tool:SetAttribute("Reloading", true)
			entry.reloadVersion += 1
			local version = entry.reloadVersion
			task.spawn(function()
				while state.reloadAt and entry.reloadVersion == version do
					task.wait(math.max(0, state.reloadAt - os.clock()))
					if entry.reloadVersion ~= version then
						return
					end
					if firearms[player] ~= owned
						or owned[state.kind] ~= entry
						or entry.tool.Parent ~= character
						or not activeCharacter(player)
						or roundStatus.Value ~= "Running" then
						Firearm.cancelReload(state)
						entry.tool:SetAttribute("Reloading", false)
						return
					end
					local hasBox = false
					for _, stack in ipairs(inventories[player] or {}) do
						for _, item in ipairs(stack) do
							if item == chosen then
								hasBox = true
							end
						end
					end
					if not hasBox then
						Firearm.cancelReload(state)
						entry.tool:SetAttribute("Reloading", false)
						return
					end
					if Firearm.finishReload(state, chosen :: any, os.clock()) then
						entry.tool:SetAttribute("Loaded", state.loaded)
						refresh(player)
					elseif state.reloadAt and os.clock() >= state.reloadAt then
						Firearm.cancelReload(state)
					end
					if not state.reloadAt then
						entry.tool:SetAttribute("Reloading", false)
					end
				end
			end)
		elseif action == "Fire"
			and typeof(direction) == "Vector3"
			and direction.X == direction.X
			and direction.Y == direction.Y
			and direction.Z == direction.Z
			and direction.Magnitude > 0.9
			and direction.Magnitude < 1.1 then
			if not Firearm.fire(state, os.clock()) then
				return
			end
			player:SetAttribute("FNABKImmuneUntil", nil)
			entry.reloadVersion += 1
			entry.tool:SetAttribute("Reloading", false)
			entry.tool:SetAttribute("Loaded", state.loaded)
			gunshot:Fire(root.Position, if state.kind == "Rifle" then 120 elseif state.kind == "Shotgun" then 100 else 60)

			local cueId = if state.kind == "Rifle" then "RifleFire" elseif state.kind == "Shotgun" then "ShotgunFire" else "PistolFire"
			local cue = AudioCatalog.get(cueId)
			if cue then
				local sound = Instance.new("Sound")
				sound.Name = "FirearmCue"
				sound.SoundId = cue.soundId
				sound.Volume = cue.volume
				sound.PlaybackSpeed = cue.playbackSpeed
				sound.RollOffMaxDistance = cue.rollOffMaxDistance or 120
				sound.Parent = root
				sound:Play()
				Debris:AddItem(sound, 3)
			end

			local worldExclude: { Instance } = { character }
			local seenExclude: { [Instance]: boolean } = { [character] = true }
			local livingTargets: { Instance } = {}
			local claimPoints = Workspace:FindFirstChild("FNABKBaseClaimPoints")
			if claimPoints then
				table.insert(worldExclude, claimPoints)
			end
			for _, otherPlayer in ipairs(Players:GetPlayers()) do
				local otherChar = otherPlayer.Character
				if otherChar and not seenExclude[otherChar] then
					seenExclude[otherChar] = true
					table.insert(worldExclude, otherChar)
					if otherPlayer ~= player then
						local _, _, otherRoot = activeCharacter(otherPlayer)
						if otherRoot then
							table.insert(livingTargets, otherChar)
						end
					end
				end
			end
			for _, descendant in ipairs(map:GetDescendants()) do
				if descendant:IsA("Model") then
					local npcType = descendant:GetAttribute("NPCType")
					if npcType == "Student" or npcType == "Mimic" or npcType == "Creature" or npcType == "Machine" then
						if not seenExclude[descendant] then
							seenExclude[descendant] = true
							table.insert(worldExclude, descendant)
						end
						if descendant:GetAttribute("MimicState") ~= "Defeated"
							and descendant:GetAttribute("EnemyState") ~= "Defeated" then
							table.insert(livingTargets, descendant)
						end
					end
				end
			end

			-- Phase A (World Occlusion): RespectCanCollide=true so non-collidable foliage/corpses never block shots.
			local worldParams = RaycastParams.new()
			worldParams.FilterType = Enum.RaycastFilterType.Exclude
			worldParams.FilterDescendantsInstances = worldExclude
			worldParams.RespectCanCollide = true
			worldParams.IgnoreWater = true

			-- Phase B (Target Hitbox): RespectCanCollide=false restricted to living NPCs and living players.
			local hitboxParams = RaycastParams.new()
			hitboxParams.FilterType = Enum.RaycastFilterType.Include
			hitboxParams.FilterDescendantsInstances = livingTargets
			hitboxParams.RespectCanCollide = false
			hitboxParams.IgnoreWater = true

			local origin = root.Position + Vector3.new(0, 1.5, 0)
			local unitDirection = direction.Unit
			-- lookAt with a parallel up vector yields NaN axes (straight up/down shots).
			local aim = CFrame.lookAt(
				Vector3.zero,
				unitDirection,
				if math.abs(unitDirection.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
			)
			local totals: { [Model]: number } = {}
			local endPositions: { Vector3 } = {}
			local pellets = if state.kind == "Shotgun" then 6 else 1
			for i = 1, pellets do
				local angle = (i - 1) * math.pi / 3
				local ray = if pellets == 1
					then unitDirection
					else (unitDirection + aim.RightVector * math.cos(angle) * 0.025 + aim.UpVector * math.sin(angle) * 0.025).Unit
				local range = if pellets == 1 then 300 else 65
				local worldHit = Workspace:Raycast(origin, ray * range, worldParams)
				local worldDist = if worldHit then worldHit.Distance else range
				local hitboxHit = if #livingTargets > 0
					then Workspace:Raycast(origin, ray * range, hitboxParams)
					else nil
				if hitboxHit and hitboxHit.Distance <= worldDist then
					table.insert(endPositions, hitboxHit.Position)
					local instance: Instance? = hitboxHit.Instance
					while instance and instance ~= Workspace do
						if instance:IsA("Model")
							and (Players:GetPlayerFromCharacter(instance)
								or (instance:IsDescendantOf(map)
									and (instance:GetAttribute("NPCType") == "Student"
										or instance:GetAttribute("NPCType") == "Mimic"
										or instance:GetAttribute("NPCType") == "Creature"
										or instance:GetAttribute("NPCType") == "Machine"))) then
							local damage = if pellets == 1
								then (if state.kind == "Rifle" then 35 else 25)
								else Firearm.shotgunPelletDamage(hitboxHit.Distance)
							totals[instance] = (totals[instance] or 0) + damage
							break
						end
						instance = instance.Parent
					end
				else
					table.insert(endPositions, if worldHit then worldHit.Position else origin + ray * range)
				end
			end

			local wrongful = false
			local defeatedAny, lastHitHealth: number? = false, nil
			for instance, damage in pairs(totals) do
				local target = Players:GetPlayerFromCharacter(instance)
				if target and target ~= player and damage > 0 then
					applyDamage(target, 5)
				elseif instance:GetAttribute("NPCType") == "Student" and damage > 0 then
					local hit = SurvivorHealth.Hit(instance, damage)
					if hit then
						SurvivorDefense.attacked(instance, player, applyDamage)
					end
					wrongful = hit or wrongful
				else
					local remaining = EnemyHealth.damage(instance, damage)
					if remaining and remaining <= 0 then
						defeatedAny = true
						for _, descendant in ipairs(instance:GetDescendants()) do
							if descendant:IsA("BasePart") and descendant.Name ~= "Root" then
								descendant.Color = Color3.fromRGB(35, 41, 47)
								descendant.Material = Enum.Material.Slate
							end
						end
					elseif remaining then
						lastHitHealth = remaining
					end
				end
			end
			if defeatedAny then
				feedback:FireClient(player, "Defeated")
			elseif lastHitHealth then
				feedback:FireClient(player, "Hit", string.format("%d HP", lastHitHealth))
			end
			firearmVfx:FireAllClients(player, origin, endPositions, state.kind, defeatedAny or lastHitHealth ~= nil)
			if wrongful then
				trust.Value = math.max(0, trust.Value - (config.wrongfulHitTrustPenalty or 10))
				local alert = roundState:FindFirstChild("Alert")
				if alert and alert:IsA("IntValue") then
					alert.Value += config.wrongfulHitAlertIncrease or 1
					feedback:FireClient(player, "WrongfulHit", string.format("Trust %d | Alert %d", trust.Value, alert.Value))
				else
					feedback:FireClient(player, "WrongfulHit", "Survivor hit")
				end
			end
		end
	end)

	local function snapshotWeaponMap(owned: { [string]: FirearmEntry }, now: number)
		local result = {}
		for kind, entry in pairs(owned) do
			local state = Firearm.snapshot(entry.state, now)
			if not state then
				return nil
			end
			state.id = entry.id
			result[kind] = state
		end
		return result
	end

	local function snapshotCarried(now: number)
		local carried = {}
		for player, owned in pairs(firearms) do
			local saved = snapshotWeaponMap(owned, now)
			if not saved then
				return nil
			end
			table.insert(carried, { owner = player.UserId, weapons = saved })
		end
		for userId, owned in pairs(absentFirearms) do
			local saved = snapshotWeaponMap(owned, now)
			if not saved then
				return nil
			end
			table.insert(carried, { owner = userId, weapons = saved })
		end
		table.sort(carried, function(a, b)
			return a.owner < b.owner
		end)
		return carried
	end

	local function snapshotPickups(now: number)
		local pickups = {}
		for pickup, record in pairs(worldWeapons) do
			local p = pickup.Position
			local saved = if record.entry then Firearm.snapshot(record.entry.state, now) else nil
			if record.entry and not saved then
				return nil
			end
			table.insert(pickups, {
				id = record.id,
				kind = record.kind,
				loaded = if saved then saved.loaded else 0,
				cooldown = if saved then saved.cooldown else 0,
				position = { p.X, p.Y, p.Z },
			})
		end
		return pickups
	end

	return {
		firearms = firearms,
		ammunition = ammunition,
		spawnWeaponPickup = spawnWeaponPickup,
		registerPlayer = registerPlayer,
		handlePlayerRemoving = handlePlayerRemoving,
		cancelBoxReload = cancelBoxReload,
		snapshotWeaponMap = snapshotWeaponMap,
		snapshotCarried = snapshotCarried,
		snapshotPickups = snapshotPickups,
	}
end

return table.freeze(FirearmService)
