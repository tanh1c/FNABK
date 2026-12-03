--!strict
-- AC-01/AC-02/AC-09: server-owned pickup, inventory, needs, trading, and survival orchestrator.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BagLocation = require(script.Parent:WaitForChild("BagLocation"))
local BaseDefenseService = require(script.Parent:WaitForChild("BaseDefenseService"))
local Firearm = require(script.Parent:WaitForChild("Firearm"))
local FirearmService = require(script.Parent:WaitForChild("FirearmService"))
local Inventory = require(script.Parent:WaitForChild("Inventory"))
local Needs = require(script.Parent:WaitForChild("Needs"))
local PickupVisuals = require(script.Parent:WaitForChild("PickupVisuals"))
local SessionSupplies = require(script.Parent:WaitForChild("SessionSupplies"))
local SupplyDropService = require(script.Parent:WaitForChild("SupplyDropService"))
local SurvivorHelp = require(script.Parent:WaitForChild("SurvivorHelp"))
local SurvivorTrade = require(script.Parent:WaitForChild("SurvivorTrade"))

type MedkitConfig = {
	medkitHealAmount: number,
	medkitPickupRangeStuds: number,
	wrongfulHitTrustPenalty: number?,
	wrongfulHitAlertIncrease: number?,
}

local MedkitService = {}

local function activeCharacter(player: Player): (Model?, Humanoid?, BasePart?)
	local character = player.Character
	if not character
		or player:GetAttribute("FNABKDowned") == true
		or player:GetAttribute("FNABKEliminated") == true
		or character:GetAttribute("FNABKDowned") == true
		or character:GetAttribute("FNABKEliminated") == true then
		return nil, nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil, nil
	end
	return character, humanoid, root
end

local function makeRemote(parent: Instance, name: string): RemoteEvent
	local existing = parent:FindFirstChild(name)
	if existing then
		assert(existing:IsA("RemoteEvent"), name .. " must be a RemoteEvent")
		return existing
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = parent
	return remote
end

function MedkitService.Start(
	map: Folder,
	config: MedkitConfig,
	applyDamage: (Player, number, boolean?) -> number?,
	gunshot: BindableEvent,
	dayEvents: BindableEvent
)
	local remotes = ReplicatedStorage:WaitForChild("FNABKRemotes")
	local roundState = ReplicatedStorage:WaitForChild("FNABKRoundState")
	local roundStatus = roundState:WaitForChild("RoundStatus") :: StringValue
	local trust = roundState:WaitForChild("Trust") :: IntValue

	local request = makeRemote(remotes, "MedkitRequest")
	local feedback = makeRemote(remotes, "MedkitFeedback")
	local inventorySnapshot = makeRemote(remotes, "InventorySnapshot")
	local inventorySync = makeRemote(remotes, "InventorySync")
	local consume = makeRemote(remotes, "ConsumeRequest")
	local share = makeRemote(remotes, "ShareRequest")
	local shareFeedback = makeRemote(remotes, "ShareFeedback")
	local gunRequest = makeRemote(remotes, "PistolRequest")
	local storageRemote = makeRemote(remotes, "BaseStorage")
	local actionVfx = makeRemote(remotes, "PlayerActionVFX")

	local inventories: { [Player]: Inventory.Slots } = {}
	local needs: { [Player]: Needs.State } = {}
	local sessions = SessionSupplies.new()
	local lastSync: { [Player]: number } = {}
	local lastConsume: { [Player]: number } = {}
	local lastShare: { [Player]: number } = {}
	local lastMedkit: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
	local bandaging: { [Player]: { id: string } } = {}
	local healSeq: { [Player]: number } = {}
	local repairHoldMaps: { { [Player]: number } } = {}
	local revisions: { [Player]: number } = {}
	local bags: { [BasePart]: { owner: number, items: Inventory.Slots, weapons: { [string]: FirearmService.FirearmEntry } } } = {}

	local function resolveDropPosition(position: Vector3?): Vector3?
		local base = roundState:FindFirstChild("ActiveBase")
		local points = Workspace:FindFirstChild("FNABKBaseClaimPoints")
		local anchor = base and base:IsA("StringValue") and points and points:FindFirstChild(base.Value)
		local spawn = map:FindFirstChild("PlayerSpawn")
		local fallback = if anchor and anchor:IsA("BasePart") then anchor.Position + Vector3.new(0, 2, 0) else nil
		local spawnPosition = if spawn and spawn:IsA("BasePart") then spawn.Position + Vector3.new(0, 2, 0) else nil
		local candidate = position or Vector3.new(0, Workspace.FallenPartsDestroyHeight - 100, 0)
		return BagLocation.resolve(candidate, Workspace.FallenPartsDestroyHeight, fallback, spawnPosition)
	end

	local function refreshNeeds(player: Player)
		player:SetAttribute("FNABKFood", needs[player].food)
		player:SetAttribute("FNABKWater", needs[player].water)
	end

	local function refresh(player: Player)
		revisions[player] = (revisions[player] or 0) + 1
		local count = Inventory.count(inventories[player], "Medkit")
		player:SetAttribute("FNABKMedkitCount", count)
		player:SetAttribute("FNABKHasMedkit", count > 0)
		inventorySnapshot:FireClient(player, Inventory.summary(inventories[player]), revisions[player])
	end

	local firearmService = FirearmService.Start({
		map = map,
		config = config,
		roundState = roundState,
		roundStatus = roundStatus,
		trust = trust,
		gunRequest = gunRequest,
		feedback = feedback,
		applyDamage = applyDamage,
		gunshot = gunshot,
		inventories = inventories,
		activeCharacter = activeCharacter,
		refresh = refresh,
		resolveDropPosition = resolveDropPosition,
	})

	local function cancelBoxReload(player: Player, item: Inventory.Item)
		if bandaging[player] and bandaging[player].id == item.id then
			bandaging[player] = nil
			player:SetAttribute("FNABKBandaging", false)
		end
		firearmService.cancelBoxReload(player, item.id)
	end

	local defenseService = BaseDefenseService.Start({
		map = map,
		roundState = roundState,
		roundStatus = roundStatus,
		storageRemote = storageRemote,
		shareFeedback = shareFeedback,
		inventories = inventories,
		revisions = revisions,
		activeCharacter = activeCharacter,
		refresh = refresh,
		cancelBoxReload = cancelBoxReload,
	})

	local supplyService = SupplyDropService.Start({
		map = map,
		config = config,
		roundState = roundState,
		roundStatus = roundStatus,
		dayEvents = dayEvents,
		feedback = feedback,
		inventories = inventories,
		sessions = sessions,
		activeCharacter = activeCharacter,
		refresh = refresh,
		ammunition = firearmService.ammunition,
		spawnWeaponPickup = firearmService.spawnWeaponPickup,
		getExpectedStorages = function()
			local expected: { [string]: boolean } = {}
			for name in pairs(defenseService.storages) do
				expected[name] = true
			end
			return expected
		end,
	})

	local function dropBag(player: Player, position: Vector3)
		bandaging[player] = nil
		player:SetAttribute("FNABKBandaging", false)
		local slots = inventories[player]
		local weapons = firearmService.firearms[player]
		if not slots or not weapons or (#slots == 0 and not next(weapons)) then
			return
		end
		local bagPosition = resolveDropPosition(position)
		if not bagPosition then
			warn("[FNABK] Recovery bag retained in inventory: no safe location")
			return
		end
		local bag = Instance.new("Part")
		bag.Name = "RecoveryBag"
		bag.Size = Vector3.new(2, 1, 1.5)
		bag.Position = bagPosition
		bag.Anchored = true
		bag.CanCollide = false
		bag.Color = Color3.fromRGB(103, 82, 55)
		bag.Parent = map
		PickupVisuals.attachRecoveryBagVisual(bag)

		local contents = Inventory.snapshot(slots)
		local bagWeapons: { [string]: FirearmService.FirearmEntry } = {}
		bags[bag] = { owner = player.UserId, items = contents, weapons = bagWeapons }
		bag.Destroying:Connect(function()
			bags[bag] = nil
		end)
		for kind, entry in pairs(weapons) do
			entry.reloadVersion += 1
			Firearm.cancelReload(entry.state)
			entry.tool:SetAttribute("Reloading", false)
			entry.tool.Parent = bag
			bagWeapons[kind], weapons[kind] = entry, nil
		end
		table.clear(slots)
		refresh(player)

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Take item"
		prompt.ObjectText = player.DisplayName .. "'s bag"
		prompt.MaxActivationDistance = 6
		prompt.RequiresLineOfSight = false
		prompt.Parent = bag
		prompt.Enabled = #contents > 0
		prompt.Triggered:Connect(function(taker: Player)
			local character, _, root = activeCharacter(taker)
			local destination = inventories[taker]
			if roundStatus.Value ~= "Running" or not character or not root or not destination or (root.Position - bag.Position).Magnitude > 6 then
				return
			end
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { character }
			local origin = root.Position + Vector3.new(0, 1.5, 0)
			local hit = Workspace:Raycast(origin, bag.Position - origin, params)
			if not hit or hit.Instance ~= bag then
				return
			end
			if not Inventory.transferFirstFitting(contents, destination) then
				feedback:FireClient(taker, "MedkitFull")
				return
			end
			refresh(taker)
			prompt.Enabled = #contents > 0
			if #contents == 0 and not next(bagWeapons) then
				bag:Destroy()
			end
		end)

		local weaponPrompt = Instance.new("ProximityPrompt")
		weaponPrompt.ActionText = "Take weapon"
		weaponPrompt.ObjectText = player.DisplayName .. "'s bag"
		weaponPrompt.KeyboardKeyCode = Enum.KeyCode.V
		weaponPrompt.MaxActivationDistance = 6
		weaponPrompt.RequiresLineOfSight = false
		weaponPrompt.Enabled = next(bagWeapons) ~= nil
		weaponPrompt.Parent = bag
		weaponPrompt.Triggered:Connect(function(taker: Player)
			local character, _, root = activeCharacter(taker)
			local owned = firearmService.firearms[taker]
			local backpack = taker:FindFirstChildOfClass("Backpack")
			if roundStatus.Value ~= "Running" or not bag.Parent or not character or not root or not owned or not backpack or (root.Position - bag.Position).Magnitude > 6 then
				return
			end
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { character }
			local origin = root.Position + Vector3.new(0, 1.5, 0)
			local hit = Workspace:Raycast(origin, bag.Position - origin, params)
			if not hit or hit.Instance ~= bag then
				return
			end
			local chosen: string? = nil
			for kind in pairs(bagWeapons) do
				if not owned[kind] then
					chosen = kind
					break
				end
			end
			if not chosen then
				shareFeedback:FireClient(taker, "You already carry these weapons")
				return
			end
			local entry = bagWeapons[chosen]
			bagWeapons[chosen], owned[chosen] = nil, entry
			entry.tool.Parent = backpack
			weaponPrompt.Enabled = next(bagWeapons) ~= nil
			if #contents == 0 and not next(bagWeapons) then
				bag:Destroy()
			end
		end)
	end

	local function register(player: Player)
		local session = sessions:get(player.UserId)
		inventories[player] = session.items
		needs[player] = session.needs
		firearmService.registerPlayer(player)
		refreshNeeds(player)
		refresh(player)
	end
	Players.PlayerAdded:Connect(register)
	Players.PlayerRemoving:Connect(function(player)
		bandaging[player] = nil
		healSeq[player] = nil
		player:SetAttribute("FNABKBandaging", false)
		for _, holds in ipairs(repairHoldMaps) do
			holds[player] = nil
		end
		firearmService.handlePlayerRemoving(player)
		defenseService.cleanupPlayer(player)
		inventories[player] = nil
		needs[player] = nil
		lastSync[player] = nil
		lastConsume[player] = nil
		lastShare[player] = nil
		lastMedkit[player] = nil
		revisions[player] = nil
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		register(player)
	end

	local day = roundState:WaitForChild("SurvivalDay") :: IntValue
	for _, student in ipairs(map:GetDescendants()) do
		if not student:IsA("Model") or student:GetAttribute("NPCType") ~= "Student" or not student.PrimaryPart then
			continue
		end
		local root = student.PrimaryPart
		local function updateWary()
			local wary = student:GetAttribute("TradeWary") == true
			local taken = student:GetAttribute("TradeTaken") or 0
			local nowWary = trust.Value >= 30 and trust.Value < 70
			if nowWary and not wary then
				student:SetAttribute("TradeWaryStock", 4 - taken)
				student:SetAttribute("TradeWaryTaken", 0)
				student:SetAttribute("TradeWary", true)
			elseif trust.Value >= 70 and wary then
				student:SetAttribute("TradeWary", false)
				student:SetAttribute("TradeWaryStock", 0)
				student:SetAttribute("TradeWaryTaken", 0)
			end
		end
		trust.Changed:Connect(updateWary)
		updateWary()

		local function hasStudentLOS(player: Player, target: Instance): boolean
			local character, _, playerRoot = activeCharacter(player)
			if not character or not playerRoot then
				return false
			end
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { character }
			local origin = playerRoot.Position + Vector3.new(0, 1.5, 0)
			local hit = Workspace:Raycast(origin, (target :: BasePart).Position - origin, params)
			return hit ~= nil and hit.Instance:IsDescendantOf(student)
		end

		local tradePrompt = Instance.new("ProximityPrompt")
		tradePrompt.Name = "SurvivorTrade"
		tradePrompt.ActionText = "Trade 1 scrap for water"
		tradePrompt.ObjectText = "Survivor"
		tradePrompt.MaxActivationDistance = 6
		tradePrompt.RequiresLineOfSight = false
		tradePrompt.Parent = root
		tradePrompt.Triggered:Connect(function(player)
			local _, _, playerRoot = activeCharacter(player)
			local slots = inventories[player]
			if roundStatus.Value ~= "Running" or student:GetAttribute("StudentState") == "Incapacitated"
				or not playerRoot or not slots or (playerRoot.Position - root.Position).Magnitude > 6
				or not hasStudentLOS(player, root) then
				return
			end
			local taken = student:GetAttribute("TradeTaken") or 0
			local wary = student:GetAttribute("TradeWary") == true
			local waryStock, waryTaken = student:GetAttribute("TradeWaryStock") or 0, student:GetAttribute("TradeWaryTaken") or 0
			local available = if wary then SurvivorTrade.available(trust.Value, waryStock, waryTaken) else SurvivorTrade.available(trust.Value, 4, taken)
			if available == 0 then
				shareFeedback:FireClient(player, "Survivor cannot trade right now")
				return
			end
			if Inventory.count(slots, "Scrap") == 0 then
				shareFeedback:FireClient(player, "Need 1 scrap to trade")
				return
			end
			local scratch = Inventory.snapshot(slots)
			Inventory.removeFirst(scratch, "Scrap")
			local water = { id = HttpService:GenerateGUID(false), kind = "Water" }
			if not Inventory.add(scratch, water) then
				shareFeedback:FireClient(player, "Inventory full")
				return
			end
			Inventory.removeFirst(slots, "Scrap")
			assert(Inventory.add(slots, water))
			taken += 1
			if wary then
				student:SetAttribute("TradeWaryTaken", waryTaken + 1)
			end
			student:SetAttribute("TradeTaken", taken)
			refresh(player)
			shareFeedback:FireClient(player, "Traded 1 scrap for water")
		end)

		local quest = Instance.new("ProximityPrompt")
		quest.Name = "SurvivorFoodQuest"
		quest.ActionText = "Give 1 food"
		quest.ObjectText = "Survivor request"
		quest.KeyboardKeyCode = Enum.KeyCode.J
		quest.MaxActivationDistance = 6
		quest.RequiresLineOfSight = false
		quest.Enabled = student:GetAttribute("FoodQuestCompleted") ~= true
		quest.Parent = root
		student:GetAttributeChangedSignal("FoodQuestCompleted"):Connect(function()
			quest.Enabled = student:GetAttribute("FoodQuestCompleted") ~= true
		end)
		quest.Triggered:Connect(function(player)
			local _, _, playerRoot = activeCharacter(player)
			local slots = inventories[player]
			if roundStatus.Value ~= "Running" or student:GetAttribute("StudentState") == "Incapacitated"
				or not playerRoot or not slots or (playerRoot.Position - root.Position).Magnitude > 6
				or not hasStudentLOS(player, root) then
				return
			end
			if SurvivorHelp.deliverFood(student, trust, slots) then
				quest.Enabled = false
				refresh(player)
				feedback:FireClient(player, "QuestComplete", "Trust " .. trust.Value)
			else
				feedback:FireClient(player, "QuestUnavailable", "Need food or already completed")
			end
		end)

		local repair = Instance.new("Part")
		repair.Name = "SurvivorRepair"
		repair.Size = Vector3.new(1.5, 1, 1)
		repair.CFrame = root.CFrame * CFrame.new(-3, -1.5, 0)
		repair.Anchored = true
		repair.CanCollide = false
		repair.Color = Color3.fromRGB(72, 78, 73)
		repair.Parent = map
		PickupVisuals.attachRepairPropVisual(repair)
		local repairPrompt = Instance.new("ProximityPrompt")
		repairPrompt.Name = "SurvivorRepair"
		repairPrompt.ActionText = "Repair: 1 scrap"
		repairPrompt.ObjectText = "Survivor equipment"
		repairPrompt.KeyboardKeyCode = Enum.KeyCode.U
		repairPrompt.HoldDuration = 3.25
		repairPrompt.MaxActivationDistance = 6
		repairPrompt.RequiresLineOfSight = false
		repairPrompt.Parent = repair

		local waterPrompt = Instance.new("ProximityPrompt")
		waterPrompt.Name = "SurvivorWater"
		waterPrompt.ActionText = "Give 1 water"
		waterPrompt.ObjectText = "Daily help"
		waterPrompt.KeyboardKeyCode = Enum.KeyCode.Y
		waterPrompt.MaxActivationDistance = 6
		waterPrompt.RequiresLineOfSight = false
		waterPrompt.Parent = root
		waterPrompt.Triggered:Connect(function(player)
			local _, _, playerRoot = activeCharacter(player)
			local slots = inventories[player]
			if roundStatus.Value ~= "Running" or student:GetAttribute("StudentState") == "Incapacitated"
				or student:GetAttribute("HelpRewardDay") == day.Value or not playerRoot
				or not slots or (playerRoot.Position - root.Position).Magnitude > 6
				or not hasStudentLOS(player, root) then
				return
			end
			if SurvivorHelp.deliverWater(student, trust, day.Value, slots) then
				refresh(player)
				feedback:FireClient(player, "QuestComplete", "Water delivered; Trust " .. trust.Value)
			else
				feedback:FireClient(player, "QuestUnavailable", "Need 1 water")
			end
		end)

		local repairHolds: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
		table.insert(repairHoldMaps, repairHolds)
		local function canRepair(player: Player): boolean
			local character, _, playerRoot = activeCharacter(player)
			if roundStatus.Value ~= "Running" or student:GetAttribute("StudentState") == "Incapacitated"
				or student:GetAttribute("HelpRewardDay") == day.Value or not character or not playerRoot
				or not inventories[player] or (playerRoot.Position - repair.Position).Magnitude > 6 then
				return false
			end
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { character }
			local origin = playerRoot.Position + Vector3.new(0, 1.5, 0)
			local hit = Workspace:Raycast(origin, repair.Position - origin, params)
			return hit ~= nil and hit.Instance == repair
		end
		repairPrompt.PromptButtonHoldBegan:Connect(function(player)
			local started = os.clock()
			repairHolds[player] = if canRepair(player) then started else nil
			if not repairHolds[player] then
				return
			end
			task.spawn(function()
				while repairHolds[player] == started do
					if not canRepair(player) then
						repairHolds[player] = nil
						return
					end
					task.wait(0.1)
				end
			end)
		end)
		repairPrompt.PromptButtonHoldEnded:Connect(function(player)
			local started = repairHolds[player]
			if started and os.clock() - started < 3 then
				repairHolds[player] = nil
			elseif started then
				task.delay(1, function()
					if repairHolds[player] == started then
						repairHolds[player] = nil
					end
				end)
			end
		end)
		repairPrompt.Triggered:Connect(function(player)
			local started = repairHolds[player]
			repairHolds[player] = nil
			local slots = inventories[player]
			if not started or os.clock() - started < 3 or not slots or not canRepair(player) then
				return
			end
			if SurvivorHelp.repair(student, trust, day.Value, slots) then
				refresh(player)
				feedback:FireClient(player, "QuestComplete", "Equipment repaired; Trust " .. trust.Value)
			else
				feedback:FireClient(player, "QuestUnavailable", "Need 1 scrap")
			end
		end)

		local function refreshRepair()
			local available = student:GetAttribute("HelpRewardDay") ~= day.Value and student:GetAttribute("StudentState") ~= "Incapacitated"
			repairPrompt.Enabled, waterPrompt.Enabled = available, available
		end
		student:GetAttributeChangedSignal("HelpRewardDay"):Connect(refreshRepair)
		student:GetAttributeChangedSignal("StudentState"):Connect(refreshRepair)
		day.Changed:Connect(refreshRepair)
		refreshRepair()
	end

	inventorySync.OnServerEvent:Connect(function(player: Player)
		local now = os.clock()
		if not inventories[player] or now - (lastSync[player] or -math.huge) < 1 then
			return
		end
		lastSync[player] = now
		inventorySnapshot:FireClient(player, Inventory.summary(inventories[player]), revisions[player])
	end)

	consume.OnServerEvent:Connect(function(player: Player, kind: unknown, slot: unknown, revision: unknown)
		local now = os.clock()
		if now - (lastConsume[player] or -math.huge) < 0.2 then
			return
		end
		lastConsume[player] = now
		if kind == "DiscardEmptyAmmo" then
			local slots = inventories[player]
			if roundStatus.Value ~= "Running" or not activeCharacter(player) or not slots
				or typeof(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > 8
				or typeof(revision) ~= "number" or revision ~= revisions[player] then
				return
			end
			local stack = slots[slot]
			if not stack then
				return
			end
			for index, item in ipairs(stack) do
				if (item.kind == "PistolAmmo" or item.kind == "ShotgunAmmo" or item.kind == "RifleAmmo") and item.rounds == 0 then
					Inventory.remove(slots, slot, index)
					refresh(player)
					shareFeedback:FireClient(player, "Empty ammunition box discarded")
					return
				end
			end
			return
		end
		if kind ~= "Food" and kind ~= "Water" and kind ~= "Cloth" and kind ~= "Bandage" then
			return
		end
		local slots, state = inventories[player], needs[player]
		local _, humanoid = activeCharacter(player)
		if roundStatus.Value ~= "Running" or not slots or not state or not humanoid or Inventory.count(slots, kind) == 0 then
			return
		end
		if kind == "Cloth" then
			if Inventory.craftBandage(slots, HttpService:GenerateGUID(false)) then
				refresh(player)
				shareFeedback:FireClient(player, "Crafted bandage")
			else
				shareFeedback:FireClient(player, "Inventory full")
			end
			return
		elseif kind == "Bandage" then
			if bandaging[player] or humanoid.Health >= humanoid.MaxHealth then
				return
			end
			local itemId: string? = nil
			for _, stack in ipairs(slots) do
				if stack[1].kind == "Bandage" then
					itemId = stack[1].id
					break
				end
			end
			if not itemId then
				return
			end
			local use = { id = itemId }
			bandaging[player] = use
			local previousHealth, interrupted = humanoid.Health, false
			local connection: RBXScriptConnection
			connection = humanoid.HealthChanged:Connect(function(value)
				if value < previousHealth then
					interrupted = true
					if bandaging[player] == use then
						bandaging[player] = nil
						player:SetAttribute("FNABKBandaging", false)
					end
					connection:Disconnect()
					shareFeedback:FireClient(player, "Bandage interrupted")
				end
				previousHealth = value
			end)
			player:SetAttribute("FNABKBandaging", true)
			shareFeedback:FireClient(player, "Using bandage (3 seconds)")
			task.delay(3, function()
				if connection.Connected then
					connection:Disconnect()
				end
				if bandaging[player] ~= use then
					return
				end
				bandaging[player] = nil
				if player.Parent then
					player:SetAttribute("FNABKBandaging", false)
				end
				local _, current = activeCharacter(player)
				if interrupted or roundStatus.Value ~= "Running" or current ~= humanoid or inventories[player] ~= slots or humanoid.Health >= humanoid.MaxHealth then
					return
				end
				for itemSlot, stack in ipairs(slots) do
					for index, item in ipairs(stack) do
						if item.id == itemId and item.kind == "Bandage" then
							Inventory.remove(slots, itemSlot, index)
							humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + 15)
							refresh(player)
							actionVfx:FireAllClients(player, "Bandage", nil)
							shareFeedback:FireClient(player, "Bandage applied")
							return
						end
					end
				end
			end)
			return
		end
		if not Needs.consume(state, kind) then
			return
		end
		Inventory.removeFirst(slots, kind)
		refreshNeeds(player)
		refresh(player)
	end)

	share.OnServerEvent:Connect(function(player: Player, slot: unknown, expectedKind: unknown, revision: unknown)
		if typeof(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > 8 or typeof(expectedKind) ~= "string" or typeof(revision) ~= "number" then
			return
		end
		local now = os.clock()
		if now - (lastShare[player] or -math.huge) < 0.3 then
			return
		end
		lastShare[player] = now
		local source = inventories[player]
		local character, _, root = activeCharacter(player)
		if roundStatus.Value ~= "Running" or not source or not character or not root then
			return
		end
		local stack = source[slot]
		if revision ~= revisions[player] or not stack or stack[1].kind ~= expectedKind then
			inventorySnapshot:FireClient(player, Inventory.summary(source), revisions[player])
			shareFeedback:FireClient(player, "Inventory changed; select the item again")
			return
		end
		local nearest: Player? = nil
		local best = config.medkitPickupRangeStuds
		for _, target in ipairs(Players:GetPlayers()) do
			if target == player or not inventories[target] then
				continue
			end
			local targetCharacter, _, targetRoot = activeCharacter(target)
			if not targetCharacter or not targetRoot then
				continue
			end
			local distance = (targetRoot.Position - root.Position).Magnitude
			if distance > best then
				continue
			end
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { character }
			local origin = root.Position + Vector3.new(0, 1.5, 0)
			local hit = Workspace:Raycast(origin, targetRoot.Position - origin, params)
			if hit and hit.Instance:IsDescendantOf(targetCharacter) then
				nearest, best = target, distance
			end
		end
		local moved = stack[1]
		if not nearest then
			shareFeedback:FireClient(player, "No teammate within reach")
		elseif not Inventory.transfer(source, inventories[nearest], slot, 1) then
			shareFeedback:FireClient(player, "Teammate inventory is full")
		else
			cancelBoxReload(player, moved)
			refresh(player)
			refresh(nearest)
			shareFeedback:FireClient(player, "Gave " .. expectedKind .. " to " .. nearest.DisplayName)
			shareFeedback:FireClient(nearest, "Received " .. expectedKind .. " from " .. player.DisplayName)
		end
	end)

	local accumulated = 0
	RunService.Heartbeat:Connect(function(dt)
		if roundStatus.Value ~= "Running" then
			accumulated = 0
			return
		end
		accumulated += dt
		if accumulated < 1 then
			return
		end
		local elapsed = accumulated
		accumulated = 0
		for player, state in pairs(needs) do
			local _, humanoid = activeCharacter(player)
			if humanoid then
				local damage = Needs.advance(state, elapsed)
				refreshNeeds(player)
				if damage > 0 then
					applyDamage(player, damage, false)
				end
			end
		end
	end)

	request.OnServerEvent:Connect(function(player: Player)
		local now = os.clock()
		if now - (lastMedkit[player] or -math.huge) < 0.15 then
			return
		end
		lastMedkit[player] = now
		local _, humanoid = activeCharacter(player)
		if roundStatus.Value ~= "Running" or not humanoid then
			feedback:FireClient(player, "MedkitRejected")
		elseif not inventories[player] or Inventory.count(inventories[player], "Medkit") == 0 then
			feedback:FireClient(player, "MedkitNoItem")
		elseif humanoid.Health >= humanoid.MaxHealth then
			feedback:FireClient(player, "MedkitFullHealth")
		else
			local before = humanoid.Health
			Inventory.removeFirst(inventories[player], "Medkit")
			refresh(player)
			humanoid.Health = math.min(humanoid.MaxHealth, before + config.medkitHealAmount)
			local seq = (healSeq[player] or 0) + 1
			healSeq[player] = seq
			player:SetAttribute("FNABKHealSeq", seq)
			actionVfx:FireAllClients(player, "Medkit", nil)
			feedback:FireClient(player, "MedkitUsed", string.format("+%d HP", math.floor(humanoid.Health - before + 0.5)))
		end
	end)

	print("[FNABK][Medkit] Pickups ready; H heals the carrier")

	local function snapshotSupplies()
		local now = os.clock()
		local carried = firearmService.snapshotCarried(now)
		local pickups = firearmService.snapshotPickups(now)
		if not carried or not pickups then
			return nil
		end
		local buildings, bagSnapshots = {}, {}
		for name, slots in pairs(defenseService.storages) do
			table.insert(buildings, {
				name = name,
				upgraded = defenseService.storageUpgraded[name] == true,
				items = Inventory.snapshot(slots),
			})
		end
		table.sort(buildings, function(a, b)
			return a.name < b.name
		end)
		for bag, record in pairs(bags) do
			local weapons = firearmService.snapshotWeaponMap(record.weapons, now)
			if not weapons then
				return nil
			end
			local p = bag.Position
			table.insert(bagSnapshots, {
				owner = record.owner,
				position = { p.X, p.Y, p.Z },
				items = Inventory.snapshot(record.items),
				weapons = weapons,
			})
		end
		return {
			players = sessions:snapshot(),
			buildings = buildings,
			bags = bagSnapshots,
			carried = carried,
			weaponPickups = pickups,
			supplies = supplyService.snapshotWorldSupplies(),
			processedDay = supplyService.getProcessedDay(),
		}
	end

	local function onRespawn(player: Player, position: Vector3)
		dropBag(player, position)
		local state = needs[player]
		if state then
			state.food, state.water, state.deprived = 50, 50, 0
			refreshNeeds(player)
		end
	end

	return onRespawn, snapshotSupplies, supplyService.restoreDaily, defenseService.defenseSnapshot, defenseService.restoreDefense
end

return table.freeze(MedkitService)
