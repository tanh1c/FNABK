--!strict
-- Shared HUD theme (GDD §10.2 palette) and small UI construction helpers.
-- Client-only usage: every helper creates local presentation instances and never talks to the server.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local UITheme = {}

UITheme.Colors = {
	SurfaceDeep = Color3.fromRGB(11, 22, 34),
	Surface = Color3.fromRGB(17, 32, 48),
	SurfaceAlt = Color3.fromRGB(25, 44, 65),
	Accent = Color3.fromRGB(34, 193, 168),
	AccentGlow = Color3.fromRGB(96, 232, 208),
	UVViolet = Color3.fromRGB(165, 108, 255),
	WaterBlue = Color3.fromRGB(72, 178, 226),
	FoodGreen = Color3.fromRGB(94, 184, 118),
	TextPrimary = Color3.fromRGB(241, 245, 247),
	TextMuted = Color3.fromRGB(198, 222, 218),
	Warning = Color3.fromRGB(224, 164, 72),
	Danger = Color3.fromRGB(220, 74, 72),
}

UITheme.Font = Enum.Font.GothamBold
UITheme.PanelTransparency = 0.12

-- Reference layout size. At or above this viewport the UI is 1:1; below it the UI shrinks
-- (never under MIN_SCALE) so edge-anchored HUD blocks and centred modals do not clip.
local BASE_WIDTH = 1100
local BASE_HEIGHT = 620
local MIN_SCALE = 0.55

local function computeScale(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 1
	end
	local viewport = camera.ViewportSize
	if viewport.X <= 0 or viewport.Y <= 0 then
		return 1
	end
	return math.clamp(math.min(viewport.X / BASE_WIDTH, viewport.Y / BASE_HEIGHT), MIN_SCALE, 1)
end

-- UIScale only scales its own parent (size + descendants) and keeps the parent's Position/AnchorPoint,
-- so it is attached to each top-level GuiObject instead of the ScreenGui. That keeps the
-- edge-anchored layout (Position scale 1 / offset -12) correct at every resolution.
function UITheme.attachResponsiveScale(object: GuiObject): UIScale
	local existing = object:FindFirstChild("ResponsiveScale")
	if existing and existing:IsA("UIScale") then
		return existing
	end
	local uiScale = Instance.new("UIScale")
	uiScale.Name = "ResponsiveScale"
	uiScale.Scale = computeScale()
	uiScale.Parent = object

	local viewportConnection: RBXScriptConnection? = nil
	local function bindCamera()
		if viewportConnection then
			viewportConnection:Disconnect()
			viewportConnection = nil
		end
		local camera = Workspace.CurrentCamera
		if camera then
			viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
				uiScale.Scale = computeScale()
			end)
		end
		uiScale.Scale = computeScale()
	end
	local cameraConnection = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)
	bindCamera()
	uiScale.Destroying:Connect(function()
		cameraConnection:Disconnect()
		if viewportConnection then
			viewportConnection:Disconnect()
		end
	end)
	return uiScale
end

-- Creates (or replaces) a named ScreenGui under PlayerGui. Every direct GuiObject child that is
-- parented later automatically receives the responsive UIScale.
function UITheme.createScreenGui(name: string, displayOrder: number?): ScreenGui
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local previous = playerGui:FindFirstChild(name)
	if previous then
		previous:Destroy()
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = displayOrder or 0
	local function scaleChild(child: Instance)
		-- Full-screen overlays (e.g. damage vignette) opt out so they keep covering the viewport.
		if child:IsA("GuiObject") and child:GetAttribute("NoResponsiveScale") ~= true then
			UITheme.attachResponsiveScale(child)
		end
	end
	gui.ChildAdded:Connect(scaleChild)
	gui.Parent = playerGui
	return gui
end

local function ensureChild(parent: Instance, className: string, name: string): any
	local existing = parent:FindFirstChild(name)
	if existing then
		return existing
	end
	local created = Instance.new(className)
	created.Name = name
	created.Parent = parent
	return created
end

-- Rounded dark panel with a thin accent outline. `padding` (px) adds a UIPadding.
function UITheme.stylePanel(object: GuiObject, color: Color3?, padding: number?)
	local base = color or UITheme.Colors.Surface
	object.BackgroundColor3 = base
	object.BackgroundTransparency = UITheme.PanelTransparency
	object.BorderSizePixel = 0
	local corner = ensureChild(object, "UICorner", "PanelCorner") :: UICorner
	corner.CornerRadius = UDim.new(0, 8)
	local stroke = ensureChild(object, "UIStroke", "PanelStroke") :: UIStroke
	stroke.Color = UITheme.Colors.Accent
	stroke.Transparency = 0.55
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	if object:IsA("TextLabel") or object:IsA("TextButton") then
		local oldGradient = object:FindFirstChild("PanelGradient")
		if oldGradient then
			oldGradient:Destroy()
		end
	else
		local gradient = ensureChild(object, "UIGradient", "PanelGradient") :: UIGradient
		gradient.Rotation = 90
		gradient.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, base:Lerp(Color3.new(1, 1, 1), 0.06)),
			ColorSequenceKeypoint.new(1, base:Lerp(Color3.new(0, 0, 0), 0.14)),
		})
	end
	if padding and padding > 0 then
		local pad = ensureChild(object, "UIPadding", "PanelPadding") :: UIPadding
		pad.PaddingLeft = UDim.new(0, padding)
		pad.PaddingRight = UDim.new(0, padding)
		pad.PaddingTop = UDim.new(0, padding)
		pad.PaddingBottom = UDim.new(0, padding)
	end
end

-- Creates 4 L-shaped corner brackets inside a "CornerBrackets" folder on `frame`.
function UITheme.addCornerBrackets(frame: GuiObject, color: Color3?, length: number?): Folder
	local existing = frame:FindFirstChild("CornerBrackets")
	if existing then
		existing:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "CornerBrackets"
	folder.Parent = frame

	local bracketColor = color or UITheme.Colors.Accent
	local len = length or 9

	local specs: { { anchor: Vector2, pos: UDim2, size: UDim2 } } = {
		{ anchor = Vector2.new(0, 0), pos = UDim2.fromOffset(0, 0), size = UDim2.fromOffset(len, 2) },
		{ anchor = Vector2.new(0, 0), pos = UDim2.fromOffset(0, 0), size = UDim2.fromOffset(2, len) },
		{ anchor = Vector2.new(1, 0), pos = UDim2.fromScale(1, 0), size = UDim2.fromOffset(len, 2) },
		{ anchor = Vector2.new(1, 0), pos = UDim2.fromScale(1, 0), size = UDim2.fromOffset(2, len) },
		{ anchor = Vector2.new(0, 1), pos = UDim2.fromScale(0, 1), size = UDim2.fromOffset(len, 2) },
		{ anchor = Vector2.new(0, 1), pos = UDim2.fromScale(0, 1), size = UDim2.fromOffset(2, len) },
		{ anchor = Vector2.new(1, 1), pos = UDim2.fromScale(1, 1), size = UDim2.fromOffset(len, 2) },
		{ anchor = Vector2.new(1, 1), pos = UDim2.fromScale(1, 1), size = UDim2.fromOffset(2, len) },
	}
	for index, spec in ipairs(specs) do
		local bar = Instance.new("Frame")
		bar.Name = "Bracket_" .. tostring(index)
		bar.AnchorPoint = spec.anchor
		bar.Position = spec.pos
		bar.Size = spec.size
		bar.BackgroundColor3 = bracketColor
		bar.BorderSizePixel = 0
		bar.ZIndex = 6
		bar.Parent = folder
	end
	return folder
end

-- Updates the color of all corner brackets created by `addCornerBrackets`.
function UITheme.setBracketColor(frame: GuiObject, color: Color3)
	local folder = frame:FindFirstChild("CornerBrackets")
	if not folder then
		return
	end
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("Frame") then
			child.BackgroundColor3 = color
		end
	end
end

local function addIconPart(
	root: Frame,
	pos: UDim2,
	sz: UDim2,
	col: Color3,
	round: boolean?,
	rot: number?,
	transp: number?
): Frame
	local part = Instance.new("Frame")
	part.Position = pos
	part.Size = sz
	part.BackgroundColor3 = col
	part.BackgroundTransparency = transp or 0
	part.BorderSizePixel = 0
	part.Rotation = rot or 0
	part.ZIndex = root.ZIndex
	if round then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = part
	end
	part.Parent = root
	return part
end

-- Creates a 100% native Frame/UICorner geometric icon without external assets.
function UITheme.createIcon(parent: Instance, kind: string, size: number, color: Color3?): Frame
	local root = Instance.new("Frame")
	root.Name = "Icon_" .. kind
	root.Size = UDim2.fromOffset(size, size)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	if parent:IsA("GuiObject") then
		root.ZIndex = parent.ZIndex + 1
	else
		root.ZIndex = 3
	end
	root.Parent = parent

	local col = color or UITheme.Colors.TextPrimary
	if kind == "Medkit" then
		addIconPart(root, UDim2.fromScale(0.14, 0.38), UDim2.fromScale(0.72, 0.24), col)
		addIconPart(root, UDim2.fromScale(0.38, 0.14), UDim2.fromScale(0.24, 0.72), col)
	elseif kind == "Bolt" then
		addIconPart(root, UDim2.fromScale(0.36, 0.08), UDim2.fromScale(0.26, 0.44), col, false, 20)
		addIconPart(root, UDim2.fromScale(0.24, 0.42), UDim2.fromScale(0.52, 0.16), col)
		addIconPart(root, UDim2.fromScale(0.38, 0.48), UDim2.fromScale(0.26, 0.44), col, false, 20)
	elseif kind == "Food" then
		addIconPart(root, UDim2.fromScale(0.14, 0.28), UDim2.fromScale(0.72, 0.56), col, true)
		addIconPart(root, UDim2.fromScale(0.42, 0.10), UDim2.fromScale(0.22, 0.22), col, true, 25)
	elseif kind == "Drop" then
		addIconPart(root, UDim2.fromScale(0.20, 0.34), UDim2.fromScale(0.60, 0.56), col, true)
		addIconPart(root, UDim2.fromScale(0.31, 0.14), UDim2.fromScale(0.38, 0.38), col, false, 45)
	elseif kind == "UV" then
		addIconPart(root, UDim2.fromScale(0.30, 0.30), UDim2.fromScale(0.40, 0.40), col, true)
		addIconPart(root, UDim2.fromScale(0.45, 0.04), UDim2.fromScale(0.10, 0.20), col)
		addIconPart(root, UDim2.fromScale(0.45, 0.76), UDim2.fromScale(0.10, 0.20), col)
		addIconPart(root, UDim2.fromScale(0.04, 0.45), UDim2.fromScale(0.20, 0.10), col)
		addIconPart(root, UDim2.fromScale(0.76, 0.45), UDim2.fromScale(0.20, 0.10), col)
	elseif kind == "Radar" then
		local ring = addIconPart(root, UDim2.fromScale(0.10, 0.10), UDim2.fromScale(0.80, 0.80), col, true, 0, 1)
		local stroke = Instance.new("UIStroke")
		stroke.Color = col
		stroke.Thickness = 1.5
		stroke.Parent = ring
		addIconPart(root, UDim2.fromScale(0.40, 0.40), UDim2.fromScale(0.20, 0.20), col, true)
		addIconPart(root, UDim2.fromScale(0.46, 0.18), UDim2.fromScale(0.10, 0.34), col, false, -35)
	elseif kind == "Baton" then
		addIconPart(root, UDim2.fromScale(0.12, 0.41), UDim2.fromScale(0.76, 0.18), col, true, -40)
		addIconPart(root, UDim2.fromScale(0.16, 0.62), UDim2.fromScale(0.22, 0.16), col, false, -40)
	elseif kind == "Gun" then
		addIconPart(root, UDim2.fromScale(0.10, 0.26), UDim2.fromScale(0.78, 0.22), col)
		addIconPart(root, UDim2.fromScale(0.18, 0.44), UDim2.fromScale(0.22, 0.38), col, false, 12)
	elseif kind == "Squad" then
		addIconPart(root, UDim2.fromScale(0.22, 0.14), UDim2.fromScale(0.28, 0.28), col, true)
		addIconPart(root, UDim2.fromScale(0.10, 0.48), UDim2.fromScale(0.52, 0.36), col, true)
		addIconPart(root, UDim2.fromScale(0.56, 0.22), UDim2.fromScale(0.22, 0.22), col, true, 0, 0.25)
		addIconPart(root, UDim2.fromScale(0.50, 0.50), UDim2.fromScale(0.40, 0.32), col, true, 0, 0.25)
	elseif kind == "Sun" then
		addIconPart(root, UDim2.fromScale(0.28, 0.28), UDim2.fromScale(0.44, 0.44), col, true)
		addIconPart(root, UDim2.fromScale(0.45, 0.04), UDim2.fromScale(0.10, 0.18), col)
		addIconPart(root, UDim2.fromScale(0.45, 0.78), UDim2.fromScale(0.10, 0.18), col)
		addIconPart(root, UDim2.fromScale(0.04, 0.45), UDim2.fromScale(0.18, 0.10), col)
		addIconPart(root, UDim2.fromScale(0.78, 0.45), UDim2.fromScale(0.18, 0.10), col)
	elseif kind == "Moon" then
		addIconPart(root, UDim2.fromScale(0.16, 0.16), UDim2.fromScale(0.68, 0.68), col, true)
		addIconPart(
			root,
			UDim2.fromScale(0.38, 0.12),
			UDim2.fromScale(0.52, 0.54),
			UITheme.Colors.SurfaceDeep,
			true
		)
	end

	return root
end

-- Clickable button; `color` defaults to the accent colour.
function UITheme.styleButton(button: TextButton, color: Color3?)
	local baseColor = color or UITheme.Colors.Accent
	UITheme.stylePanel(button, baseColor)
	button.BackgroundTransparency = 0.05
	button.AutoButtonColor = true
	button.Font = UITheme.Font
	button.TextColor3 = UITheme.Colors.TextPrimary
	button.TextSize = 14
	button.TextWrapped = true
	button:SetAttribute("UIThemeBaseColor", baseColor)

	if button:GetAttribute("UIThemeHoverBound") ~= true then
		button:SetAttribute("UIThemeHoverBound", true)
		button.MouseEnter:Connect(function()
			local stored = button:GetAttribute("UIThemeBaseColor")
			local currentBase = if typeof(stored) == "Color3" then stored else baseColor
			button.BackgroundColor3 = currentBase:Lerp(Color3.new(1, 1, 1), 0.08)
			local stroke = button:FindFirstChild("PanelStroke")
			if stroke and stroke:IsA("UIStroke") then
				stroke.Transparency = 0.15
			end
		end)
		button.MouseLeave:Connect(function()
			local stored = button:GetAttribute("UIThemeBaseColor")
			local currentBase = if typeof(stored) == "Color3" then stored else baseColor
			button.BackgroundColor3 = currentBase
			local stroke = button:FindFirstChild("PanelStroke")
			if stroke and stroke:IsA("UIStroke") then
				stroke.Transparency = 0.55
			end
		end)
	end
end

-- Translucent passive status badge with muted border and 4px left accent bar.
function UITheme.stylePassiveBadge(object: GuiObject, accentColor: Color3?)
	if not object:FindFirstChild("PanelStroke") then
		UITheme.stylePanel(object, UITheme.Colors.Surface)
	end
	object.BackgroundTransparency = 0.26
	local stroke = ensureChild(object, "UIStroke", "PanelStroke") :: UIStroke
	stroke.Transparency = 0.78

	local accentBar = ensureChild(object, "Frame", "AccentBar") :: Frame
	accentBar.Size = UDim2.new(0, 4, 1, 0)
	accentBar.Position = UDim2.fromOffset(0, 0)
	accentBar.BorderSizePixel = 0
	accentBar.BackgroundColor3 = accentColor or UITheme.Colors.Accent
end

local activeModalTweens: { [GuiObject]: Tween } = {}

-- Toggles modal visibility with a fast UIScale pop when reduced-flash is off.
function UITheme.setModalVisible(frame: GuiObject, visible: boolean)
	local existingTween = activeModalTweens[frame]
	if existingTween then
		existingTween:Cancel()
		activeModalTweens[frame] = nil
	end

	local modalScale = frame:FindFirstChild("ModalScale")
	if not visible or Players.LocalPlayer:GetAttribute("FNABKReducedFlash") == true then
		if modalScale and modalScale:IsA("UIScale") then
			modalScale.Scale = 1
		end
		frame.Visible = visible
		return
	end

	local scaleObj = ensureChild(frame, "UIScale", "ModalScale") :: UIScale
	scaleObj.Scale = 0.96
	frame.Visible = true
	local tween = TweenService:Create(
		scaleObj,
		TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Scale = 1 }
	)
	activeModalTweens[frame] = tween
	tween.Completed:Connect(function()
		if activeModalTweens[frame] == tween then
			activeModalTweens[frame] = nil
		end
	end)
	tween:Play()
end

-- Text styling for a TextLabel/TextButton/TextBox: auto-fits long strings but never grows past `maxSize`.
function UITheme.styleText(label: TextLabel | TextButton, maxSize: number?, color: Color3?)
	label.Font = UITheme.Font
	label.TextColor3 = color or UITheme.Colors.TextPrimary
	label.TextScaled = true
	label.TextWrapped = true
	local constraint = ensureChild(label, "UITextSizeConstraint", "TextLimit") :: UITextSizeConstraint
	constraint.MaxTextSize = maxSize or 16
	constraint.MinTextSize = 8
end

-- Convenience: a themed HUD label already parented to `parent`.
function UITheme.createLabel(
	parent: Instance,
	name: string,
	size: UDim2,
	position: UDim2,
	anchor: Vector2,
	maxTextSize: number?
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.AnchorPoint = anchor
	label.Position = position
	label.Size = size
	UITheme.stylePanel(label, UITheme.Colors.Surface, 4)
	UITheme.styleText(label, maxTextSize)
	label.Parent = parent
	return label
end

-- Convenience: a themed button already parented to `parent`.
function UITheme.createButton(
	parent: Instance,
	name: string,
	text: string,
	size: UDim2,
	position: UDim2,
	anchor: Vector2,
	color: Color3?
): TextButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.AnchorPoint = anchor
	button.Position = position
	button.Size = size
	button.Text = text
	UITheme.styleButton(button, color)
	UITheme.styleText(button, 15, UITheme.Colors.TextPrimary)
	button.Parent = parent
	return button
end

return UITheme
