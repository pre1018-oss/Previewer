local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local backpack = player:WaitForChild("Backpack")
local playerGui = player:WaitForChild("PlayerGui")

local BASE_DETECT_RANGE = 5
local KILL_BURST_COUNT = 3
local KILL_BURST_INTERVAL = 0.055
local KILL_HOLD_SEC = 0.35
local FLOOR_SPAWN_POS = Vector3.new(-197, 1163, -122)

local C_AT_BG = Color3.fromRGB(28, 28, 30)
local C_AT_RING_OUTER = Color3.fromRGB(255, 255, 255)
local C_AT_RING_MID = Color3.fromRGB(205, 205, 210)
local C_AT_CORE_OFF = Color3.fromRGB(235, 235, 240)
local C_AT_CORE_ON = Color3.fromRGB(255, 255, 255)

local TOGGLE_DIAMETER = 56
local MAX_VIEW_DISTANCE = 100
local NEAR_DIM_RADIUS = 15

local isDestroyed = false
local conns, charConns = {}, {}
local function track(c)
	if c then table.insert(conns, c) end
	return c
end

local char, hum, root = nil, nil, nil
local hbConn = nil
local autoAttack = false
local burstRunning = false
local lockedTool, lastToolName, swappingTool = nil, nil, false
local playerSelectEnabled = false
local selectedTargetPlayer = nil
local selectedTargetChar = nil
local motionCopyActive = false
local motionCopyConn = nil
local motionCopyTargetTracks = {}

local SPECIAL_OUTLINE_USERNAME = "oioioi_qw"
local specialOutlineHighlight = nil
local specialOutlineChar = nil
local specialGlowAttachments = {}
local nearDimHighlights = {}
local burstBorderAnimThread = nil
local specialUserOnline = false

local viewDistanceStuds = MAX_VIEW_DISTANCE
local savedCameraMaxZoom = nil
local hazardGuardedParts = {}
local hazardScanTimer = 0
local hazardImmTimer = 0
local hazardOverlap = OverlapParams.new()
hazardOverlap.MaxParts = 48
local voidFloorPart = nil
local VOID_FLOOR_Y = -115
local VOID_FLOOR_THICKNESS = 2
local VOID_FLOOR_SPAN = 4096
local iceGuardTimer = 0
local lastIceJumpTick = 0
local attackSpeedMode = "DEFAULT"
local includeFriends = false
local extraToggleState = false
local lastAttackTick = 0
local fpsAccumulator = 0

if _G.__BurstModeCleanup then
	pcall(_G.__BurstModeCleanup)
end
for _, child in ipairs(playerGui:GetChildren()) do
	if child:IsA("ScreenGui") and child.Name == "BurstOnlyGui" then
		pcall(function() child:Destroy() end)
	end
end
pcall(function()
	if type(gethui) == "function" then
		local h = gethui()
		if h then
			for _, child in ipairs(h:GetChildren()) do
				if child:IsA("ScreenGui") and child.Name == "BurstOnlyGui" then
					pcall(function() child:Destroy() end)
				end
			end
		end
	end
end)

local gui = Instance.new("ScreenGui")
gui.Name = "BurstOnlyGui"
gui.ResetOnSpawn = false
gui.DisplayOrder = 10
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Enabled = true
pcall(function() gui.IgnoreGuiInset = true end)
gui.Parent = playerGui

local function clearNearDimHighlights()
	for mdl, hl in pairs(nearDimHighlights) do
		pcall(function() if hl then hl:Destroy() end end)
		nearDimHighlights[mdl] = nil
	end
end

_G.__BurstModeCleanup = function()
	isDestroyed = true
	if hbConn then pcall(function() hbConn:Disconnect() end); hbConn = nil end
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	if voidFloorPart then pcall(function() voidFloorPart:Destroy() end); voidFloorPart = nil end
	if motionCopyConn then pcall(function() motionCopyConn:Disconnect() end); motionCopyConn = nil end
	motionCopyActive = false
	burstBorderAnimThread = nil
	if specialOutlineHighlight then pcall(function() specialOutlineHighlight:Destroy() end); specialOutlineHighlight = nil end
	specialOutlineChar = nil
	for _, inst in ipairs(specialGlowAttachments) do pcall(function() inst:Destroy() end) end
	table.clear(specialGlowAttachments)
	clearNearDimHighlights()

	pcall(function()
		if savedCameraMaxZoom then
			player.CameraMaxZoomDistance = savedCameraMaxZoom
		end
	end)
	selectedTargetPlayer = nil
	selectedTargetChar = nil
	for p in pairs(hazardGuardedParts) do
		if p and p.Parent then
			pcall(function() p.CanTouch = true; p.CanQuery = true end)
		end
		hazardGuardedParts[p] = nil
	end
	for _, c in ipairs(charConns) do pcall(function() c:Disconnect() end) end
	pcall(function() if gui and gui.Parent then gui:Destroy() end end)
end

local burstBtn = Instance.new("TextButton")
burstBtn.Name = "BurstAssistiveToggle"
burstBtn.Size = UDim2.fromOffset(TOGGLE_DIAMETER, TOGGLE_DIAMETER)
burstBtn.Position = UDim2.fromScale(0.75, 0.2)
burstBtn.BackgroundColor3 = C_AT_BG
burstBtn.BackgroundTransparency = 0.28
burstBtn.BorderSizePixel = 0
burstBtn.Text = ""
burstBtn.AutoButtonColor = false
burstBtn.Active = true
burstBtn.ZIndex = 205
burstBtn.Parent = gui
Instance.new("UICorner", burstBtn).CornerRadius = UDim.new(1, 0)

local btnStroke = Instance.new("UIStroke", burstBtn)
btnStroke.Color = C_AT_RING_OUTER
btnStroke.Transparency = 0.65
btnStroke.Thickness = 1.5
btnStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

local ringOuter = Instance.new("Frame")
ringOuter.Size = UDim2.fromOffset(38, 38)
ringOuter.AnchorPoint = Vector2.new(0.5, 0.5)
ringOuter.Position = UDim2.fromScale(0.5, 0.5)
ringOuter.BackgroundColor3 = C_AT_RING_OUTER
ringOuter.BackgroundTransparency = 0.78
ringOuter.BorderSizePixel = 0
ringOuter.Active = false
ringOuter.Parent = burstBtn
Instance.new("UICorner", ringOuter).CornerRadius = UDim.new(1, 0)

local ringMid = Instance.new("Frame")
ringMid.Size = UDim2.fromOffset(29, 29)
ringMid.AnchorPoint = Vector2.new(0.5, 0.5)
ringMid.Position = UDim2.fromScale(0.5, 0.5)
ringMid.BackgroundColor3 = C_AT_RING_MID
ringMid.BackgroundTransparency = 0.55
ringMid.BorderSizePixel = 0
ringMid.Active = false
ringMid.Parent = burstBtn
Instance.new("UICorner", ringMid).CornerRadius = UDim.new(1, 0)

local ringCore = Instance.new("Frame")
ringCore.Size = UDim2.fromOffset(20, 20)
ringCore.AnchorPoint = Vector2.new(0.5, 0.5)
ringCore.Position = UDim2.fromScale(0.5, 0.5)
ringCore.BackgroundColor3 = C_AT_CORE_OFF
ringCore.BackgroundTransparency = 0.12
ringCore.BorderSizePixel = 0
ringCore.Active = false
ringCore.Parent = burstBtn
Instance.new("UICorner", ringCore).CornerRadius = UDim.new(1, 0)

local coreVerLabel = Instance.new("TextLabel")
coreVerLabel.Name = "VersionTag"
coreVerLabel.Size = UDim2.fromScale(1, 1)
coreVerLabel.BackgroundTransparency = 1
coreVerLabel.Text = "2.1"
coreVerLabel.TextColor3 = Color3.fromRGB(28, 28, 30)
coreVerLabel.TextSize = 8
coreVerLabel.Font = Enum.Font.GothamBold
coreVerLabel.TextScaled = false
coreVerLabel.ZIndex = 208
coreVerLabel.Parent = ringCore

local MENU_BTN_WIDTH = TOGGLE_DIAMETER
local MENU_BTN_HEIGHT = 24
local MENU_PANEL_SIZE = 262
local MENU_PANEL_HEIGHT = 216

local menuBtn = Instance.new("TextButton")
menuBtn.Name = "AssistiveMenuBtn"
menuBtn.Size = UDim2.fromOffset(MENU_BTN_WIDTH, MENU_BTN_HEIGHT)
menuBtn.Position = UDim2.new(
	burstBtn.Position.X.Scale,
	burstBtn.Position.X.Offset + math.floor((TOGGLE_DIAMETER - MENU_BTN_WIDTH) * 0.5 + 0.5),
	burstBtn.Position.Y.Scale,
	burstBtn.Position.Y.Offset + TOGGLE_DIAMETER + 6
)
menuBtn.BackgroundColor3 = Color3.fromRGB(36, 36, 38)
menuBtn.BackgroundTransparency = 0.28
menuBtn.BorderSizePixel = 0
menuBtn.Text = "+"
menuBtn.TextColor3 = Color3.fromRGB(242, 242, 247)
menuBtn.Font = Enum.Font.Gotham
menuBtn.TextSize = 15
menuBtn.Active = true
menuBtn.Parent = gui
Instance.new("UICorner", menuBtn).CornerRadius = UDim.new(0, 8)

local menuDismissBackdrop = Instance.new("TextButton")
menuDismissBackdrop.Name = "AssistiveMenuBackdrop"
menuDismissBackdrop.Size = UDim2.fromScale(1, 1)
menuDismissBackdrop.Position = UDim2.fromOffset(0, 0)
menuDismissBackdrop.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
menuDismissBackdrop.BackgroundTransparency = 1
menuDismissBackdrop.BorderSizePixel = 0
menuDismissBackdrop.Text = ""
menuDismissBackdrop.AutoButtonColor = false
menuDismissBackdrop.Visible = false
menuDismissBackdrop.Active = true
menuDismissBackdrop.ZIndex = 190
menuDismissBackdrop.Parent = gui

local menuPanel = Instance.new("Frame")
menuPanel.Name = "AssistiveFullMenu"
menuPanel.Size = UDim2.fromOffset(MENU_PANEL_SIZE, MENU_PANEL_HEIGHT)
menuPanel.Position = UDim2.fromScale(0.5, 0.5)
menuPanel.AnchorPoint = Vector2.new(0.5, 0.5)
menuPanel.BackgroundColor3 = Color3.fromRGB(16, 16, 18)
menuPanel.BackgroundTransparency = 0.20
menuPanel.BorderSizePixel = 0
menuPanel.Visible = false
menuPanel.Active = true
menuPanel.ZIndex = 200
menuPanel.Parent = gui
Instance.new("UICorner", menuPanel).CornerRadius = UDim.new(0, 18)

local menuStroke = Instance.new("UIStroke", menuPanel)
menuStroke.Color = Color3.fromRGB(72, 72, 76)
menuStroke.Transparency = 0.22
menuStroke.Thickness = 2

local function getViewportBounds()
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local guiSize = gui.AbsoluteSize
	local w = (guiSize.X > 10) and guiSize.X or vp.X
	local h = (guiSize.Y > 10) and guiSize.Y or vp.Y
	return w, h
end

local function syncMenuBtnAndClamp()
	if isDestroyed or not burstBtn or not burstBtn.Parent then return end
	local vpW, vpH = getViewportBounds()
	local bPos = burstBtn.Position
	local bx = bPos.X.Scale * vpW + bPos.X.Offset
	local by = bPos.Y.Scale * vpH + bPos.Y.Offset
	local mx = math.clamp(bx + (TOGGLE_DIAMETER - MENU_BTN_WIDTH) * 0.5, 4, math.max(4, vpW - MENU_BTN_WIDTH - 4))
	local my = math.clamp(by + TOGGLE_DIAMETER + 6, 4, math.max(4, vpH - MENU_BTN_HEIGHT - 4))
	menuBtn.Position = UDim2.fromOffset(math.floor(mx + 0.5), math.floor(my + 0.5))
	if menuPanel.Visible then
		menuPanel.AnchorPoint = Vector2.new(0.5, 0.5)
		menuPanel.Position = UDim2.fromScale(0.5, 0.5)
	end
end

local function clampToggleToScreen()
	if isDestroyed or not burstBtn or not burstBtn.Parent then return end
	local vpW, vpH = getViewportBounds()
	local margin = 4
	local curX = burstBtn.Position.X.Scale * vpW + burstBtn.Position.X.Offset
	local curY = burstBtn.Position.Y.Scale * vpH + burstBtn.Position.Y.Offset
	local nextX = math.clamp(curX, margin, math.max(margin, vpW - TOGGLE_DIAMETER - margin))
	local nextY = math.clamp(curY, margin, math.max(margin, vpH - TOGGLE_DIAMETER - margin))
	if math.abs(nextX - curX) > 0.5 or math.abs(nextY - curY) > 0.5 then
		burstBtn.Position = UDim2.fromOffset(math.floor(nextX + 0.5), math.floor(nextY + 0.5))
	end
	syncMenuBtnAndClamp()
end

local function invertColor(c)
	return Color3.new(1 - c.R, 1 - c.G, 1 - c.B)
end

local function startBurstBorderAnim()
	if burstBorderAnimThread then return end
	burstBorderAnimThread = task.spawn(function()
		while not isDestroyed and autoAttack and specialUserOnline do
			local tGlow = TweenInfo.new(0.95, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			TweenService:Create(btnStroke, tGlow, {
				Color = Color3.fromRGB(255, 255, 255),
				Thickness = 4.0,
				Transparency = 0.0,
			}):Play()
			task.wait(0.95)
			if isDestroyed or not autoAttack or not specialUserOnline then break end
			local tDim = TweenInfo.new(0.95, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			TweenService:Create(btnStroke, tDim, {
				Color = Color3.fromRGB(215, 225, 255),
				Thickness = 2.0,
				Transparency = 0.35,
			}):Play()
			task.wait(0.95)
		end
		burstBorderAnimThread = nil
	end)
end

local function syncBurstOuterBorder()
	if isDestroyed or not btnStroke then return end
	local tweenInfo = TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	if autoAttack and specialUserOnline then
		startBurstBorderAnim()
	else
		burstBorderAnimThread = nil
		if attackSpeedMode == "FPS" then
			TweenService:Create(btnStroke, tweenInfo, {
				Color = Color3.fromRGB(52, 199, 89),
				Transparency = 0.12,
				Thickness = 2.5,
			}):Play()
		else
			local baseColor = autoAttack and invertColor(C_AT_RING_OUTER) or C_AT_RING_OUTER
			TweenService:Create(btnStroke, tweenInfo, {
				Color = baseColor,
				Transparency = 0.65,
				Thickness = 1.5,
			}):Play()
		end
	end
end

local function refreshBtn()
	if isDestroyed then return end
	clampToggleToScreen()
	burstBtn.Text = ""
	local tInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	if autoAttack then
		TweenService:Create(burstBtn, tInfo, { BackgroundColor3 = invertColor(C_AT_BG), BackgroundTransparency = 0.15 }):Play()
		TweenService:Create(ringOuter, tInfo, { BackgroundColor3 = invertColor(C_AT_RING_OUTER), BackgroundTransparency = 0.55 }):Play()
		TweenService:Create(ringMid, tInfo, { BackgroundColor3 = C_AT_CORE_ON, BackgroundTransparency = 0.35 }):Play()
		TweenService:Create(ringCore, tInfo, { BackgroundColor3 = C_AT_CORE_ON, BackgroundTransparency = 0.05 }):Play()
	else
		TweenService:Create(burstBtn, tInfo, { BackgroundColor3 = C_AT_BG, BackgroundTransparency = 0.28 }):Play()
		TweenService:Create(ringOuter, tInfo, { BackgroundColor3 = C_AT_RING_OUTER, BackgroundTransparency = 0.78 }):Play()
		TweenService:Create(ringMid, tInfo, { BackgroundColor3 = C_AT_RING_MID, BackgroundTransparency = 0.55 }):Play()
		TweenService:Create(ringCore, tInfo, { BackgroundColor3 = C_AT_CORE_OFF, BackgroundTransparency = 0.12 }):Play()
	end
	syncBurstOuterBorder()
end

local function createIosSwitchRow(yOffset, offText, onText, initialOn, onChanged)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -14, 0, 46)
	row.Position = UDim2.fromOffset(7, yOffset)
	row.BackgroundColor3 = Color3.fromRGB(30, 30, 33)
	row.BackgroundTransparency = 0.08
	row.BorderSizePixel = 0
	row.ZIndex = 201
	row.Parent = menuPanel
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 10)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -68, 1, 0)
	lbl.Position = UDim2.fromOffset(9, 0)
	lbl.BackgroundTransparency = 1
	lbl.RichText = true
	lbl.Text = initialOn and ("<b>" .. onText .. "</b>") or offText
	lbl.TextColor3 = initialOn and Color3.fromRGB(64, 212, 102) or Color3.fromRGB(165, 165, 174)
	lbl.Font = Enum.Font.Gotham
	lbl.TextSize = math.floor(12 * 0.8 + 0.5)
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.ZIndex = 202
	lbl.Parent = row

	local pill = Instance.new("TextButton")
	pill.Size = UDim2.fromOffset(50, 26)
	pill.Position = UDim2.new(1, -57, 0.5, -13)
	pill.BackgroundColor3 = initialOn and Color3.fromRGB(52, 199, 89) or Color3.fromRGB(115, 115, 122)
	pill.BorderSizePixel = 0
	pill.Text = ""
	pill.AutoButtonColor = false
	pill.ZIndex = 202
	pill:SetAttribute("IsSwitchPill", true)
	pill:SetAttribute("SwitchState", initialOn == true)
	pill.Parent = row
	Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(22, 22)
	knob.Position = UDim2.fromOffset(2, 2)
	knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	knob.BorderSizePixel = 0
	knob.ZIndex = 203
	knob.Parent = pill
	Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

	local state = initialOn
	local switchTweenInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	local function renderSwitch(instant)
		pill:SetAttribute("SwitchState", state == true)
		local targetColor = state and Color3.fromRGB(52, 199, 89) or Color3.fromRGB(115, 115, 122)
		local targetKnobPos = state and UDim2.fromOffset(26, 2) or UDim2.fromOffset(2, 2)
		local nextText = state and ("<b>" .. onText .. "</b>") or offText
		local targetTextColor = state and Color3.fromRGB(64, 212, 102) or Color3.fromRGB(165, 165, 174)
		lbl.Text = nextText
		if instant then
			pill.BackgroundColor3 = targetColor
			knob.Position = targetKnobPos
			lbl.TextColor3 = targetTextColor
		else
			TweenService:Create(pill, switchTweenInfo, { BackgroundColor3 = targetColor }):Play()
			TweenService:Create(knob, switchTweenInfo, { Position = targetKnobPos }):Play()
			TweenService:Create(lbl, switchTweenInfo, { TextColor3 = targetTextColor }):Play()
		end
	end
	renderSwitch(true)

	pill.MouseButton1Click:Connect(function()
		state = not state
		renderSwitch(false)
		if onChanged then onChanged(state) end
	end)
end

createIosSwitchRow(10, "Default Mode", "FPS Mode", attackSpeedMode == "FPS", function(isFps)
	attackSpeedMode = isFps and "FPS" or "DEFAULT"
	fpsAccumulator = 0
	syncBurstOuterBorder()
end)

createIosSwitchRow(60, "Exclude Friends", "Include Friends", includeFriends, function(enabled)
	includeFriends = enabled
end)

createIosSwitchRow(110, "Default Spawn", "Floor Spawn", extraToggleState, function(enabled)
	extraToggleState = enabled
end)

createIosSwitchRow(160, "Select Off", "Player Select", playerSelectEnabled, function(enabled)
	playerSelectEnabled = enabled
	if not enabled then
		if stopMotionCopy then stopMotionCopy() end
		if clearSelectedPlayerBanner then clearSelectedPlayerBanner() end
	end
end)

local function applyMaxViewDistance(dist)
	local clamped = math.clamp(math.floor((tonumber(dist) or MAX_VIEW_DISTANCE) + 0.5), 1, MAX_VIEW_DISTANCE)
	viewDistanceStuds = clamped
	pcall(function()
		if savedCameraMaxZoom == nil then
			savedCameraMaxZoom = player.CameraMaxZoomDistance
		end
		player.CameraMaxZoomDistance = math.max(savedCameraMaxZoom or 128, clamped)
	end)
end
applyMaxViewDistance(viewDistanceStuds)

local menuAnimSeq = 0
local function setMenuPanelVisibleAnimated(open)
	menuBtn.Text = open and "-" or "+"
	menuAnimSeq += 1
	local seq = menuAnimSeq
	local panelTween = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	if open then
		menuPanel.AnchorPoint = Vector2.new(0.5, 0.5)
		menuPanel.Position = UDim2.fromScale(0.5, 0.5)
		syncMenuBtnAndClamp()
		menuDismissBackdrop.Visible = true
		menuPanel.Visible = true
		menuPanel.BackgroundTransparency = 1
		menuStroke.Transparency = 1
		TweenService:Create(menuPanel, panelTween, { BackgroundTransparency = 0.20 }):Play()
		TweenService:Create(menuStroke, panelTween, { Transparency = 0.22 }):Play()
	else
		if not menuPanel.Visible then
			menuDismissBackdrop.Visible = false
			return
		end
		menuDismissBackdrop.Visible = false
		local outTween = TweenService:Create(menuPanel, panelTween, { BackgroundTransparency = 1 })
		outTween:Play()
		TweenService:Create(menuStroke, panelTween, { Transparency = 1 }):Play()
		outTween.Completed:Connect(function()
			if menuAnimSeq ~= seq or isDestroyed then return end
			menuPanel.Visible = false
		end)
	end
end

menuBtn.MouseButton1Click:Connect(function()
	setMenuPanelVisibleAnimated(not menuPanel.Visible)
end)
menuDismissBackdrop.MouseButton1Click:Connect(function()
	setMenuPanelVisibleAnimated(false)
end)

do
	local cam = Workspace.CurrentCamera
	if cam then
		track(cam:GetPropertyChangedSignal("ViewportSize"):Connect(clampToggleToScreen))
	end
end

local function getMyReferencePos()
	local myRoot = root or (player.Character and player.Character:FindFirstChild("HumanoidRootPart"))
	local myHum = hum or (player.Character and player.Character:FindFirstChildOfClass("Humanoid"))
	if myHum and myHum.SeatPart and myHum.SeatPart:IsA("BasePart") then
		return myHum.SeatPart.Position
	end
	if myRoot and myRoot:IsA("BasePart") and myRoot.Parent then
		return myRoot.Position
	end
	local myChar = char or player.Character
	local fallbackPart = myChar and (myChar:FindFirstChild("Head") or myChar:FindFirstChildWhichIsA("BasePart", true))
	return fallbackPart and fallbackPart.Position or nil
end

local function getTargetPartForPlayer(tp)
	local tChar = tp and tp.Character
	if not tChar then return nil end
	return tChar:FindFirstChild("HumanoidRootPart")
		or tChar:FindFirstChild("UpperTorso")
		or tChar:FindFirstChild("Torso")
		or tChar:FindFirstChild("Head")
		or tChar:FindFirstChildWhichIsA("BasePart", true)
end

local function findToolByName(container, targetName)
	if not container or not targetName or targetName == "" then return nil end
	local exact = container:FindFirstChild(targetName)
	if exact and exact:IsA("Tool") then return exact end
	local lower = string.lower(targetName)
	for _, item in ipairs(container:GetChildren()) do
		if item:IsA("Tool") and string.lower(item.Name) == lower then
			return item
		end
	end
	return nil
end

local function findAttackTool()
	local equipped = char and char:FindFirstChildOfClass("Tool")
	if equipped then
		lastToolName = equipped.Name
		lockedTool = equipped
		return equipped
	end
	if lockedTool and lockedTool.Parent and lockedTool:IsA("Tool") then
		lastToolName = lockedTool.Name
		return lockedTool
	end
	local bp = player:FindFirstChild("Backpack") or backpack
	if lastToolName then
		local matched = findToolByName(char, lastToolName) or findToolByName(bp, lastToolName)
		if matched then
			lockedTool = matched
			return matched
		end
	end
	local fallback = bp and bp:FindFirstChildOfClass("Tool")
	if fallback then
		lockedTool = fallback
		lastToolName = fallback.Name
		return fallback
	end
	return nil
end

local selectBanner = Instance.new("Frame")
selectBanner.Name = "PlayerSelectBanner"
selectBanner.Size = UDim2.fromOffset(224, 38)
selectBanner.AnchorPoint = Vector2.new(0.5, 0)
selectBanner.Position = UDim2.new(0.5, 0, 0, 14)
selectBanner.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
selectBanner.BackgroundTransparency = 0.14
selectBanner.BorderSizePixel = 0
selectBanner.Visible = false
selectBanner.Active = true
selectBanner.ZIndex = 220
selectBanner.Parent = gui
Instance.new("UICorner", selectBanner).CornerRadius = UDim.new(1, 0)

local selectBannerStroke = Instance.new("UIStroke", selectBanner)
selectBannerStroke.Color = Color3.fromRGB(90, 90, 98)
selectBannerStroke.Transparency = 0.35
selectBannerStroke.Thickness = 1.2

local selectBannerName = Instance.new("TextLabel")
selectBannerName.Size = UDim2.new(1, -112, 1, 0)
selectBannerName.Position = UDim2.fromOffset(14, 0)
selectBannerName.BackgroundTransparency = 1
selectBannerName.TextColor3 = Color3.fromRGB(242, 242, 247)
selectBannerName.Font = Enum.Font.GothamBold
selectBannerName.TextSize = 11
selectBannerName.TextXAlignment = Enum.TextXAlignment.Left
selectBannerName.TextTruncate = Enum.TextTruncate.AtEnd
selectBannerName.ZIndex = 221
selectBannerName.Text = ""
selectBannerName.Parent = selectBanner

local motionCopyBtn = Instance.new("TextButton")
motionCopyBtn.Name = "MotionCopyToggleBtn"
motionCopyBtn.Size = UDim2.fromOffset(66, 24)
motionCopyBtn.Position = UDim2.new(1, -96, 0.5, -12)
motionCopyBtn.BackgroundColor3 = Color3.fromRGB(58, 58, 64)
motionCopyBtn.BorderSizePixel = 0
motionCopyBtn.Text = "Copy OFF"
motionCopyBtn.TextColor3 = Color3.fromRGB(235, 235, 240)
motionCopyBtn.Font = Enum.Font.GothamBold
motionCopyBtn.TextSize = 10
motionCopyBtn.AutoButtonColor = false
motionCopyBtn.ZIndex = 222
motionCopyBtn.Parent = selectBanner
Instance.new("UICorner", motionCopyBtn).CornerRadius = UDim.new(1, 0)

local bannerCloseBtn = Instance.new("TextButton")
bannerCloseBtn.Name = "BannerCloseBtn"
bannerCloseBtn.Size = UDim2.fromOffset(22, 22)
bannerCloseBtn.Position = UDim2.new(1, -27, 0.5, -11)
bannerCloseBtn.BackgroundColor3 = Color3.fromRGB(48, 48, 52)
bannerCloseBtn.BorderSizePixel = 0
bannerCloseBtn.Text = "×"
bannerCloseBtn.TextColor3 = Color3.fromRGB(220, 220, 226)
bannerCloseBtn.Font = Enum.Font.GothamBold
bannerCloseBtn.TextSize = 13
bannerCloseBtn.AutoButtonColor = false
bannerCloseBtn.ZIndex = 222
bannerCloseBtn.Parent = selectBanner
Instance.new("UICorner", bannerCloseBtn).CornerRadius = UDim.new(1, 0)

local function refreshMotionCopyBtn()
	if motionCopyActive then
		motionCopyBtn.Text = "Copy ON"
		motionCopyBtn.BackgroundColor3 = Color3.fromRGB(52, 199, 89)
		motionCopyBtn.TextColor3 = Color3.fromRGB(16, 16, 18)
		selectBannerStroke.Color = Color3.fromRGB(52, 199, 89)
	else
		motionCopyBtn.Text = "Copy OFF"
		motionCopyBtn.BackgroundColor3 = Color3.fromRGB(58, 58, 64)
		motionCopyBtn.TextColor3 = Color3.fromRGB(235, 235, 240)
		selectBannerStroke.Color = Color3.fromRGB(90, 90, 98)
	end
end

local function stopMotionCopy()
	motionCopyActive = false
	if motionCopyConn then pcall(function() motionCopyConn:Disconnect() end); motionCopyConn = nil end
	for animId, tr in pairs(motionCopyTargetTracks) do
		pcall(function() if tr then tr:Stop(0.12); tr:Destroy() end end)
		motionCopyTargetTracks[animId] = nil
	end
	refreshMotionCopyBtn()
end

local function clearSelectedPlayerBanner()
	stopMotionCopy()
	selectedTargetPlayer = nil
	selectedTargetChar = nil
	selectBanner.Visible = false
end

local function syncMotionCopyStep()
	if not motionCopyActive or isDestroyed or not playerSelectEnabled then
		stopMotionCopy()
		return
	end
	local tChar = selectedTargetPlayer and selectedTargetPlayer.Character
	local myChar = player.Character or char
	if not tChar or not myChar then return end
	local tHum = tChar:FindFirstChildOfClass("Humanoid")
	local myHum = myChar:FindFirstChildOfClass("Humanoid")
	if not tHum or not myHum then return end
	local tAnimator = tHum:FindFirstChildOfClass("Animator")
	local myAnimator = myHum:FindFirstChildOfClass("Animator")
	if not tAnimator or not myAnimator then return end

	local activeIds = {}
	for _, tr in ipairs(tAnimator:GetPlayingAnimationTracks()) do
		local anim = tr.Animation
		local animId = anim and anim.AnimationId
		if animId and animId ~= "" then
			activeIds[animId] = tr
			local myTr = motionCopyTargetTracks[animId]
			if not myTr then
				local ok, loaded = pcall(function()
					local a = Instance.new("Animation")
					a.AnimationId = animId
					local lt = myAnimator:LoadAnimation(a)
					lt.Priority = tr.Priority
					lt:Play(0.08, tr.WeightTarget, tr.Speed)
					return lt
				end)
				if ok and loaded then motionCopyTargetTracks[animId] = loaded end
			else
				pcall(function()
					if not myTr.IsPlaying then myTr:Play(0.05, tr.WeightTarget, tr.Speed) end
					myTr:AdjustSpeed(tr.Speed)
					myTr:AdjustWeight(tr.WeightCurrent)
				end)
			end
		end
	end
	for animId, myTr in pairs(motionCopyTargetTracks) do
		if not activeIds[animId] then
			pcall(function() myTr:Stop(0.1); myTr:Destroy() end)
			motionCopyTargetTracks[animId] = nil
		end
	end
end

local function toggleMotionCopy()
	if not selectedTargetPlayer or not playerSelectEnabled then return end
	if motionCopyActive then
		stopMotionCopy()
	else
		motionCopyActive = true
		refreshMotionCopyBtn()
		syncMotionCopyStep()
		if motionCopyConn then pcall(function() motionCopyConn:Disconnect() end) end
		motionCopyConn = RunService.Heartbeat:Connect(syncMotionCopyStep)
	end
end

motionCopyBtn.MouseButton1Click:Connect(toggleMotionCopy)
bannerCloseBtn.MouseButton1Click:Connect(clearSelectedPlayerBanner)

local function showSelectedPlayerBanner(plr, tChar)
	if not playerSelectEnabled or not plr or not tChar then
		clearSelectedPlayerBanner()
		return
	end
	selectedTargetPlayer = plr
	selectedTargetChar = tChar
	selectBannerName.Text = plr.DisplayName
	refreshMotionCopyBtn()
	selectBanner.Visible = true
end

local function getPlayerFromHitInstance(inst)
	local cur = inst
	while cur and cur ~= Workspace do
		if cur:IsA("Model") then
			local plr = Players:GetPlayerFromCharacter(cur)
			if plr and plr ~= player then return plr, cur end
		end
		cur = cur.Parent
	end
	return nil, nil
end

local function pickPlayerAtScreenPos(screenPos)
	local cam = Workspace.CurrentCamera
	if not cam then return nil, nil end
	local ray = cam:ViewportPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	if player.Character then params.FilterDescendantsInstances = { player.Character } end
	local maxRayDist = math.max(800, viewDistanceStuds * 8)
	local res = Workspace:Raycast(ray.Origin, ray.Direction * maxRayDist, params)
	if res then
		local plr, tChar = getPlayerFromHitInstance(res.Instance)
		if plr and tChar then return plr, tChar end
	end
	local bestPlr, bestChar, bestPxDist = nil, nil, 58
	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player and op.Character then
			local tPart = getTargetPartForPlayer(op)
			if tPart then
				local sp, onScreen = cam:WorldToViewportPoint(tPart.Position)
				if onScreen and sp.Z > 0 and sp.Z <= maxRayDist then
					local pxDist = (Vector2.new(sp.X, sp.Y) - Vector2.new(screenPos.X, screenPos.Y)).Magnitude
					if pxDist < bestPxDist then
						bestPxDist = pxDist
						bestPlr = op
						bestChar = op.Character
					end
				end
			end
		end
	end
	return bestPlr, bestChar
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp or not playerSelectEnabled then return end
	if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
		local plr, tChar = pickPlayerAtScreenPos(inp.Position)
		if plr and tChar then
			if plr == selectedTargetPlayer then
				clearSelectedPlayerBanner()
			else
				stopMotionCopy()
				showSelectedPlayerBanner(plr, tChar)
			end
		end
	end
end))

track(Players.PlayerRemoving:Connect(function(plr)
	if plr == selectedTargetPlayer then clearSelectedPlayerBanner() end
end))

local function fireSingleAttack(activeTool)
	local myPos = getMyReferencePos()
	if not myPos or not activeTool then return false end
	local closestPart, best = nil, BASE_DETECT_RANGE
	for _, op in ipairs(Players:GetPlayers()) do
		local isFriend = false
		if not includeFriends then
			pcall(function() isFriend = player:IsFriendsWith(op.UserId) end)
		end
		if op ~= player and not isFriend and op.Character then
			local oroot = getTargetPartForPlayer(op)
			local ohum = op.Character:FindFirstChildOfClass("Humanoid")
			if oroot and (not ohum or ohum.Health > 0) then
				local d = (myPos - oroot.Position).Magnitude
				if d <= best then
					best = d
					closestPart = oroot
				end
			end
		end
	end
	if closestPart and hum and hum.Health > 0 then
		lastToolName = activeTool.Name
		lockedTool = activeTool
		pcall(function()
			local myRoot = root or (player.Character and player.Character:FindFirstChild("HumanoidRootPart"))
			if myRoot and myRoot:IsA("BasePart") then
				local lookTarget = Vector3.new(closestPart.Position.X, myRoot.Position.Y, closestPart.Position.Z)
				if (lookTarget - myRoot.Position).Magnitude > 1e-3 then
					myRoot.CFrame = CFrame.lookAt(myRoot.Position, lookTarget)
				end
			end
			swappingTool = true
			hum:UnequipTools()
			hum:EquipTool(activeTool)
			swappingTool = false
			activeTool:Activate()
		end)
		return true
	end
	return false
end

local function ensureLoop()
	if isDestroyed or hbConn then return end
	fpsAccumulator = 0
	hbConn = RunService.Heartbeat:Connect(function(dt)
		if isDestroyed or not autoAttack or burstRunning then return end
		local activeTool = findAttackTool()
		if not activeTool then return end
		lockedTool = activeTool
		if attackSpeedMode == "FPS" then
			fpsAccumulator += (dt or 0)
			while fpsAccumulator >= 2.0 do
				fpsAccumulator -= 2.0
				fireSingleAttack(activeTool)
			end
		else
			fireSingleAttack(activeTool)
			lastAttackTick = os.clock()
		end
	end)
end

local function stopLoop()
	if hbConn then pcall(function() hbConn:Disconnect() end); hbConn = nil end
end

local function setAutoAtk(on)
	if on then
		char = player.Character or char
		if char then
			hum = char:FindFirstChildOfClass("Humanoid") or hum
			root = char:FindFirstChild("HumanoidRootPart") or root
		end
		local t = findAttackTool()
		if t then lockedTool = t; lastToolName = t.Name end
		autoAttack = true
		ensureLoop()
	else
		autoAttack = false
		burstRunning = false
		stopLoop()
		swappingTool = false
	end
	refreshBtn()
end

local function triggerKillBurst()
	if isDestroyed or burstRunning then return end
	local t = findAttackTool()
	if not t then return end
	lockedTool = t
	lastToolName = t.Name
	burstRunning = true
	task.spawn(function()
		for i = 1, KILL_BURST_COUNT do
			if isDestroyed then break end
			local curTool = findAttackTool()
			if not curTool then break end
			lockedTool = curTool
			fireSingleAttack(curTool)
			if i < KILL_BURST_COUNT then task.wait(KILL_BURST_INTERVAL) end
		end
		burstRunning = false
	end)
end

do
	local MOVE_HOLD_SEC = 0.45
	local DOUBLE_TAP_WINDOW = 0.35
	local dragging, startPos, startInput, activeInput = false, UDim2.new(), Vector3.zero, nil
	local moved, dragUnlocked, tracking, holdFired = false, false, false, false
	local holdSeq, lastTapClock, lastToggleClock = 0, 0, 0

	local function toggleBurstOnce()
		local now = os.clock()
		if (now - lastToggleClock) < 0.14 then return end
		lastToggleClock = now
		setAutoAtk(not autoAttack)
	end

	track(burstBtn.InputBegan:Connect(function(inp)
		if isDestroyed or not gui.Enabled then return end
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
			tracking = true; moved = false; dragUnlocked = false; holdFired = false; activeInput = inp
			local vpW, vpH = getViewportBounds()
			startPos = UDim2.fromOffset(burstBtn.Position.X.Scale * vpW + burstBtn.Position.X.Offset, burstBtn.Position.Y.Scale * vpH + burstBtn.Position.Y.Offset)
			startInput = inp.Position; dragging = false; holdSeq += 1
			local curHoldSeq = holdSeq
			task.delay(MOVE_HOLD_SEC, function()
				if not isDestroyed and tracking and holdSeq == curHoldSeq and not moved then
					dragUnlocked = true; dragging = true
					TweenService:Create(burstBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Size = UDim2.fromOffset(TOGGLE_DIAMETER + 6, TOGGLE_DIAMETER + 6),
					}):Play()
				end
			end)
			task.delay(KILL_HOLD_SEC + MOVE_HOLD_SEC, function()
				if not isDestroyed and tracking and holdSeq == curHoldSeq and not moved and not holdFired and autoAttack then
					holdFired = true; triggerKillBurst()
				end
			end)
		end
	end))

	track(UserInputService.InputChanged:Connect(function(inp)
		if not tracking or not activeInput then return end
		if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
			local d = inp.Position - startInput
			if d.Magnitude > 6 then moved = true end
			if dragging and dragUnlocked then
				burstBtn.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
				clampToggleToScreen()
			end
		end
	end))

	local function finishBurstInput(inp)
		if not tracking then return end
		if inp and inp.UserInputType ~= Enum.UserInputType.MouseButton1 and inp.UserInputType ~= Enum.UserInputType.Touch then return end
		local didMove, didHold, wasUnlocked = moved, holdFired, dragUnlocked
		tracking = false; dragging = false; dragUnlocked = false; activeInput = nil; holdSeq += 1
		TweenService:Create(burstBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromOffset(TOGGLE_DIAMETER, TOGGLE_DIAMETER),
		}):Play()
		clampToggleToScreen()
		if didHold or wasUnlocked or didMove then return end
		local now = os.clock()
		if (now - lastTapClock) <= DOUBLE_TAP_WINDOW then lastTapClock = 0; toggleBurstOnce() else lastTapClock = now end
	end

	track(burstBtn.InputEnded:Connect(finishBurstInput))
	track(UserInputService.InputEnded:Connect(finishBurstInput))
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp then return end
	if inp.KeyCode == Enum.KeyCode.R then setAutoAtk(not autoAttack) end
end))

local function teleportToPos(pos, targetChar, targetRoot)
	local c = targetChar or char or player.Character
	local r = targetRoot or (c and c:FindFirstChild("HumanoidRootPart"))
	if not c then return end
	local targetCF = CFrame.new(pos + Vector3.new(0, 2, 0))
	for _ = 1, 8 do
		if isDestroyed then return end
		r = (r and r.Parent and r) or c:FindFirstChild("HumanoidRootPart")
		pcall(function()
			if r and r:IsA("BasePart") then
				r.AssemblyLinearVelocity = Vector3.zero; r.AssemblyAngularVelocity = Vector3.zero; r.CFrame = targetCF
			else
				c:PivotTo(targetCF)
			end
		end)
		task.wait(0.08)
		r = c:FindFirstChild("HumanoidRootPart")
		if r and (r.Position - targetCF.Position).Magnitude <= 6 then break end
	end
end

local spawnBindCount = 0
local function bindChar(c)
	if isDestroyed then return end
	spawnBindCount += 1
	local isInitialBind = (spawnBindCount == 1) and (not _G["__BurstModeSawSecondSpawn"])
	if spawnBindCount >= 2 then _G["__BurstModeSawSecondSpawn"] = true end
	for _, x in ipairs(charConns) do pcall(function() x:Disconnect() end) end
	table.clear(charConns)
	lockedTool = nil; burstRunning = false; char = c
	hum = c:WaitForChild("Humanoid", 10)
	root = c:WaitForChild("HumanoidRootPart", 10)
	if (not isInitialBind) and extraToggleState then
		task.spawn(function()
			if hum then
				local settle = os.clock() + 2
				while not isDestroyed and os.clock() < settle do
					if hum.Health > 0 and root and root.Parent then break end
					task.wait(0.05)
				end
			end
			if not isDestroyed and extraToggleState then teleportToPos(FLOOR_SPAWN_POS, c, root) end
		end)
	end
	if autoAttack then ensureLoop() end
	if c then
		table.insert(charConns, c.ChildAdded:Connect(function(ch)
			if not isDestroyed and ch:IsA("Tool") and not swappingTool then lockedTool = ch; lastToolName = ch.Name end
		end))
	end
end

local specialOutlineAnimConn = nil
local specialOutlinePhase = 0

local function stopSpecialOutlineAnim()
	if specialOutlineAnimConn then
		pcall(function() specialOutlineAnimConn:Disconnect() end)
		specialOutlineAnimConn = nil
	end
end

local function clearSpecialGlowEffects()
	for _, inst in ipairs(specialGlowAttachments) do pcall(function() inst:Destroy() end) end
	table.clear(specialGlowAttachments)
end

-- Map light scatter stays at Brightness = 10, Range = 30, Shadows = false;
-- no BillboardGui halo on other players, no outline animation on oioioi_qw,
-- and avatar Highlight fill brightness is reduced 3x (FillTransparency = 0.86 vs 0.58).
local function attachLightScatterToCharacter(tChar)
	clearSpecialGlowEffects()
	if not tChar or not tChar.Parent then return end
	local anchor = tChar:FindFirstChild("HumanoidRootPart")
		or tChar:FindFirstChild("UpperTorso")
		or tChar:FindFirstChild("Torso")
		or tChar:FindFirstChild("Head")
	if not anchor or not anchor:IsA("BasePart") then return end
	pcall(function()
		local light = Instance.new("PointLight")
		light.Name = "SpecialScatterLight"
		light.Color = Color3.fromRGB(255, 255, 255)
		light.Brightness = 10
		light.Range = 30
		light.Shadows = false
		light.Parent = anchor
		table.insert(specialGlowAttachments, light)
	end)
end

local function clearSpecialUserOutline()
	clearSpecialGlowEffects()
	if specialOutlineHighlight then pcall(function() specialOutlineHighlight:Destroy() end); specialOutlineHighlight = nil end
	specialOutlineChar = nil
	clearNearDimHighlights()
end

local function updateSpecialUserOutline()
	if isDestroyed then clearSpecialUserOutline(); return end
	-- Remove any legacy shadow/dimming highlights on other players
	clearNearDimHighlights()

	local targetPlr = nil
	local lowerTarget = string.lower(SPECIAL_OUTLINE_USERNAME)
	for _, op in ipairs(Players:GetPlayers()) do
		if string.lower(op.Name) == lowerTarget then targetPlr = op; break end
	end
	local isOnline = (targetPlr ~= nil and targetPlr.Parent ~= nil)
	if isOnline ~= specialUserOnline then
		specialUserOnline = isOnline
		syncBurstOuterBorder()
	end
	local tChar = targetPlr and targetPlr.Character
	if not tChar or not tChar.Parent then clearSpecialUserOutline(); return end
	if not specialOutlineHighlight or specialOutlineChar ~= tChar or specialOutlineHighlight.Parent ~= tChar then
		clearSpecialUserOutline()
		specialOutlineChar = tChar
		local ok, hl = pcall(function()
			local h = Instance.new("Highlight")
			h.Name = "SpecialEmissiveOutline"
			h.Adornee = tChar
			h.FillColor = Color3.fromRGB(255, 255, 255)
			-- 3x lower fill glow opacity than 0.58 (1 - 0.58 = 0.42 -> /3 = 0.14 -> FillTransparency = 0.86)
			h.FillTransparency = 0.86
			h.OutlineColor = Color3.fromRGB(255, 255, 255)
			h.OutlineTransparency = 0
			h.DepthMode = Enum.HighlightDepthMode.Occluded
			h.Parent = tChar
			return h
		end)
		if ok then specialOutlineHighlight = hl end
		attachLightScatterToCharacter(tChar)
	end
end

track(Players.PlayerRemoving:Connect(function(plr)
	if plr == selectedTargetPlayer then clearSelectedPlayerBanner() end
end))

local function fireSingleAttack(activeTool)
	local myPos = getMyReferencePos()
	if not myPos or not activeTool then return false end
	local closestPart, best = nil, BASE_DETECT_RANGE
	for _, op in ipairs(Players:GetPlayers()) do
		local isFriend = false
		if not includeFriends then
			pcall(function() isFriend = player:IsFriendsWith(op.UserId) end)
		end
		if op ~= player and not isFriend and op.Character then
			local oroot = getTargetPartForPlayer(op)
			local ohum = op.Character:FindFirstChildOfClass("Humanoid")
			if oroot and (not ohum or ohum.Health > 0) then
				local d = (myPos - oroot.Position).Magnitude
				if d <= best then
					best = d
					closestPart = oroot
				end
			end
		end
	end
	if closestPart and hum and hum.Health > 0 then
		lastToolName = activeTool.Name
		lockedTool = activeTool
		pcall(function()
			local myRoot = root or (player.Character and player.Character:FindFirstChild("HumanoidRootPart"))
			if myRoot and myRoot:IsA("BasePart") then
				local lookTarget = Vector3.new(closestPart.Position.X, myRoot.Position.Y, closestPart.Position.Z)
				if (lookTarget - myRoot.Position).Magnitude > 1e-3 then
					myRoot.CFrame = CFrame.lookAt(myRoot.Position, lookTarget)
				end
			end
			swappingTool = true
			hum:UnequipTools()
			hum:EquipTool(activeTool)
			swappingTool = false
			activeTool:Activate()
		end)
		return true
	end
	return false
end

local function ensureLoop()
	if isDestroyed or hbConn then return end
	fpsAccumulator = 0
	hbConn = RunService.Heartbeat:Connect(function(dt)
		if isDestroyed or not autoAttack or burstRunning then return end
		local activeTool = findAttackTool()
		if not activeTool then return end
		lockedTool = activeTool
		if attackSpeedMode == "FPS" then
			fpsAccumulator += (dt or 0)
			while fpsAccumulator >= 2.0 do
				fpsAccumulator -= 2.0
				fireSingleAttack(activeTool)
			end
		else
			fireSingleAttack(activeTool)
			lastAttackTick = os.clock()
		end
	end)
end

local function stopLoop()
	if hbConn then pcall(function() hbConn:Disconnect() end); hbConn = nil end
end

local function setAutoAtk(on)
	if on then
		char = player.Character or char
		if char then
			hum = char:FindFirstChildOfClass("Humanoid") or hum
			root = char:FindFirstChild("HumanoidRootPart") or root
		end
		local t = findAttackTool()
		if t then lockedTool = t; lastToolName = t.Name end
		autoAttack = true
		ensureLoop()
	else
		autoAttack = false
		burstRunning = false
		stopLoop()
		swappingTool = false
	end
	refreshBtn()
end

local function triggerKillBurst()
	if isDestroyed or burstRunning then return end
	local t = findAttackTool()
	if not t then return end
	lockedTool = t
	lastToolName = t.Name
	burstRunning = true
	task.spawn(function()
		for i = 1, KILL_BURST_COUNT do
			if isDestroyed then break end
			local curTool = findAttackTool()
			if not curTool then break end
			lockedTool = curTool
			fireSingleAttack(curTool)
			if i < KILL_BURST_COUNT then task.wait(KILL_BURST_INTERVAL) end
		end
		burstRunning = false
	end)
end

do
	local MOVE_HOLD_SEC = 0.45
	local DOUBLE_TAP_WINDOW = 0.35
	local dragging, startPos, startInput, activeInput = false, UDim2.new(), Vector3.zero, nil
	local moved, dragUnlocked, tracking, holdFired = false, false, false, false
	local holdSeq, lastTapClock, lastToggleClock = 0, 0, 0

	local function toggleBurstOnce()
		local now = os.clock()
		if (now - lastToggleClock) < 0.14 then return end
		lastToggleClock = now
		setAutoAtk(not autoAttack)
	end

	track(burstBtn.InputBegan:Connect(function(inp)
		if isDestroyed or not gui.Enabled then return end
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
			tracking = true; moved = false; dragUnlocked = false; holdFired = false; activeInput = inp
			local vpW, vpH = getViewportBounds()
			startPos = UDim2.fromOffset(burstBtn.Position.X.Scale * vpW + burstBtn.Position.X.Offset, burstBtn.Position.Y.Scale * vpH + burstBtn.Position.Y.Offset)
			startInput = inp.Position; dragging = false; holdSeq += 1
			local curHoldSeq = holdSeq
			task.delay(MOVE_HOLD_SEC, function()
				if not isDestroyed and tracking and holdSeq == curHoldSeq and not moved then
					dragUnlocked = true; dragging = true
					TweenService:Create(burstBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Size = UDim2.fromOffset(TOGGLE_DIAMETER + 6, TOGGLE_DIAMETER + 6),
					}):Play()
				end
			end)
			task.delay(KILL_HOLD_SEC + MOVE_HOLD_SEC, function()
				if not isDestroyed and tracking and holdSeq == curHoldSeq and not moved and not holdFired and autoAttack then
					holdFired = true; triggerKillBurst()
				end
			end)
		end
	end))

	track(UserInputService.InputChanged:Connect(function(inp)
		if not tracking or not activeInput then return end
		if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
			local d = inp.Position - startInput
			if d.Magnitude > 6 then moved = true end
			if dragging and dragUnlocked then
				burstBtn.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
				clampToggleToScreen()
			end
		end
	end))

	local function finishBurstInput(inp)
		if not tracking then return end
		if inp and inp.UserInputType ~= Enum.UserInputType.MouseButton1 and inp.UserInputType ~= Enum.UserInputType.Touch then return end
		local didMove, didHold, wasUnlocked = moved, holdFired, dragUnlocked
		tracking = false; dragging = false; dragUnlocked = false; activeInput = nil; holdSeq += 1
		TweenService:Create(burstBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromOffset(TOGGLE_DIAMETER, TOGGLE_DIAMETER),
		}):Play()
		clampToggleToScreen()
		if didHold or wasUnlocked or didMove then return end
		local now = os.clock()
		if (now - lastTapClock) <= DOUBLE_TAP_WINDOW then lastTapClock = 0; toggleBurstOnce() else lastTapClock = now end
	end

	track(burstBtn.InputEnded:Connect(finishBurstInput))
	track(UserInputService.InputEnded:Connect(finishBurstInput))
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp then return end
	if inp.KeyCode == Enum.KeyCode.R then setAutoAtk(not autoAttack) end
end))

local function teleportToPos(pos, targetChar, targetRoot)
	local c = targetChar or char or player.Character
	local r = targetRoot or (c and c:FindFirstChild("HumanoidRootPart"))
	if not c then return end
	local targetCF = CFrame.new(pos + Vector3.new(0, 2, 0))
	for _ = 1, 8 do
		if isDestroyed then return end
		r = (r and r.Parent and r) or c:FindFirstChild("HumanoidRootPart")
		pcall(function()
			if r and r:IsA("BasePart") then
				r.AssemblyLinearVelocity = Vector3.zero; r.AssemblyAngularVelocity = Vector3.zero; r.CFrame = targetCF
			else
				c:PivotTo(targetCF)
			end
		end)
		task.wait(0.08)
		r = c:FindFirstChild("HumanoidRootPart")
		if r and (r.Position - targetCF.Position).Magnitude <= 6 then break end
	end
end

local spawnBindCount = 0
local function bindChar(c)
	if isDestroyed then return end
	spawnBindCount += 1
	local isInitialBind = (spawnBindCount == 1) and (not _G["__BurstModeSawSecondSpawn"])
	if spawnBindCount >= 2 then _G["__BurstModeSawSecondSpawn"] = true end
	for _, x in ipairs(charConns) do pcall(function() x:Disconnect() end) end
	table.clear(charConns)
	lockedTool = nil; burstRunning = false; char = c
	hum = c:WaitForChild("Humanoid", 10)
	root = c:WaitForChild("HumanoidRootPart", 10)
	if (not isInitialBind) and extraToggleState then
		task.spawn(function()
			if hum then
				local settle = os.clock() + 2
				while not isDestroyed and os.clock() < settle do
					if hum.Health > 0 and root and root.Parent then break end
					task.wait(0.05)
				end
			end
			if not isDestroyed and extraToggleState then teleportToPos(FLOOR_SPAWN_POS, c, root) end
		end)
	end
	if autoAttack then ensureLoop() end
	if c then
		table.insert(charConns, c.ChildAdded:Connect(function(ch)
			if not isDestroyed and ch:IsA("Tool") and not swappingTool then lockedTool = ch; lastToolName = ch.Name end
		end))
	end
end

local specialOutlineAnimConn = nil
local specialOutlinePhase = 0

local function stopSpecialOutlineAnim()
	if specialOutlineAnimConn then
		pcall(function() specialOutlineAnimConn:Disconnect() end)
		specialOutlineAnimConn = nil
	end
end

local function clearSpecialGlowEffects()
	for _, inst in ipairs(specialGlowAttachments) do pcall(function() inst:Destroy() end) end
	table.clear(specialGlowAttachments)
end

local function startSpecialOutlineAnim(hl)
	if not hl then return end
	specialOutlineAnimConn = RunService.RenderStepped:Connect(function(dt)
		if isDestroyed or not hl or not hl.Parent or specialOutlineHighlight ~= hl then
					return
		end
		specialOutlinePhase += (dt or 0.016) * 1.15
		-- Soft organic breathing & subtle hue drift (no avatar fill glow)
		local wave = 0.5 + 0.5 * math.sin(specialOutlinePhase)
		local drift = 0.5 + 0.5 * math.sin(specialOutlinePhase * 0.42 + 1.2)
		local r = math.floor(215 + drift * 40)
		local g = math.floor(225 + (1 - math.abs(drift - 0.5) * 2) * 30)
		local b = math.floor(238 + (1 - drift) * 17)
		hl.FillTransparency = 1
		hl.OutlineColor = Color3.fromRGB(r, g, b)
		hl.OutlineTransparency = 0.18 + wave * 0.42
	end)
end

local function clearSpecialUserOutline()
	clearSpecialGlowEffects()
	if specialOutlineHighlight then pcall(function() specialOutlineHighlight:Destroy() end); specialOutlineHighlight = nil end
	specialOutlineChar = nil
	clearNearDimHighlights()
end

local function updateNearbyDimming(specialRootPos, specialChar)
	if not specialRootPos or not specialChar then
		clearNearDimHighlights()
		return
	end
	local activeModels = {}
	for _, op in ipairs(Players:GetPlayers()) do
		local oChar = op.Character
		if op ~= player and oChar and oChar ~= specialChar and oChar.Parent then
			local oRoot = getTargetPartForPlayer(op)
			if oRoot then
				local dist = (oRoot.Position - specialRootPos).Magnitude
				if dist <= NEAR_DIM_RADIUS then
					activeModels[oChar] = true
					local factor = math.clamp(1 - (dist / NEAR_DIM_RADIUS), 0, 1)
					local hl = nearDimHighlights[oChar]
					if not hl or not hl.Parent then
						hl = Instance.new("Highlight")
						hl.Name = "NearSpecialDimHighlight"
						hl.Adornee = oChar
						hl.DepthMode = Enum.HighlightDepthMode.Occluded
						hl.Parent = oChar
						nearDimHighlights[oChar] = hl
					end
					hl.FillColor = Color3.fromRGB(0, 0, 0)
					hl.OutlineColor = Color3.fromRGB(0, 0, 0)
					hl.FillTransparency = 0.90 - (factor * 0.65)
					hl.OutlineTransparency = 0.95 - (factor * 0.55)
				end
			end
		end
		end
	for mdl, hl in pairs(nearDimHighlights) do
		if not activeModels[mdl] then
			pcall(function() hl:Destroy() end)
			nearDimHighlights[mdl] = nil
		end
	end
end

local function updateSpecialUserOutline()
	if isDestroyed then clearSpecialUserOutline(); return end
	local targetPlr = nil
	local lowerTarget = string.lower(SPECIAL_OUTLINE_USERNAME)
	for _, op in ipairs(Players:GetPlayers()) do
		if string.lower(op.Name) == lowerTarget then targetPlr = op; break end
	end
	local isOnline = (targetPlr ~= nil and targetPlr.Parent ~= nil)
	if isOnline ~= specialUserOnline then
		specialUserOnline = isOnline
		syncBurstOuterBorder()
	end
	local tChar = targetPlr and targetPlr.Character
	if not tChar or not tChar.Parent then clearSpecialUserOutline(); return end
	if not specialOutlineHighlight or specialOutlineChar ~= tChar or specialOutlineHighlight.Parent ~= tChar then
		clearSpecialUserOutline()
		specialOutlineChar = tChar
		local ok, hl = pcall(function()
			local h = Instance.new("Highlight")
			h.Name = "SpecialEmissiveOutline"
			h.Adornee = tChar
			h.FillColor = Color3.fromRGB(255, 255, 255)
			h.FillTransparency = 1
			h.OutlineColor = Color3.fromRGB(235, 242, 255)
			h.OutlineTransparency = 0.25
			h.DepthMode = Enum.HighlightDepthMode.Occluded
			h.Parent = tChar
			return h
		end)
		if ok and hl then
			specialOutlineHighlight = hl
			startSpecialOutlineAnim(hl)
		end
	end
	local tRoot = getTargetPartForPlayer(targetPlr)
	updateNearbyDimming(tRoot and tRoot.Position or nil, tChar)
end

track(Players.PlayerRemoving:Connect(function(plr)
	if plr == selectedTargetPlayer then clearSelectedPlayerBanner() end
end))

local function fireSingleAttack(activeTool)
	local myPos = getMyReferencePos()
	if not myPos or not activeTool then return false end
	local closestPart, best = nil, BASE_DETECT_RANGE
	for _, op in ipairs(Players:GetPlayers()) do
		local isFriend = false
		if not includeFriends then
			pcall(function() isFriend = player:IsFriendsWith(op.UserId) end)
		end
		if op ~= player and not isFriend and op.Character then
			local oroot = getTargetPartForPlayer(op)
			local ohum = op.Character:FindFirstChildOfClass("Humanoid")
			if oroot and (not ohum or ohum.Health > 0) then
				local d = (myPos - oroot.Position).Magnitude
				if d <= best then
					best = d
					closestPart = oroot
				end
			end
		end
	end
	if closestPart and hum and hum.Health > 0 then
		lastToolName = activeTool.Name
		lockedTool = activeTool
		pcall(function()
			local myRoot = root or (player.Character and player.Character:FindFirstChild("HumanoidRootPart"))
			if myRoot and myRoot:IsA("BasePart") then
				local lookTarget = Vector3.new(closestPart.Position.X, myRoot.Position.Y, closestPart.Position.Z)
				if (lookTarget - myRoot.Position).Magnitude > 1e-3 then
					myRoot.CFrame = CFrame.lookAt(myRoot.Position, lookTarget)
				end
			end
			swappingTool = true
			hum:UnequipTools()
			hum:EquipTool(activeTool)
			swappingTool = false
			activeTool:Activate()
		end)
		return true
	end
	return false
end

local function ensureLoop()
	if isDestroyed or hbConn then return end
	fpsAccumulator = 0
	hbConn = RunService.Heartbeat:Connect(function(dt)
		if isDestroyed or not autoAttack or burstRunning then return end
		local activeTool = findAttackTool()
		if not activeTool then return end
		lockedTool = activeTool
		if attackSpeedMode == "FPS" then
			fpsAccumulator += (dt or 0)
			while fpsAccumulator >= 2.0 do
				fpsAccumulator -= 2.0
				fireSingleAttack(activeTool)
			end
		else
			fireSingleAttack(activeTool)
			lastAttackTick = os.clock()
		end
	end)
end

local function stopLoop()
	if hbConn then pcall(function() hbConn:Disconnect() end); hbConn = nil end
end

local function setAutoAtk(on)
	if on then
		char = player.Character or char
		if char then
			hum = char:FindFirstChildOfClass("Humanoid") or hum
			root = char:FindFirstChild("HumanoidRootPart") or root
		end
		local t = findAttackTool()
		if t then lockedTool = t; lastToolName = t.Name end
		autoAttack = true
		ensureLoop()
	else
		autoAttack = false
		burstRunning = false
		stopLoop()
		swappingTool = false
	end
	refreshBtn()
end

local function triggerKillBurst()
	if isDestroyed or burstRunning then return end
	local t = findAttackTool()
	if not t then return end
	lockedTool = t
	lastToolName = t.Name
	burstRunning = true
	task.spawn(function()
		for i = 1, KILL_BURST_COUNT do
			if isDestroyed then break end
			local curTool = findAttackTool()
			if not curTool then break end
			lockedTool = curTool
			fireSingleAttack(curTool)
			if i < KILL_BURST_COUNT then task.wait(KILL_BURST_INTERVAL) end
		end
		burstRunning = false
	end)
end

do
	local MOVE_HOLD_SEC = 0.45
	local DOUBLE_TAP_WINDOW = 0.35
	local dragging, startPos, startInput, activeInput = false, UDim2.new(), Vector3.zero, nil
	local moved, dragUnlocked, tracking, holdFired = false, false, false, false
	local holdSeq, lastTapClock, lastToggleClock = 0, 0, 0

	local function toggleBurstOnce()
		local now = os.clock()
		if (now - lastToggleClock) < 0.14 then return end
		lastToggleClock = now
		setAutoAtk(not autoAttack)
	end

	track(burstBtn.InputBegan:Connect(function(inp)
		if isDestroyed or not gui.Enabled then return end
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
			tracking = true; moved = false; dragUnlocked = false; holdFired = false; activeInput = inp
			local vpW, vpH = getViewportBounds()
			startPos = UDim2.fromOffset(burstBtn.Position.X.Scale * vpW + burstBtn.Position.X.Offset, burstBtn.Position.Y.Scale * vpH + burstBtn.Position.Y.Offset)
			startInput = inp.Position; dragging = false; holdSeq += 1
			local curHoldSeq = holdSeq
			task.delay(MOVE_HOLD_SEC, function()
				if not isDestroyed and tracking and holdSeq == curHoldSeq and not moved then
					dragUnlocked = true; dragging = true
					TweenService:Create(burstBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Size = UDim2.fromOffset(TOGGLE_DIAMETER + 6, TOGGLE_DIAMETER + 6),
					}):Play()
				end
			end)
			task.delay(KILL_HOLD_SEC + MOVE_HOLD_SEC, function()
				if not isDestroyed and tracking and holdSeq == curHoldSeq and not moved and not holdFired and autoAttack then
					holdFired = true; triggerKillBurst()
				end
			end)
		end
	end))

	track(UserInputService.InputChanged:Connect(function(inp)
		if not tracking or not activeInput then return end
		if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
			local d = inp.Position - startInput
			if d.Magnitude > 6 then moved = true end
			if dragging and dragUnlocked then
				burstBtn.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
				clampToggleToScreen()
			end
		end
	end))

	local function finishBurstInput(inp)
		if not tracking then return end
		if inp and inp.UserInputType ~= Enum.UserInputType.MouseButton1 and inp.UserInputType ~= Enum.UserInputType.Touch then return end
		local didMove, didHold, wasUnlocked = moved, holdFired, dragUnlocked
		tracking = false; dragging = false; dragUnlocked = false; activeInput = nil; holdSeq += 1
		TweenService:Create(burstBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromOffset(TOGGLE_DIAMETER, TOGGLE_DIAMETER),
		}):Play()
		clampToggleToScreen()
		if didHold or wasUnlocked or didMove then return end
		local now = os.clock()
		if (now - lastTapClock) <= DOUBLE_TAP_WINDOW then lastTapClock = 0; toggleBurstOnce() else lastTapClock = now end
	end

	track(burstBtn.InputEnded:Connect(finishBurstInput))
	track(UserInputService.InputEnded:Connect(finishBurstInput))
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp then return end
	if inp.KeyCode == Enum.KeyCode.R then setAutoAtk(not autoAttack) end
end))

local function teleportToPos(pos, targetChar, targetRoot)
	local c = targetChar or char or player.Character
	local r = targetRoot or (c and c:FindFirstChild("HumanoidRootPart"))
	if not c then return end
	local targetCF = CFrame.new(pos + Vector3.new(0, 2, 0))
	for _ = 1, 8 do
		if isDestroyed then return end
		r = (r and r.Parent and r) or c:FindFirstChild("HumanoidRootPart")
		pcall(function()
			if r and r:IsA("BasePart") then
				r.AssemblyLinearVelocity = Vector3.zero; r.AssemblyAngularVelocity = Vector3.zero; r.CFrame = targetCF
			else
				c:PivotTo(targetCF)
			end
		end)
		task.wait(0.08)
		r = c:FindFirstChild("HumanoidRootPart")
		if r and (r.Position - targetCF.Position).Magnitude <= 6 then break end
	end
end

local spawnBindCount = 0
local function bindChar(c)
	if isDestroyed then return end
	spawnBindCount += 1
	local isInitialBind = (spawnBindCount == 1) and (not _G["__BurstModeSawSecondSpawn"])
	if spawnBindCount >= 2 then _G["__BurstModeSawSecondSpawn"] = true end
	for _, x in ipairs(charConns) do pcall(function() x:Disconnect() end) end
	table.clear(charConns)
	lockedTool = nil; burstRunning = false; char = c
	hum = c:WaitForChild("Humanoid", 10)
	root = c:WaitForChild("HumanoidRootPart", 10)
	if (not isInitialBind) and extraToggleState then
		task.spawn(function()
			if hum then
				local settle = os.clock() + 2
				while not isDestroyed and os.clock() < settle do
					if hum.Health > 0 and root and root.Parent then break end
					task.wait(0.05)
				end
			end
			if not isDestroyed and extraToggleState then teleportToPos(FLOOR_SPAWN_POS, c, root) end
		end)
	end
	if autoAttack then ensureLoop() end
	if c then
		table.insert(charConns, c.ChildAdded:Connect(function(ch)
			if not isDestroyed and ch:IsA("Tool") and not swappingTool then lockedTool = ch; lastToolName = ch.Name end
		end))
	end
end

local function clearSpecialGlowEffects()
	for _, inst in ipairs(specialGlowAttachments) do pcall(function() inst:Destroy() end) end
	table.clear(specialGlowAttachments)
end

local function attachLightScatterToCharacter(tChar)
	clearSpecialGlowEffects()
	if not tChar or not tChar.Parent then return end
	local anchor = tChar:FindFirstChild("HumanoidRootPart") or tChar:FindFirstChild("UpperTorso") or tChar:FindFirstChild("Torso") or tChar:FindFirstChild("Head")
	if not anchor or not anchor:IsA("BasePart") then return end
	pcall(function()
		local light = Instance.new("PointLight")
		light.Name = "SpecialScatterLight"
		light.Color = Color3.fromRGB(255, 255, 255)
		light.Brightness = 10
		light.Range = 30
		light.Shadows = false
		light.Parent = anchor
		table.insert(specialGlowAttachments, light)

		local bb = Instance.new("BillboardGui")
		bb.Name = "SpecialLightScatterHalo"
		bb.Adornee = anchor
		bb.Size = UDim2.fromScale(10, 12)
		bb.AlwaysOnTop = false
		bb.LightInfluence = 0
		bb.Parent = anchor

		local img = Instance.new("ImageLabel")
		img.Size = UDim2.fromScale(1, 1)
		img.BackgroundTransparency = 1
		img.Image = "rbxassetid://1084960679"
		img.ImageColor3 = Color3.fromRGB(255, 255, 255)
		img.ImageTransparency = 0.30
		img.Parent = bb
		table.insert(specialGlowAttachments, bb)
	end)
end

local function clearSpecialUserOutline()
	clearSpecialGlowEffects()
	if specialOutlineHighlight then pcall(function() specialOutlineHighlight:Destroy() end); specialOutlineHighlight = nil end
	specialOutlineChar = nil
	clearNearDimHighlights()
end

local function updateNearbyDimming(specialRootPos, specialChar)
	if not specialRootPos or not specialChar then
		clearNearDimHighlights()
		return
	end
	local activeModels = {}
	for _, op in ipairs(Players:GetPlayers()) do
		local oChar = op.Character
		if op ~= player and oChar and oChar ~= specialChar and oChar.Parent then
			local oRoot = getTargetPartForPlayer(op)
			if oRoot then
				local dist = (oRoot.Position - specialRootPos).Magnitude
				if dist <= NEAR_DIM_RADIUS then
					activeModels[oChar] = true
					local factor = math.clamp(1 - (dist / NEAR_DIM_RADIUS), 0, 1)
					local hl = nearDimHighlights[oChar]
					if not hl or not hl.Parent then
						hl = Instance.new("Highlight")
						hl.Name = "NearSpecialDimHighlight"
						hl.Adornee = oChar
						hl.DepthMode = Enum.HighlightDepthMode.Occluded
						hl.Parent = oChar
						nearDimHighlights[oChar] = hl
					end
					hl.FillColor = Color3.fromRGB(0, 0, 0)
					hl.OutlineColor = Color3.fromRGB(0, 0, 0)
					hl.FillTransparency = 0.90 - (factor * 0.65)
					hl.OutlineTransparency = 0.95 - (factor * 0.55)
				end
			end
		end
	end
	for mdl, hl in pairs(nearDimHighlights) do
		if not activeModels[mdl] then
			pcall(function() hl:Destroy() end)
			nearDimHighlights[mdl] = nil
		end
	end
end

local function updateSpecialUserOutline()
	if isDestroyed then clearSpecialUserOutline(); return end
	local targetPlr = nil
	local lowerTarget = string.lower(SPECIAL_OUTLINE_USERNAME)
	for _, op in ipairs(Players:GetPlayers()) do
		if string.lower(op.Name) == lowerTarget then targetPlr = op; break end
	end
	local isOnline = (targetPlr ~= nil and targetPlr.Parent ~= nil)
	if isOnline ~= specialUserOnline then
		specialUserOnline = isOnline
		syncBurstOuterBorder()
	end
	local tChar = targetPlr and targetPlr.Character
	if not tChar or not tChar.Parent then clearSpecialUserOutline(); return end
	if not specialOutlineHighlight or specialOutlineChar ~= tChar or specialOutlineHighlight.Parent ~= tChar then
		clearSpecialUserOutline()
		specialOutlineChar = tChar
		local ok, hl = pcall(function()
			local h = Instance.new("Highlight")
			h.Name = "SpecialEmissiveOutline"
			h.Adornee = tChar
			h.FillColor = Color3.fromRGB(255, 255, 255)
			h.FillTransparency = 0.58
			h.OutlineColor = Color3.fromRGB(255, 255, 255)
			h.OutlineTransparency = 0
			h.DepthMode = Enum.HighlightDepthMode.Occluded
			h.Parent = tChar
			return h
		end)
		if ok then specialOutlineHighlight = hl end
		attachLightScatterToCharacter(tChar)
	end
	local tRoot = getTargetPartForPlayer(targetPlr)
	updateNearbyDimming(tRoot and tRoot.Position or nil, tChar)
end

track(Players.PlayerRemoving:Connect(function(plr)
	if string.lower(plr.Name) == string.lower(SPECIAL_OUTLINE_USERNAME) then clearSpecialUserOutline() end
end))

local function ensureVoidFloor()
	if isDestroyed then return nil end
	if voidFloorPart and voidFloorPart.Parent then return voidFloorPart end
	local part = Instance.new("Part")
	part.Name = "VoidSafetyFloor"
	part.Size = Vector3.new(VOID_FLOOR_SPAN, VOID_FLOOR_THICKNESS, VOID_FLOOR_SPAN)
	part.Position = Vector3.new(0, VOID_FLOOR_Y - (VOID_FLOOR_THICKNESS * 0.5), 0)
	part.Anchored = true; part.CanCollide = true; part.CanTouch = false; part.CanQuery = false; part.Transparency = 1
	part.Parent = Workspace
	voidFloorPart = part
	return part
end
ensureVoidFloor()

task.spawn(function()
	while not isDestroyed do
		if selectedTargetPlayer and (not selectedTargetPlayer.Parent or not playerSelectEnabled) then
			clearSelectedPlayerBanner()
		elseif selectedTargetPlayer and selectedTargetPlayer.Character then
			selectedTargetChar = selectedTargetPlayer.Character
		end
		updateSpecialUserOutline()
		task.wait(0.12)
	end
end)

task.spawn(function()
	local okIdled, idledEvent = pcall(function() return player.Idled end)
	if okIdled and idledEvent then
		track(idledEvent:Connect(function()
			if isDestroyed then return end
			pcall(function()
				local vu = game:GetService("VirtualUser")
				vu:CaptureController(); vu:ClickButton2(Vector2.new())
			end)
		end))
	end
	while not isDestroyed do
		task.wait(600)
		if isDestroyed then break end
		pcall(function()
			local vu = game:GetService("VirtualUser")
			vu:CaptureController(); vu:ClickButton2(Vector2.new())
		end)
	end
end)

if player.Character then bindChar(player.Character) end
track(player.CharacterAdded:Connect(bindChar))
updateSpecialUserOutline()
refreshBtn()
syncMenuBtnAndClamp()
