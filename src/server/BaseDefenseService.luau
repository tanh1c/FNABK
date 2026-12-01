--!strict
-- Base defense, B1 barricade, building storage chests, and building power panels.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Inventory = require(script.Parent:WaitForChild("Inventory"))
local BasePower = require(script.Parent:WaitForChild("BasePower"))
local Barricade = require(script.Parent:WaitForChild("Barricade"))
local PickupVisuals = require(script.Parent:WaitForChild("PickupVisuals"))

export type Context = {
	map: Folder,
	roundState: Folder,
	roundStatus: StringValue,
	storageRemote: RemoteEvent,
	shareFeedback: RemoteEvent,
	inventories: { [Player]: Inventory.Slots },
	revisions: { [Player]: number },
	activeCharacter: (Player) -> (Model?, Humanoid?, BasePart?),
	refresh: (Player) -> (),
	cancelBoxReload: (Player, Inventory.Item) -> (),
}

local BaseDefenseService = {}

function BaseDefenseService.Start(ctx: Context)
	local map = ctx.map
	local roundState = ctx.roundState
	local roundStatus = ctx.roundStatus
	local storageRemote = ctx.storageRemote
	local shareFeedback = ctx.shareFeedback
	local inventories = ctx.inventories
	local revisions = ctx.revisions
	local activeCharacter = ctx.activeCharacter
	local refresh = ctx.refresh
	local cancelBoxReload = ctx.cancelBoxReload

	local lastStorage: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
	local storages: { [string]: Inventory.Slots } = {}
	local storageRevision: { [string]: number } = {}
	local storagePoints: { [string]: BasePart } = {}
	local storageUpgraded: { [string]: boolean } = {}
	local defenseState: Barricade.State? = nil
	local defensePart: BasePart? = nil
	local updateDefense: (() -> ())? = nil
	local defenseRestored = false

	local function storageAccess(player: Player, name: string): boolean
		local point = storagePoints[name]
		local character, _, root = activeCharacter(player)
		if roundStatus.Value ~= "Running" or not point or not character or not root or (point.Position - root.Position).Magnitude > 6 then
			return false
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { character }
		local origin = root.Position + Vector3.new(0, 1.5, 0)
		local hit = Workspace:Raycast(origin, point.Position - origin, params)
		return hit ~= nil and hit.Instance == point
	end

	local function sendStorage(player: Player, name: string, open: boolean?)
		storageRemote:FireClient(
			player,
			if open then "Open" else "Update",
			name,
			Inventory.summary(storages[name]),
			storageRevision[name],
			storageUpgraded[name] == true
		)
	end

	local function updateNearbyStorage(name: string)
		for _, player in ipairs(Players:GetPlayers()) do
			if storageAccess(player, name) then
				sendStorage(player, name)
			end
		end
	end

	local anchors = Workspace:WaitForChild("FNABKBaseClaimPoints")
	-- ponytail: B1 left entrance only; mark other entrances after exit routes are reviewed.
	local campus = Workspace:WaitForChild("FNABK_Campus_PixelBuildings_PhaseC_v6")
	local b1 = campus:FindFirstChild("B1", true)
	local doors = b1 and b1:FindFirstChild("B1_MainEntryDoors_v1")
	local door = doors and doors:FindFirstChild("MainDoorLeft")
	if door and door:IsA("BasePart") then
		local closed = door:GetAttribute("DoorClosed")
		if typeof(closed) == "CFrame" then
			local barricade = Instance.new("Part")
			barricade.Name = "B1Barricade"
			barricade.Size = Vector3.new(5.8, 7.5, 0.6)
			barricade.CFrame = closed
			barricade.Anchored = true
			barricade.CanCollide = false
			barricade.Color = Color3.fromRGB(101, 79, 55)
			barricade.Transparency = 1
			barricade.Parent = map
			barricade.CanQuery = barricade.CanCollide

			local state = Barricade.new()
			defenseState, defensePart = state, barricade

			local frame = Instance.new("Folder")
			frame.Name = "DamagedFrame"
			frame.Parent = barricade
			for _, x in ipairs({ -2.6, 2.6 }) do
				local post = Instance.new("Part")
				post.Size = Vector3.new(0.3, 7.5, 0.6)
				post.CFrame = closed * CFrame.new(x, 0, 0)
				post.Anchored = true
				post.CanCollide = false
				post.CanTouch = false
				post.CanQuery = false
				post.Color = barricade.Color
				post.Transparency = 1
				post.Parent = frame
			end

			local planksFolder = Instance.new("Folder")
			planksFolder.Name = "BarricadePlanks"
			planksFolder.Parent = barricade
			local planks: { Part } = {}
			local plankLayouts = {
				{ offset = CFrame.new(0, -2.1, -0.15) * CFrame.Angles(0, 0, math.rad(3)), color = Color3.fromRGB(115, 86, 58) },
				{ offset = CFrame.new(0, -0.7, 0.12) * CFrame.Angles(0, 0, math.rad(-4)), color = Color3.fromRGB(102, 76, 51) },
				{ offset = CFrame.new(0, 0.8, -0.12) * CFrame.Angles(0, 0, math.rad(2.5)), color = Color3.fromRGB(122, 92, 62) },
				{ offset = CFrame.new(0, 2.2, 0.15) * CFrame.Angles(0, 0, math.rad(-3.5)), color = Color3.fromRGB(98, 73, 49) },
			}
			for index, layout in ipairs(plankLayouts) do
				local plank = Instance.new("Part")
				plank.Name = "Plank" .. tostring(index)
				plank.Size = Vector3.new(5.6, 0.75, 0.25)
				plank.CFrame = closed * layout.offset
				plank.Anchored = true
				plank.CanCollide = false
				plank.CanTouch = false
				plank.CanQuery = false
				plank.CastShadow = false
				plank.Material = Enum.Material.WoodPlanks
				plank.Color = layout.color
				plank.Transparency = 1
				plank.Parent = planksFolder
				table.insert(planks, plank)
			end

			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "BarricadePrompt"
			prompt.ActionText = "Install: 3 scrap + 1 cloth"
			prompt.ObjectText = "B1 defense"
			prompt.KeyboardKeyCode = Enum.KeyCode.L
			prompt.MaxActivationDistance = 6
			prompt.RequiresLineOfSight = false
			prompt.Parent = barricade

			local function refreshBarricade()
				barricade:SetAttribute("Health", state.health)
				barricade:SetAttribute("Installed", state.installed)
				barricade.CanCollide = state.installed and state.health > 0
				-- Firearm rays must pass through a destroyed or uninstalled barricade.
				barricade.CanQuery = barricade.CanCollide
				barricade.Transparency = 1
				local visiblePlanks = if not state.installed or state.health <= 0
					then 0
					elseif state.health > 75 then 4
					elseif state.health > 50 then 3
					elseif state.health > 25 then 2
					else 1
				for index, plank in ipairs(planks) do
					plank.Transparency = if index <= visiblePlanks then 0 else 1
				end
				for _, post in ipairs(frame:GetChildren()) do
					if post:IsA("BasePart") then
						post.Transparency = if state.installed and state.health == 0 then 0 else 1
					end
				end
				prompt.ActionText = if not state.installed
					then "Install: 3 scrap + 1 cloth"
					elseif state.health < 100 then "Repair: 2 scrap"
					else "Barricade intact"
			end
			updateDefense = refreshBarricade

			local strike = Instance.new("BindableEvent")
			strike.Name = "WaveStrike"
			strike.Parent = barricade
			local lastStrike: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
			strike.Event:Connect(function(enemy: Model)
				local active = roundState:FindFirstChild("ActiveBase")
				local phase = roundState:FindFirstChild("SurvivalPhase")
				local waves = map:FindFirstChild("WaveAttackers")
				if roundStatus.Value ~= "Running"
					or not active or not active:IsA("StringValue") or active.Value ~= "B1"
					or not phase or not phase:IsA("StringValue")
					or (phase.Value ~= "Night" and phase.Value ~= "SignalGrace" and phase.Value ~= "RescueWait")
					or not waves or typeof(enemy) ~= "Instance" or not enemy:IsA("Model") or enemy.Parent ~= waves
					or enemy:GetAttribute("NPCType") ~= "Creature" or enemy:GetAttribute("EnemyState") ~= "Chase"
					or not enemy.PrimaryPart or (enemy.PrimaryPart.Position - barricade.Position).Magnitude > 7
					or os.clock() - (lastStrike[enemy] or -math.huge) < 2 then
					return
				end
				local ray = RaycastParams.new()
				ray.FilterType = Enum.RaycastFilterType.Exclude
				ray.FilterDescendantsInstances = { enemy, door }
				ray.RespectCanCollide = true
				local hit = Workspace:Raycast(enemy.PrimaryPart.Position, barricade.Position - enemy.PrimaryPart.Position, ray)
				if not hit or hit.Instance ~= barricade then
					return
				end
				if Barricade.damage(state, 20) then
					lastStrike[enemy] = os.clock()
					refreshBarricade()
				end
			end)

			prompt.Triggered:Connect(function(player)
				local character, _, root = activeCharacter(player)
				local slots = inventories[player]
				local active = roundState:FindFirstChild("ActiveBase")
				if roundStatus.Value ~= "Running"
					or not active or not active:IsA("StringValue") or active.Value ~= "B1"
					or not character or not root or not slots
					or (root.Position - barricade.Position).Magnitude > 6 then
					return
				end
				local ray = RaycastParams.new()
				ray.FilterType = Enum.RaycastFilterType.Exclude
				ray.FilterDescendantsInstances = { character, barricade, door }
				ray.RespectCanCollide = true
				if Workspace:Raycast(root.Position, barricade.Position - root.Position, ray) then
					return
				end
				if not state.installed or state.health == 0 then
					local overlap = OverlapParams.new()
					overlap.FilterType = Enum.RaycastFilterType.Exclude
					overlap.FilterDescendantsInstances = { barricade }
					for _, part in ipairs(Workspace:GetPartBoundsInBox(barricade.CFrame, barricade.Size, overlap)) do
						local model = part:FindFirstAncestorOfClass("Model")
						if model and model:FindFirstChildOfClass("Humanoid") then
							shareFeedback:FireClient(player, "Clear the doorway first")
							return
						end
					end
				end
				local changed = if state.installed then Barricade.repair(state, slots) else Barricade.install(state, slots)
				if changed then
					refreshBarricade()
					refresh(player)
				else
					shareFeedback:FireClient(player, "Barricade intact or materials missing")
				end
			end)
			refreshBarricade()
		end
	end

	for _, anchor in ipairs(anchors:GetChildren()) do
		if not anchor:IsA("BasePart") then
			continue
		end
		local chest = Instance.new("Part")
		chest.Name = "Storage_" .. anchor.Name
		chest.Size = Vector3.new(2, 1.5, 1.5)
		chest.Position = anchor.Position + Vector3.new(3, 0, 0)
		chest.Anchored = true
		chest.CanCollide = false
		chest.Color = Color3.fromRGB(92, 79, 62)
		chest.Parent = map
		PickupVisuals.attachStorageVisual(chest)
		storages[anchor.Name] = Inventory.new()
		storageRevision[anchor.Name] = 0
		storagePoints[anchor.Name] = chest

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Open storage"
		prompt.ObjectText = anchor.Name
		prompt.MaxActivationDistance = 6
		prompt.RequiresLineOfSight = false
		prompt.Parent = chest
		prompt.Triggered:Connect(function(player)
			if storageAccess(player, anchor.Name) then
				sendStorage(player, anchor.Name, true)
			end
		end)
	end

	storageRemote.OnServerEvent:Connect(function(player, action, name, slot, revision)
		local now = os.clock()
		if now - (lastStorage[player] or -math.huge) < 0.15 then
			return
		end
		lastStorage[player] = now
		if type(name) ~= "string" or not storages[name] or not storageAccess(player, name) or type(revision) ~= "number" then
			return
		end
		local inventory = inventories[player]
		if not inventory then
			return
		end
		if action == "Upgrade" then
			if revision ~= revisions[player] then
				sendStorage(player, name)
				refresh(player)
				return
			end
			if storageUpgraded[name] then
				shareFeedback:FireClient(player, "Storage already upgraded")
				return
			end
			if Inventory.count(inventory, "Scrap") < 2 then
				shareFeedback:FireClient(player, "Need 2 scrap")
				return
			end
			Inventory.removeFirst(inventory, "Scrap")
			Inventory.removeFirst(inventory, "Scrap")
			storageUpgraded[name] = true
			storageRevision[name] += 1
			refresh(player)
			updateNearbyStorage(name)
			shareFeedback:FireClient(player, "Storage expanded")
			return
		end
		local maxSlots = if action == "Take" and storageUpgraded[name] then 16 else 8
		if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > maxSlots then
			return
		end
		if action ~= "Deposit" and action ~= "Take" then
			return
		end
		local source = if action == "Deposit" then inventory else storages[name]
		local destination = if action == "Deposit" then storages[name] else inventory
		local expectedRevision = if action == "Deposit" then revisions[player] else storageRevision[name]
		if revision ~= expectedRevision then
			sendStorage(player, name)
			refresh(player)
			return
		end
		local moved = source[slot] and source[slot][1]
		local destLimit = if action == "Deposit" and storageUpgraded[name] then 16 else 8
		if Inventory.transfer(source, destination, slot, 1, destLimit) then
			if action == "Deposit" and moved then
				cancelBoxReload(player, moved)
			end
			storageRevision[name] += 1
			refresh(player)
			updateNearbyStorage(name)
			return
		end
		if moved then
			shareFeedback:FireClient(player, "Unable to transfer item; check available space")
		end
		sendStorage(player, name)
	end)

	local powerStates = Instance.new("Folder")
	powerStates.Name = "BuildingPower"
	powerStates.Parent = roundState
	local campusBuildings = campus:WaitForChild("Buildings")
	for _, anchor in ipairs(anchors:GetChildren()) do
		if not anchor:IsA("BasePart") then
			continue
		end
		local powered = Instance.new("BoolValue")
		powered.Name = anchor.Name
		powered.Parent = powerStates
		local building = campusBuildings:FindFirstChild(anchor.Name)
		if building then
			BasePower.bindLights(building, powered)
		end

		local point = Instance.new("Part")
		point.Name = "Power_" .. anchor.Name
		point.Size = Vector3.new(1.5, 1.5, 1)
		point.Position = anchor.Position + Vector3.new(-3, 0, 0)
		point.Color = Color3.fromRGB(74, 82, 77)
		point.Anchored = true
		point.CanCollide = false
		point.Parent = map
		PickupVisuals.attachPowerPanelVisual(point, powered)

		local light = Instance.new("PointLight")
		light.Name = "RestoredLight"
		light.Enabled = false
		light.Range = 24
		light.Brightness = 1.5
		light.Color = Color3.fromRGB(255, 220, 164)
		light.Parent = point

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "RestorePower"
		prompt.ActionText = "Restore power: 2 electronics + 2 scrap"
		prompt.ObjectText = anchor.Name
		prompt.KeyboardKeyCode = Enum.KeyCode.P
		prompt.MaxActivationDistance = 6
		prompt.RequiresLineOfSight = false
		prompt.Parent = point

		local function refreshPower()
			light.Enabled = powered.Value
			prompt.Enabled = not powered.Value
		end
		powered.Changed:Connect(refreshPower)
		refreshPower()

		prompt.Triggered:Connect(function(player)
			local character, _, root = activeCharacter(player)
			local inventory = inventories[player]
			if roundStatus.Value ~= "Running" or not character or not root or not inventory or (root.Position - point.Position).Magnitude > 6 then
				return
			end
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { character }
			local origin = root.Position + Vector3.new(0, 1.5, 0)
			local hit = Workspace:Raycast(origin, point.Position - origin, params)
			if not hit or hit.Instance ~= point then
				return
			end
			if BasePower.restore(powered, inventory) then
				refresh(player)
				shareFeedback:FireClient(player, anchor.Name .. " power restored")
			else
				shareFeedback:FireClient(player, "Need 2 electronics and 2 scrap")
			end
		end)
	end

	local function defenseSnapshot()
		return if defenseState then { B1 = { installed = defenseState.installed, health = defenseState.health } } else nil
	end

	-- ponytail: one B1 defense; add reviewed entrances as their state is implemented.
	local function restoreDefense(data: any): boolean
		if defenseRestored or not defenseState or not defensePart or not updateDefense or type(data) ~= "table" then
			return false
		end
		for key in pairs(data) do
			if key ~= "B1" then
				return false
			end
		end
		local restored = Barricade.restore(data.B1)
		if not restored or defenseState.installed or defenseState.health ~= 0 then
			return false
		end
		if restored.installed and restored.health > 0 then
			local overlap = OverlapParams.new()
			overlap.FilterType = Enum.RaycastFilterType.Exclude
			overlap.FilterDescendantsInstances = { defensePart }
			for _, part in ipairs(Workspace:GetPartBoundsInBox(defensePart.CFrame, defensePart.Size, overlap)) do
				local model = part:FindFirstAncestorOfClass("Model")
				if model and model:FindFirstChildOfClass("Humanoid") then
					return false
				end
			end
		end
		defenseState.installed = restored.installed
		defenseState.health = restored.health
		defenseRestored = true
		updateDefense()
		return true
	end

	local function cleanupPlayer(player: Player)
		lastStorage[player] = nil
	end

	return {
		storages = storages,
		storageUpgraded = storageUpgraded,
		cleanupPlayer = cleanupPlayer,
		defenseSnapshot = defenseSnapshot,
		restoreDefense = restoreDefense,
	}
end

return table.freeze(BaseDefenseService)
