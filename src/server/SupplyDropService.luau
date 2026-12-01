--!strict
-- World supply pickups, daily supply drops, co-op shared starters, and curated prop anchors.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local layout = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("CampusLayout"))
local DailySupply = require(script.Parent:WaitForChild("DailySupply"))
local Inventory = require(script.Parent:WaitForChild("Inventory"))
local PickupVisuals = require(script.Parent:WaitForChild("PickupVisuals"))
local SessionSupplies = require(script.Parent:WaitForChild("SessionSupplies"))

export type Context = {
	map: Folder,
	config: { medkitPickupRangeStuds: number },
	roundState: Folder,
	roundStatus: StringValue,
	dayEvents: BindableEvent,
	feedback: RemoteEvent,
	inventories: { [Player]: Inventory.Slots },
	sessions: any,
	activeCharacter: (Player) -> (Model?, Humanoid?, BasePart?),
	refresh: (Player) -> (),
	ammunition: Folder,
	spawnWeaponPickup: (string, Vector3, string?, any?) -> (),
	getExpectedStorages: () -> { [string]: boolean },
}

local SupplyDropService = {}

function SupplyDropService.Start(ctx: Context)
	local map = ctx.map
	local config = ctx.config
	local roundState = ctx.roundState
	local roundStatus = ctx.roundStatus
	local dayEvents = ctx.dayEvents
	local feedback = ctx.feedback
	local inventories = ctx.inventories
	local sessions = ctx.sessions
	local activeCharacter = ctx.activeCharacter
	local refresh = ctx.refresh
	local ammunition = ctx.ammunition
	local spawnWeaponPickup = ctx.spawnWeaponPickup
	local getExpectedStorages = ctx.getExpectedStorages

	local worldSupplies: { [BasePart]: any } = {}
	local folder = Instance.new("Folder")
	folder.Name = "Medkits"
	folder.Parent = map

	local first = map:GetAttribute("FNABKMedkitA3")
	local second = map:GetAttribute("FNABKMedkitB4")
	local positions = {
		if typeof(first) == "Vector3" then first else Vector3.new(-46, 0.6, -15) + layout.a3,
		if typeof(second) == "Vector3" then second else Vector3.new(38, 0.6, -28) + layout.b4,
	}

	local function registerPickup(
		box: BasePart,
		visual: Model?,
		kind: string?,
		rounds: number?,
		unmarked: boolean?,
		supplyPoint: string?,
		itemId: string?
	)
		local resolvedKind = kind or "Medkit"
		local item = { id = itemId or HttpService:GenerateGUID(false), kind = resolvedKind, rounds = rounds }
		worldSupplies[box] = {
			item = item,
			point = supplyPoint,
			slot = box:GetAttribute("SupplySlot"),
			unmarked = unmarked == true,
			visual = if visual then visual.Name else nil,
		}
		box.Destroying:Connect(function()
			worldSupplies[box] = nil
		end)
		PickupVisuals.attachSupplyDisplay(box, visual, resolvedKind)

		local marker = Instance.new("BillboardGui")
		marker.Name = "Marker"
		marker.Size = UDim2.fromOffset(110, 28)
		marker.StudsOffset = Vector3.new(0, 1.5, 0)
		marker.AlwaysOnTop = true
		marker.Parent = box
		marker.Enabled = not unmarked

		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 0.2
		label.BackgroundColor3 = Color3.fromRGB(100, 35, 35)
		label.TextColor3 = Color3.new(1, 1, 1)
		label.Font = Enum.Font.GothamBold
		label.TextScaled = true
		label.Text = "+ " .. string.upper(resolvedKind)
		label.Parent = marker

		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Pick Up"
		prompt.ObjectText = resolvedKind
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.MaxActivationDistance = config.medkitPickupRangeStuds
		-- Camera occlusion should not hide the prompt; the server verifies LOS.
		prompt.RequiresLineOfSight = false
		prompt.Parent = box

		local collected = false
		prompt.Triggered:Connect(function(player: Player)
			if collected then
				feedback:FireClient(player, "SupplyTaken")
				return
			end
			if roundStatus.Value ~= "Running" then
				return
			end
			local character, _, root = activeCharacter(player)
			if not character or not root or (root.Position - box.Position).Magnitude > config.medkitPickupRangeStuds then
				feedback:FireClient(player, "MedkitRejected", "Move closer")
				return
			end
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { character }
			params.IgnoreWater = true
			local origin = root.Position + Vector3.new(0, 1.5, 0)
			local hit = Workspace:Raycast(origin, box.Position - origin, params)
			if not hit or (hit.Instance ~= box and not (visual ~= nil and hit.Instance:IsDescendantOf(visual))) then
				feedback:FireClient(player, "MedkitRejected", "Item is blocked")
				return
			end
			local slots = inventories[player]
			if not slots then
				return
			end
			if not Inventory.add(slots, item) then
				feedback:FireClient(player, "MedkitFull")
				return
			end
			collected = true
			worldSupplies[box] = nil
			if box:GetAttribute("SupplySlot") ~= nil then
				box.Parent = map
			end
			box.CanQuery = false
			refresh(player)
			task.delay(1, function()
				if visual then
					visual:Destroy()
				else
					box:Destroy()
				end
			end)
			feedback:FireClient(
				player,
				if resolvedKind == "Medkit" then "MedkitPickedUp" else "SupplyPickedUp",
				if resolvedKind == "Medkit" then "Press H to heal" else resolvedKind .. " collected"
			)
		end)
	end

	local dailyFolder = Instance.new("Folder")
	dailyFolder.Name = "DailySupplies"
	dailyFolder.Parent = map
	local processedDay = 1
	local dailyRestored = false

	local function createDaily(point: string, index: number, position: Vector3, kind: string, rounds: number?, id: string?)
		local stock = dailyFolder:FindFirstChild(point)
		if not stock then
			stock = Instance.new("Folder")
			stock.Name = point
			stock.Parent = dailyFolder
		end
		local box = Instance.new("Part")
		box.Name = kind
		box.Size = Vector3.new(1.2, 0.8, 0.8)
		box.Position = position
		box.Color = Color3.fromRGB(104, 109, 76)
		box.Anchored = true
		box.CanCollide = false
		box:SetAttribute("SupplySlot", index)
		box.Parent = stock
		registerPickup(box, nil, kind, rounds, true, point, id)
	end

	dayEvents.Event:Connect(function(event: string)
		local day = tonumber(event:match("^Day:(%d+)$"))
		if not day or day <= processedDay then
			return
		end
		local playerCount = #Players:GetPlayers()
		if playerCount < 1 or playerCount > 4 then
			return
		end
		local anchors = Workspace:FindFirstChild("FNABKBaseClaimPoints")
		if not anchors then
			return
		end
		local candidates = anchors:GetChildren()
		table.sort(candidates, function(a, b)
			return a.Name < b.Name
		end)
		if #candidates == 0 then
			return
		end
		local active = roundState:FindFirstChild("ActiveBase")
		local selected = {}
		for offset = 0, math.min(4, #candidates - 1) do
			local anchor = candidates[(day * 5 + offset - 1) % #candidates + 1]
			if not anchor:IsA("BasePart") then
				continue
			end
			local stock = dailyFolder:FindFirstChild(anchor.Name)
			if not stock then
				stock = Instance.new("Folder")
				stock.Name = anchor.Name
				stock.Parent = dailyFolder
			end
			table.insert(selected, {
				id = anchor.Name,
				stock = #stock:GetChildren(),
				base = active ~= nil and active:IsA("StringValue") and active.Value == anchor.Name,
			})
		end
		local allocation = DailySupply.points(day, playerCount, selected)
		for _, item in ipairs(allocation) do
			local stock = dailyFolder:FindFirstChild(item.point) :: Folder
			local anchor = anchors:FindFirstChild(item.point) :: BasePart
			local used: { [number]: boolean } = {}
			for _, existing in ipairs(stock:GetChildren()) do
				local slot = existing:GetAttribute("SupplySlot")
				if typeof(slot) == "number" then
					used[slot] = true
				end
			end
			local index = 0
			while used[index] do
				index += 1
			end
			local rounds = ({ PistolAmmo = 20, ShotgunAmmo = 10, RifleAmmo = 30 })[item.kind]
			createDaily(
				item.point,
				index,
				anchor.Position + Vector3.new((index % 5 - 2) * 1.5, 0, 4 + math.floor(index / 5) * 1.5),
				item.kind,
				rounds,
				nil
			)
		end
		processedDay = day
		dailyFolder:SetAttribute("ProcessedDay", day)
	end)

	for index, position in ipairs(positions) do
		local box = Instance.new("Part")
		box.Name = "Medkit" .. index
		box.Size = Vector3.new(2, 1.2, 1.4)
		box.Position = position
		box.Color = Color3.fromRGB(225, 230, 220)
		box.Material = Enum.Material.SmoothPlastic
		box.Anchored = true
		box.CanCollide = false
		box.Parent = folder
		registerPickup(box, nil)
	end

	for index, position in ipairs(positions) do
		for n = 1, 3 do
			local scrap = Instance.new("Part")
			scrap.Name = "Scrap" .. ((index - 1) * 3 + n)
			scrap.Size = Vector3.new(1, 0.6, 1)
			scrap.Position = position + Vector3.new(3 + (n - 1) * 2, 0, 3)
			scrap.Color = Color3.fromRGB(115, 105, 90)
			scrap.Anchored = true
			scrap.CanCollide = false
			scrap.Parent = folder
			registerPickup(scrap, nil, "Scrap")
		end
		local cloth = Instance.new("Part")
		cloth.Name = "Cloth" .. index
		cloth.Size = Vector3.new(1, 0.5, 1)
		cloth.Position = position + Vector3.new(-3, 0, 3)
		cloth.Color = Color3.fromRGB(175, 168, 144)
		cloth.Anchored = true
		cloth.CanCollide = false
		cloth.Parent = folder
		registerPickup(cloth, nil, "Cloth")
		for n = 1, 2 do
			local electronics = Instance.new("Part")
			electronics.Name = "Electronics" .. index .. "_" .. n
			electronics.Size = Vector3.new(1, 0.5, 1)
			electronics.Position = position + Vector3.new(3 + (n - 1) * 2, 0, 6)
			electronics.Color = Color3.fromRGB(73, 91, 88)
			electronics.Anchored = true
			electronics.CanCollide = false
			electronics.Parent = folder
			registerPickup(electronics, nil, "Electronics")
		end
		for n = 1, 2 do
			for _, kind in ipairs({ "Food", "Water" }) do
				local item = Instance.new("Part")
				item.Name = "Initial" .. kind .. index .. "_" .. n
				item.Size = Vector3.new(1, 0.7, 1)
				item.Position = position + Vector3.new(-7 + (n - 1) * 2, 0, if kind == "Food" then -3 else -5)
				item.Color = if kind == "Food" then Color3.fromRGB(153, 111, 72) else Color3.fromRGB(98, 143, 163)
				item.Anchored = true
				item.CanCollide = false
				item.Parent = folder
				registerPickup(item, nil, kind)
			end
		end
	end

	local function addSharedStarterSupplies(player: Player)
		local participant = sessions:claimShared(player.UserId)
		if not participant or participant == 1 then
			return
		end
		for index, position in ipairs(positions) do
			for _, kind in ipairs({ "Food", "Water" }) do
				local item = Instance.new("Part")
				item.Name = "Coop" .. participant .. kind .. index
				item.Size = Vector3.new(1, 0.7, 1)
				item.Position = position + Vector3.new(-7 + (participant - 2) * 2, 0, if kind == "Food" then -7 else -9)
				item.Color = if kind == "Food" then Color3.fromRGB(153, 111, 72) else Color3.fromRGB(98, 143, 163)
				item.Anchored = true
				item.CanCollide = false
				item.Parent = folder
				registerPickup(item, nil, kind)
			end
		end
	end
	Players.PlayerAdded:Connect(addSharedStarterSupplies)
	for _, player in ipairs(Players:GetPlayers()) do
		addSharedStarterSupplies(player)
	end

	for index, spec in ipairs({ { "PistolAmmo", 20 }, { "ShotgunAmmo", 10 }, { "RifleAmmo", 30 } }) do
		local box = Instance.new("Part")
		box.Name = spec[1] :: string
		box.Size = Vector3.new(1.2, 0.8, 0.8)
		box.Position = positions[2] + Vector3.new(index * 3, 0, 0)
		box.Color = Color3.fromRGB(104, 109, 76)
		box.Anchored = true
		box.CanCollide = false
		box.Parent = ammunition
		registerPickup(box, nil, spec[1] :: string, spec[2] :: number)
	end

	for _, spec in ipairs({
		{ "Pistol", "Handgun", Vector3.new(-2, 0.35, 4) },
		{ "Rifle", "M16A4", Vector3.new(1, 0.35, 4) },
		{ "Shotgun", "Shotgun", Vector3.new(4, 0.35, 4) },
	}) do
		spawnWeaponPickup(spec[1] :: string, positions[2] + (spec[3] :: Vector3), spec[2] :: string, nil)
	end

	local campus = Workspace:FindFirstChild("FNABK_Campus_PixelBuildings_PhaseC_v6")
	local props = campus and campus:FindFirstChild("CuratedUserProps_20261104")
	local kit = props and props:FindFirstChild("MedicalKit")
	if kit and kit:IsA("Model") then
		local bounds, size = kit:GetBoundingBox()
		local anchor = Instance.new("Part")
		anchor.Name = "MedkitPickupAnchor"
		anchor.Size = size
		anchor.CFrame = bounds
		anchor.Transparency = 1
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanTouch = false
		anchor.CanQuery = true
		anchor.Parent = kit
		kit:SetAttribute("VisualOnly", false)
		registerPickup(anchor, kit)
	end
	for name, kind in pairs({ FoodApple = "Food", CannedFood = "Food", WaterBottle = "Water", CanteenWater = "Water" }) do
		local visual = props and props:FindFirstChild(name)
		if visual and visual:IsA("Model") then
			local bounds, size = visual:GetBoundingBox()
			local anchor = Instance.new("Part")
			anchor.Name = "SupplyPickupAnchor"
			anchor.Size = size
			anchor.CFrame = bounds
			anchor.Transparency = 1
			anchor.Anchored = true
			anchor.CanCollide = false
			anchor.CanTouch = false
			anchor.CanQuery = true
			anchor.Parent = visual
			registerPickup(anchor, visual, kind)
		end
	end

	local function snapshotWorldSupplies()
		local supplies = {}
		for box, record in pairs(worldSupplies) do
			local p = box.Position
			table.insert(supplies, {
				item = table.clone(record.item),
				position = { p.X, p.Y, p.Z },
				point = record.point,
				slot = record.slot,
				unmarked = record.unmarked,
				visual = record.visual,
			})
		end
		return supplies
	end

	local function restoreDaily(snapshot: any): boolean
		if dailyRestored or processedDay ~= 1 or #dailyFolder:GetChildren() ~= 0 then
			return false
		end
		local expected = getExpectedStorages()
		local _, _, _, _, _, supplies = SessionSupplies.restoreBuildings(snapshot, expected)
		if not supplies then
			return false
		end
		for _, entry in ipairs(supplies) do
			if entry.point then
				createDaily(entry.point, entry.slot, Vector3.new(table.unpack(entry.position)), entry.item.kind, entry.item.rounds, entry.item.id)
			end
		end
		processedDay = snapshot.processedDay
		dailyRestored = true
		dailyFolder:SetAttribute("ProcessedDay", processedDay)
		return true
	end

	local function getProcessedDay(): number
		return processedDay
	end

	return {
		snapshotWorldSupplies = snapshotWorldSupplies,
		restoreDaily = restoreDaily,
		getProcessedDay = getProcessedDay,
	}
end

return table.freeze(SupplyDropService)
