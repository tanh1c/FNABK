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

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local character = player.Character
	local tool = character and equipped(character)
	if not tool then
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
				local mouse = UserInputService:GetMouseLocation()
				remote:FireServer("Fire", camera:ViewportPointToRay(mouse.X, mouse.Y).Direction)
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
