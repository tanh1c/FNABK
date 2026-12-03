--!strict
-- Firearm input only; server owns ammunition and hit results.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local UITheme = require(ReplicatedStorage:WaitForChild("FNABKShared"):WaitForChild("UITheme"))
local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("FNABKRemotes"):WaitForChild("PistolRequest") :: RemoteEvent

local gui = UITheme.createScreenGui("FNABKPistol", 6)
local label = UITheme.createLabel(
	gui,
	"AmmoStatus",
	UDim2.fromOffset(210, 34),
	UDim2.new(1, -12, 1, -218),
	Vector2.new(1, 1),
	15
)
label.Visible = false

local function updateAmmoDock()
	local minimapVisible = player:GetAttribute("FNABKMinimapVisible") ~= false
	label.Position = if minimapVisible then UDim2.new(1, -12, 1, -218) else UDim2.new(1, -12, 1, -16)
end

player:GetAttributeChangedSignal("FNABKMinimapVisible"):Connect(updateAmmoDock)
updateAmmoDock()

local fireGeneration = 0
local charConnections: { RBXScriptConnection } = {}
local toolConnections: { RBXScriptConnection } = {}
local watchedTool: Tool? = nil

local function clearConnections(list: { RBXScriptConnection })
	for _, connection in ipairs(list) do
		connection:Disconnect()
	end
	table.clear(list)
end

local function equipped(character: Model): Tool?
	local tool = character:FindFirstChild("Pistol") or character:FindFirstChild("Rifle") or character:FindFirstChild("Shotgun")
	return if tool and tool:IsA("Tool") then tool else nil
end

local function watch(character: Model)
	clearConnections(charConnections)
	clearConnections(toolConnections)
	watchedTool = nil

	local function refresh()
		local tool = equipped(character)
		if tool ~= watchedTool then
			clearConnections(toolConnections)
			watchedTool = tool
			if tool then
				table.insert(toolConnections, tool:GetAttributeChangedSignal("Loaded"):Connect(refresh))
				table.insert(toolConnections, tool:GetAttributeChangedSignal("Reloading"):Connect(refresh))
			end
		end
		label.Visible = tool ~= nil
		if tool then
			local cap = if tool.Name == "Rifle" then "/30" elseif tool.Name == "Shotgun" then "/6" else "/12"
			local reloading = tool:GetAttribute("Reloading") == true
			label.Text = string.upper(tool.Name)
				.. " "
				.. tostring(tool:GetAttribute("Loaded") or 0)
				.. cap
				.. (if reloading then "  |  RELOADING" else "  |  R RELOAD")
			label.TextColor3 = if reloading then UITheme.Colors.Warning else UITheme.Colors.TextPrimary
		end
	end

	table.insert(charConnections, character.ChildAdded:Connect(refresh))
	table.insert(charConnections, character.ChildRemoved:Connect(refresh))
	refresh()
end

player.CharacterAdded:Connect(watch)
if player.Character then
	watch(player.Character)
end

local function isNpcModel(model: Model): boolean
	local npcType = model:GetAttribute("NPCType")
	return npcType == "Mimic" or npcType == "Student" or npcType == "Creature" or npcType == "Machine"
end

local function isLivingPlayerCharacter(otherPlayer: Player): boolean
	if otherPlayer == player then
		return false
	end
	local character = otherPlayer.Character
	if not character then
		return false
	end
	if otherPlayer:GetAttribute("FNABKDowned") == true
		or otherPlayer:GetAttribute("FNABKEliminated") == true
		or character:GetAttribute("FNABKDowned") == true
		or character:GetAttribute("FNABKEliminated") == true then
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function collectAimFilters(character: Model?): ({ Instance }, { Instance })
	local worldExclude: { Instance } = {}
	local seenExclude: { [Instance]: boolean } = {}
	local livingTargets: { Instance } = {}

	local function addExclude(inst: Instance?)
		if inst and not seenExclude[inst] then
			seenExclude[inst] = true
			table.insert(worldExclude, inst)
		end
	end

	addExclude(character)
	addExclude(Workspace:FindFirstChild("FNABKBaseClaimPoints"))

	for _, otherPlayer in ipairs(Players:GetPlayers()) do
		local otherChar = otherPlayer.Character
		if otherChar then
			addExclude(otherChar)
			if isLivingPlayerCharacter(otherPlayer) then
				table.insert(livingTargets, otherChar)
			end
		end
	end

	local function scanContainer(container: Instance?)
		if not container then
			return
		end
		for _, descendant in ipairs(container:GetDescendants()) do
			if descendant:IsA("Model") and isNpcModel(descendant) then
				addExclude(descendant)
				if descendant:GetAttribute("MimicState") ~= "Defeated"
					and descendant:GetAttribute("EnemyState") ~= "Defeated" then
					table.insert(livingTargets, descendant)
				end
			end
		end
	end

	scanContainer(Workspace:FindFirstChild("FNABKGraybox"))
	scanContainer(Workspace:FindFirstChild("FNABKWaveEnemies"))
	for _, child in ipairs(Workspace:GetChildren()) do
		if child:IsA("Model") and isNpcModel(child) then
			addExclude(child)
			if child:GetAttribute("MimicState") ~= "Defeated"
				and child:GetAttribute("EnemyState") ~= "Defeated" then
				table.insert(livingTargets, child)
			end
		end
	end

	return worldExclude, livingTargets
end

local function computeFireDirection(camera: Camera, character: Model): Vector3
	local aimScreen = if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
		then camera.ViewportSize * 0.5
		else UserInputService:GetMouseLocation()
	local unitRay = camera:ViewportPointToRay(aimScreen.X, aimScreen.Y)
	local maxRange = 300

	local worldExclude, livingTargets = collectAimFilters(character)

	local worldParams = RaycastParams.new()
	worldParams.FilterType = Enum.RaycastFilterType.Exclude
	worldParams.FilterDescendantsInstances = worldExclude
	worldParams.RespectCanCollide = true
	worldParams.IgnoreWater = true
	local worldHit = Workspace:Raycast(unitRay.Origin, unitRay.Direction * maxRange, worldParams)
	local worldDist = if worldHit then worldHit.Distance else maxRange

	local hitboxHit: RaycastResult? = nil
	if #livingTargets > 0 then
		local hitboxParams = RaycastParams.new()
		hitboxParams.FilterType = Enum.RaycastFilterType.Include
		hitboxParams.FilterDescendantsInstances = livingTargets
		hitboxParams.RespectCanCollide = false
		hitboxParams.IgnoreWater = true
		hitboxHit = Workspace:Raycast(unitRay.Origin, unitRay.Direction * maxRange, hitboxParams)
	end

	local aimPoint = if hitboxHit and hitboxHit.Distance <= worldDist
		then hitboxHit.Position
		elseif worldHit then worldHit.Position
		else unitRay.Origin + unitRay.Direction * maxRange

	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local muzzleOrigin = root.Position + Vector3.new(0, 1.5, 0)
		local delta = aimPoint - muzzleOrigin
		if delta.Magnitude >= 0.5 and delta:Dot(unitRay.Direction) > 0 then
			return delta.Unit
		end
	end

	return unitRay.Direction
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local character = player.Character
	local tool = character and equipped(character)
	if not tool or not character then
		return
	end
	if input.KeyCode == Enum.KeyCode.R then
		remote:FireServer("Reload")
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		fireGeneration += 1
		local generation = fireGeneration
		repeat
			local camera = Workspace.CurrentCamera
			if camera then
				remote:FireServer("Fire", computeFireDirection(camera, character))
			end
			if tool.Name ~= "Rifle" then
				break
			end
			task.wait(0.15)
		until generation ~= fireGeneration or tool.Parent ~= player.Character
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		fireGeneration += 1
	end
end)
UserInputService.WindowFocusReleased:Connect(function()
	fireGeneration += 1
end)
