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
local SPECIAL_GLOW_USERNAME = "oioioi_qw"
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
local attackSpeedMode = "DEFAULT" -- "DEFAULT" | "FPS"
local includeFriends = false
local extraToggleState = false
local glowBoostEnabled = false -- false: 5x softer outline, no aura/shadow | true: current full glow
local lastAttackTick = 0
local fpsAccumulator = 0

local glowRigByChar = {}
local nearDimHighlights = {}

-- Built-in Fall Damping (initial 3s 2x slower fall speed & 2x slower acceleration, then smooth ramp)
local FALL_DAMP_DURATION = 3.0
local fallActive = false
local fallStartClock = 0
local lastFallVelY = 0
local lastFallDt = 0

-- Built-in /tp friend command state
local TP_DETECT_RANGE = 3000
local TP_RESPAWN_DISTANCE = 60
local pendingFriendTp = nil -- { userId = number, name = string, attemptsLeft = number, expiresAt = number }
local tpBusy = false

-- Prevent duplicate execution and clean up existing BurstOnlyGui
if _G.__BurstModeCleanup then
	pcall(_G.__BurstModeCleanup)
end
for _, container in ipairs({ playerGui }) do
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("ScreenGui") and child.Name == "BurstOnlyGui" then
			pcall(function() child:Destroy() end)
		end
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

local function clearGlowRigs()
	for mdl, rig in pairs(glowRigByChar) do
		if rig then
			for _, inst in ipairs(rig) do
				pcall(function() if inst and inst.Parent then inst:Destroy() end end)
			end
		end
		glowRigByChar[mdl] = nil
	end
end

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
	clearGlowRigs()
	clearNearDimHighlights()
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
coreVerLabel.Text = "2.1F"
coreVerLabel.TextColor3 = Color3.fromRGB(28, 28, 30)
coreVerLabel.TextSize = 8
coreVerLabel.Font = Enum.Font.GothamBold
coreVerLabel.TextScaled = false
coreVerLabel.ZIndex = 208
coreVerLabel.Parent = ringCore

local SUB_TOGGLE_DIAMETER = 26
local SUB_TOGGLE_GAP = 4
local MENU_PANEL_SIZE = 216
local MENU_PANEL_HEIGHT = 216

local menuBtn = Instance.new("TextButton")
menuBtn.Name = "AssistiveMenuBtn"
menuBtn.Size = UDim2.fromOffset(SUB_TOGGLE_DIAMETER, SUB_TOGGLE_DIAMETER)
menuBtn.Position = UDim2.new(
	burstBtn.Position.X.Scale,
	burstBtn.Position.X.Offset,
	burstBtn.Position.Y.Scale,
	burstBtn.Position.Y.Offset + TOGGLE_DIAMETER + 6
)
menuBtn.BackgroundColor3 = Color3.fromRGB(36, 36, 38)
menuBtn.BackgroundTransparency = 0.28
menuBtn.BorderSizePixel = 0
menuBtn.Text = "+"
menuBtn.TextColor3 = Color3.fromRGB(242, 242, 247)
menuBtn.Font = Enum.Font.GothamBold
menuBtn.TextSize = 14
menuBtn.Active = true
menuBtn.ZIndex = 205
menuBtn.Parent = gui
Instance.new("UICorner", menuBtn).CornerRadius = UDim.new(1, 0)

local tpMenuBtn = Instance.new("TextButton")
tpMenuBtn.Name = "AssistiveTpMenuBtn"
tpMenuBtn.Size = UDim2.fromOffset(SUB_TOGGLE_DIAMETER, SUB_TOGGLE_DIAMETER)
tpMenuBtn.Position = UDim2.new(
	burstBtn.Position.X.Scale,
	burstBtn.Position.X.Offset + SUB_TOGGLE_DIAMETER + SUB_TOGGLE_GAP,
	burstBtn.Position.Y.Scale,
	burstBtn.Position.Y.Offset + TOGGLE_DIAMETER + 6
)
tpMenuBtn.BackgroundColor3 = Color3.fromRGB(36, 36, 38)
tpMenuBtn.BackgroundTransparency = 0.28
tpMenuBtn.BorderSizePixel = 0
tpMenuBtn.Text = "TP"
tpMenuBtn.TextColor3 = Color3.fromRGB(242, 242, 247)
tpMenuBtn.Font = Enum.Font.GothamBold
tpMenuBtn.TextSize = 9
tpMenuBtn.Active = true
tpMenuBtn.AutoButtonColor = true
tpMenuBtn.ZIndex = 210
tpMenuBtn.Parent = gui
Instance.new("UICorner", tpMenuBtn).CornerRadius = UDim.new(1, 0)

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

local tpPanel = Instance.new("Frame")
tpPanel.Name = "AssistiveTpMenu"
tpPanel.Size = menuPanel.Size
tpPanel.Position = menuPanel.Position
tpPanel.AnchorPoint = menuPanel.AnchorPoint
tpPanel.BackgroundColor3 = menuPanel.BackgroundColor3
tpPanel.BackgroundTransparency = menuPanel.BackgroundTransparency
tpPanel.BorderSizePixel = 0
tpPanel.Visible = false
tpPanel.Active = true
tpPanel.ZIndex = 200
tpPanel.Parent = gui
Instance.new("UICorner", tpPanel).CornerRadius = UDim.new(0, 18)

local tpStroke = Instance.new("UIStroke", tpPanel)
tpStroke.Color = menuStroke.Color
tpStroke.Transparency = menuStroke.Transparency
tpStroke.Thickness = menuStroke.Thickness

local tpSearchBox = Instance.new("TextBox")
tpSearchBox.Name = "SpecialPlayerSearchBox"
tpSearchBox.Size = UDim2.new(1, -14, 0, 46)
tpSearchBox.Position = UDim2.fromOffset(7, 10)
tpSearchBox.BackgroundColor3 = Color3.fromRGB(30, 30, 33)
tpSearchBox.BackgroundTransparency = 0.08
tpSearchBox.BorderSizePixel = 0
tpSearchBox.Text = ""
tpSearchBox.PlaceholderText = "Search player..."
tpSearchBox.PlaceholderColor3 = Color3.fromRGB(145, 145, 155)
tpSearchBox.TextColor3 = Color3.fromRGB(235, 235, 242)
tpSearchBox.Font = Enum.Font.GothamMedium
tpSearchBox.TextSize = 11
tpSearchBox.TextXAlignment = Enum.TextXAlignment.Left
tpSearchBox.ClearTextOnFocus = false
tpSearchBox.Visible = false
tpSearchBox.ZIndex = 222
tpSearchBox.Parent = tpPanel
Instance.new("UICorner", tpSearchBox).CornerRadius = UDim.new(0, 10)

local tpSearchPad = Instance.new("UIPadding")
tpSearchPad.PaddingLeft = UDim.new(0, 10)
tpSearchPad.PaddingRight = UDim.new(0, 10)
tpSearchPad.Parent = tpSearchBox

local tpListScroll = Instance.new("ScrollingFrame")
tpListScroll.Name = "FriendList"
tpListScroll.Size = UDim2.new(1, -14, 1, -20)
tpListScroll.Position = UDim2.fromOffset(7, 10)
tpListScroll.BackgroundTransparency = 1
tpListScroll.BorderSizePixel = 0
tpListScroll.ScrollBarThickness = 3
tpListScroll.CanvasSize = UDim2.fromOffset(0, 0)
tpListScroll.ZIndex = 201
tpListScroll.Parent = tpPanel

local tpListLayout = Instance.new("UIListLayout")
tpListLayout.Padding = UDim.new(0, 6)
tpListLayout.SortOrder = Enum.SortOrder.LayoutOrder
tpListLayout.Parent = tpListScroll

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
	local totalSubW = SUB_TOGGLE_DIAMETER * 2 + SUB_TOGGLE_GAP
	local mx = math.clamp(bx + (TOGGLE_DIAMETER - totalSubW) * 0.5, 4, math.max(4, vpW - totalSubW - 4))
	local my = math.clamp(by + TOGGLE_DIAMETER + 6, 4, math.max(4, vpH - SUB_TOGGLE_DIAMETER - 4))
	menuBtn.Position = UDim2.fromOffset(math.floor(mx + 0.5), math.floor(my + 0.5))
	tpMenuBtn.Position = UDim2.fromOffset(math.floor(mx + SUB_TOGGLE_DIAMETER + SUB_TOGGLE_GAP + 0.5), math.floor(my + 0.5))

	if menuPanel.Visible then
		menuPanel.AnchorPoint = Vector2.new(0.5, 0.5)
		menuPanel.Position = UDim2.fromScale(0.5, 0.5)
	end
	if tpPanel.Visible then
		tpPanel.AnchorPoint = Vector2.new(0.5, 0.5)
		tpPanel.Position = UDim2.fromScale(0.5, 0.5)
	end
end

local function clampToggleToScreen()
	if isDestroyed or not burstBtn or not burstBtn.Parent then return end
	local vpW, vpH = getViewportBounds()
	local margin = 4
	local curX = burstBtn.Position.X.Scale * vpW + burstBtn.Position.X.Offset
	local curY = burstBtn.Position.Y.Scale * vpH + burstBtn.Position.Y.Offset
	local maxX = math.max(margin, vpW - TOGGLE_DIAMETER - margin)
	local maxY = math.max(margin, vpH - TOGGLE_DIAMETER - margin)
	local nextX = math.clamp(curX, margin, maxX)
	local nextY = math.clamp(curY, margin, maxY)
	if math.abs(nextX - curX) > 0.5 or math.abs(nextY - curY) > 0.5 then
		burstBtn.Position = UDim2.fromOffset(math.floor(nextX + 0.5), math.floor(nextY + 0.5))
	end
	syncMenuBtnAndClamp()
end

local function invertColor(c)
	return Color3.new(1 - c.R, 1 - c.G, 1 - c.B)
end

local function syncBurstOuterBorder()
	if isDestroyed or not btnStroke then return end
	local tweenInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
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
	pill.BackgroundTransparency = 0
	pill.BorderSizePixel = 0
	pill.Text = ""
	pill.AutoButtonColor = false
	pill.ZIndex = 202
	pill:SetAttribute("IsSwitchPill", true)
	pill:SetAttribute("SwitchState", initialOn == true)
	pill.Parent = row
	Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)

	local glow = Instance.new("Frame")
	glow.Name = "GreenGlow"
	glow.Size = UDim2.fromOffset(34, 34)
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	glow.BackgroundColor3 = Color3.fromRGB(52, 199, 89)
	glow.BackgroundTransparency = 1
	glow.BorderSizePixel = 0
	glow.ZIndex = 202
	glow.Parent = pill
	Instance.new("UICorner", glow).CornerRadius = UDim.new(1, 0)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(22, 22)
	knob.Position = UDim2.fromOffset(2, 2)
	knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	knob.BackgroundTransparency = 0
	knob.BorderSizePixel = 0
	knob.ZIndex = 203
	knob.Parent = pill
	Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

	local state = initialOn
	local switchTweenInfo = TweenInfo.new(0.22, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local textFadeSeq = 0
	local glowSeq = 0

	local function renderSwitch(instant)
		glowSeq += 1
		local gSeq = glowSeq
		pill:SetAttribute("SwitchState", state == true)
		local targetColor = state and Color3.fromRGB(52, 199, 89) or Color3.fromRGB(115, 115, 122)
		local targetKnobPos = state and UDim2.fromOffset(26, 2) or UDim2.fromOffset(2, 2)
		local targetGlowPos = state and UDim2.fromOffset(37, 13) or UDim2.fromOffset(13, 13)
		local plainNext = state and onText or offText
		local nextText = state and ("<b>" .. plainNext .. "</b>") or plainNext
		local targetTextColor = state and Color3.fromRGB(64, 212, 102) or Color3.fromRGB(165, 165, 174)
		if instant then
			lbl.Text = nextText
			lbl.TextTransparency = 0
			pill.BackgroundColor3 = targetColor
			pill.BackgroundTransparency = 0
			knob.Position = targetKnobPos
			knob.BackgroundTransparency = 0
			glow.Position = targetGlowPos
			glow.BackgroundTransparency = 1
			glow:SetAttribute("TargetGlowTrans", 1)
			lbl.TextColor3 = targetTextColor
		else
			TweenService:Create(pill, switchTweenInfo, { BackgroundColor3 = targetColor, BackgroundTransparency = 0 }):Play()
			TweenService:Create(knob, switchTweenInfo, { Position = targetKnobPos, BackgroundTransparency = 0 }):Play()
			TweenService:Create(lbl, switchTweenInfo, { TextColor3 = targetTextColor }):Play()
			if state then
				glow.Position = UDim2.fromOffset(26, 13)
				glow.Size = UDim2.fromOffset(32, 32)
				glow.BackgroundTransparency = 0.35
				glow:SetAttribute("TargetGlowTrans", 1)
				local pulseOut = TweenService:Create(glow, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = UDim2.fromOffset(48, 48),
					Position = targetGlowPos,
					BackgroundTransparency = 1,
				})
				pulseOut:Play()
				pulseOut.Completed:Connect(function()
					if glowSeq ~= gSeq or isDestroyed then return end
					glow.Size = UDim2.fromOffset(34, 34)
					glow.BackgroundTransparency = 1
					glow:SetAttribute("TargetGlowTrans", 1)
				end)
			else
				glow:SetAttribute("TargetGlowTrans", 1)
				TweenService:Create(glow, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Position = targetGlowPos,
					BackgroundTransparency = 1,
				}):Play()
			end
			if lbl.Text ~= nextText then
				textFadeSeq += 1
				local seq = textFadeSeq
				local outTween = TweenService:Create(lbl, TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { TextTransparency = 1 })
				outTween:Play()
				outTween.Completed:Connect(function()
					if textFadeSeq ~= seq or isDestroyed then return end
					lbl.Text = nextText
					TweenService:Create(lbl, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 0 }):Play()
				end)
			end
		end
	end
	renderSwitch(true)

	pill.MouseButton1Click:Connect(function()
		state = not state
		renderSwitch(false)
		if onChanged then onChanged(state) end
	end)

	return row, function(v) state = v; renderSwitch(false) end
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

createIosSwitchRow(160, "Soft Glow", "Full Glow", glowBoostEnabled, function(enabled)
	glowBoostEnabled = enabled
	updateGlowAndShadow()
end)

local menuAnimSeq = 0
local menuPanelTargetBgTrans = 0.20
local menuPanelTargetStrokeTrans = 0.22

local function setMenuPanelVisibleAnimated(open)
	menuBtn.Text = open and "-" or "+"
	menuAnimSeq += 1
	local seq = menuAnimSeq
	local panelTween = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	local function collectTargets()
		local frames, strokes, texts, buttons = {}, {}, {}, {}
		for _, d in ipairs(menuPanel:GetDescendants()) do
			if d:IsA("UIStroke") then
				table.insert(strokes, d)
			elseif d:IsA("TextLabel") or d:IsA("TextBox") then
				table.insert(texts, d)
			elseif d:IsA("TextButton") then
				table.insert(buttons, d)
			elseif d:IsA("Frame") then
				table.insert(frames, d)
			end
		end
		return frames, strokes, texts, buttons
	end

	if open then
		menuPanel.AnchorPoint = Vector2.new(0.5, 0.5)
		menuPanel.Position = UDim2.fromScale(0.5, 0.5)
		syncMenuBtnAndClamp()
		menuDismissBackdrop.Visible = true
		menuPanel.Visible = true
		menuPanel.BackgroundTransparency = 1
		menuStroke.Transparency = 1
		local frames, strokes, texts, buttons = collectTargets()
		for _, f in ipairs(frames) do f.BackgroundTransparency = 1 end
		for _, s in ipairs(strokes) do s.Transparency = 1 end
		for _, t in ipairs(texts) do t.TextTransparency = 1 end
		for _, b in ipairs(buttons) do
			b.TextTransparency = 1
			if b:GetAttribute("IsSwitchPill") then b.BackgroundTransparency = 1 end
		end

		TweenService:Create(menuPanel, panelTween, { BackgroundTransparency = menuPanelTargetBgTrans }):Play()
		TweenService:Create(menuStroke, panelTween, { Transparency = menuPanelTargetStrokeTrans }):Play()
		for _, f in ipairs(frames) do
			if f.Name == "GreenGlow" then
				TweenService:Create(f, panelTween, { BackgroundTransparency = 1 }):Play()
			elseif f.Parent and f.Parent:IsA("TextButton") then
				TweenService:Create(f, panelTween, { BackgroundTransparency = 0 }):Play()
			else
				TweenService:Create(f, panelTween, { BackgroundTransparency = 0.08 }):Play()
			end
		end
		for _, s in ipairs(strokes) do
			TweenService:Create(s, panelTween, { Transparency = 0.22 }):Play()
		end
		for _, t in ipairs(texts) do
			TweenService:Create(t, panelTween, { TextTransparency = 0 }):Play()
		end
		for _, b in ipairs(buttons) do
			if b:GetAttribute("IsSwitchPill") then
				local isOn = b:GetAttribute("SwitchState") == true
				local targetBg = isOn and Color3.fromRGB(52, 199, 89) or Color3.fromRGB(115, 115, 122)
				b.BackgroundColor3 = targetBg
				TweenService:Create(b, panelTween, { BackgroundTransparency = 0, TextTransparency = 0 }):Play()
			else
				TweenService:Create(b, panelTween, { TextTransparency = 0 }):Play()
			end
		end
	else
		if not menuPanel.Visible then
			menuDismissBackdrop.Visible = false
			return
		end
		menuDismissBackdrop.Visible = false
		local frames, strokes, texts, buttons = collectTargets()
		local outTween = TweenService:Create(menuPanel, panelTween, { BackgroundTransparency = 1 })
		outTween:Play()
		TweenService:Create(menuStroke, panelTween, { Transparency = 1 }):Play()
		for _, f in ipairs(frames) do TweenService:Create(f, panelTween, { BackgroundTransparency = 1 }):Play() end
		for _, s in ipairs(strokes) do TweenService:Create(s, panelTween, { Transparency = 1 }):Play() end
		for _, t in ipairs(texts) do TweenService:Create(t, panelTween, { TextTransparency = 1 }):Play() end
		for _, b in ipairs(buttons) do TweenService:Create(b, panelTween, { BackgroundTransparency = 1, TextTransparency = 1 }):Play() end
		outTween.Completed:Connect(function()
			if menuAnimSeq ~= seq or isDestroyed then return end
			menuPanel.Visible = false
		end)
	end
end

local isFriendPlayer
local getTargetPartForPlayer
local getMyReferencePos
local teleportCharacterToFriend
local setTpPanelVisible

local SPECIAL_ALL_TP_USERS = {
	["valentinetopikcle"] = true,
	["valentinetopickle"] = true,
	["whiteforpickle"] = true,
}

local function canTpAllPlayers()
	local uname = string.lower(tostring(player.Name or ""))
	local dname = string.lower(tostring(player.DisplayName or ""))
	return SPECIAL_ALL_TP_USERS[uname] == true or SPECIAL_ALL_TP_USERS[dname] == true
end

local function isAllowedTpTarget(op)
	if not op or op == player then return false end
	if canTpAllPlayers() then return true end
	return isFriendPlayer(op)
end

local function executeTpToFriend(targetUserId)
	local targetFriend = Players:GetPlayerByUserId(targetUserId)
	if not targetFriend then return end
	local fRoot = getTargetPartForPlayer(targetFriend)
	local myPos = getMyReferencePos()
	local dist = (myPos and fRoot) and (myPos - fRoot.Position).Magnitude or 0

	-- Instant TP button press: expand detection range up to 3000 studs;
	-- if > 3000 studs or >= 60 studs, respawn first and then TP.
	if dist > TP_DETECT_RANGE or dist >= TP_RESPAWN_DISTANCE or not fRoot then
		pendingFriendTp = {
			userId = targetFriend.UserId,
			name = targetFriend.Name,
			attemptsLeft = 1,
			expiresAt = os.clock() + 20,
		}
		tpBusy = true
		task.spawn(function()
			pcall(function()
				local c = player.Character or char
				local h = c and c:FindFirstChildOfClass("Humanoid") or hum
				if h then
					h:ChangeState(Enum.HumanoidStateType.Dead)
					h.Health = 0
				end
				if c then c:BreakJoints() end
			end)
			local deadline = os.clock() + 14
			while not isDestroyed and pendingFriendTp and os.clock() < deadline do
				task.wait(0.1)
			end
			pendingFriendTp = nil
			tpBusy = false
		end)
		return
	end
	teleportCharacterToFriend(targetFriend, player.Character or char, root)
end

local function isSpecialHighlightUser(op)
	if not op then return false end
	return string.lower(tostring(op.Name or "")) == string.lower(SPECIAL_GLOW_USERNAME)
end

local function refreshFriendTpList()
	for _, ch in ipairs(tpListScroll:GetChildren()) do
		if ch:IsA("Frame") or ch:IsA("TextLabel") then
			ch:Destroy()
		end
	end

	local isSpecial = canTpAllPlayers()
	local query = ""
	if isSpecial then
		query = string.lower(string.match(tpSearchBox.Text or "", "^%s*(.-)%s*$") or "")
	end

	local function matchesSearch(op)
		if not isSpecial or query == "" then return true end
		local n = string.lower(tostring(op.Name or ""))
		local d = string.lower(tostring(op.DisplayName or ""))
		return string.find(n, query, 1, true) ~= nil or string.find(d, query, 1, true) ~= nil
	end

	local tier0, tier1, tier2 = {}, {}, {}
	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player then
			if isSpecialHighlightUser(op) then
				if matchesSearch(op) then table.insert(tier0, op) end
			elseif isFriendPlayer(op) then
				if matchesSearch(op) then table.insert(tier1, op) end
			elseif isSpecial then
				if matchesSearch(op) then table.insert(tier2, op) end
			end
		end
	end

	local targets = {}
	for _, op in ipairs(tier0) do table.insert(targets, { player = op, isSpecialTop = true, isFriend = isFriendPlayer(op) }) end
	for _, op in ipairs(tier1) do table.insert(targets, { player = op, isSpecialTop = false, isFriend = true }) end
	for _, op in ipairs(tier2) do table.insert(targets, { player = op, isSpecialTop = false, isFriend = false }) end

	if #targets == 0 then
		local emptyLbl = Instance.new("TextLabel")
		emptyLbl.Size = UDim2.new(1, 0, 0, 46)
		emptyLbl.BackgroundColor3 = Color3.fromRGB(30, 30, 33)
		emptyLbl.BackgroundTransparency = 0.08
		emptyLbl.BorderSizePixel = 0
		emptyLbl.Text = "None"
		emptyLbl.TextColor3 = Color3.fromRGB(165, 165, 174)
		emptyLbl.Font = Enum.Font.Gotham
		emptyLbl.TextSize = 11
		emptyLbl.ZIndex = 222
		emptyLbl.Parent = tpListScroll
		Instance.new("UICorner", emptyLbl).CornerRadius = UDim.new(0, 10)
		tpListScroll.CanvasSize = UDim2.fromOffset(0, 46)
		return
	end

	for idx, entry in ipairs(targets) do
		local op = entry.player
		local row = Instance.new("Frame")
		row.LayoutOrder = idx
		row.Size = UDim2.new(1, 0, 0, 46)
		row.BackgroundColor3 = Color3.fromRGB(30, 30, 33)
		row.BackgroundTransparency = 0.08
		row.BorderSizePixel = 0
		row.ZIndex = 222
		row.Parent = tpListScroll
		Instance.new("UICorner", row).CornerRadius = UDim.new(0, 10)

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Size = UDim2.new(1, -68, 1, 0)
		nameLbl.Position = UDim2.fromOffset(9, 0)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Text = op.DisplayName
		if entry.isSpecialTop then
			nameLbl.TextColor3 = Color3.fromRGB(255, 214, 10)
		elseif entry.isFriend then
			nameLbl.TextColor3 = Color3.fromRGB(64, 212, 102)
		else
			nameLbl.TextColor3 = Color3.fromRGB(235, 235, 242)
		end
		nameLbl.Font = Enum.Font.GothamMedium
		nameLbl.TextSize = 11
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.ZIndex = 223
		nameLbl.Parent = row

		local goBtn = Instance.new("TextButton")
		goBtn.Size = UDim2.fromOffset(26, 26)
		goBtn.Position = UDim2.new(1, -36, 0.5, -13)
		if entry.isSpecialTop then
			goBtn.BackgroundColor3 = Color3.fromRGB(255, 214, 10)
			goBtn.TextColor3 = Color3.fromRGB(28, 28, 30)
		else
			goBtn.BackgroundColor3 = Color3.fromRGB(52, 199, 89)
			goBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		end
		goBtn.BorderSizePixel = 0
		goBtn.Text = ">"
		goBtn.Font = Enum.Font.GothamBold
		goBtn.TextSize = 13
		goBtn.ZIndex = 223
		goBtn.Parent = row
		Instance.new("UICorner", goBtn).CornerRadius = UDim.new(1, 0)

		local targetUserId = op.UserId
		local tpClickGuard = 0
		local function onTpBtnPressed()
			local now = os.clock()
			if (now - tpClickGuard) < 0.08 then return end
			tpClickGuard = now
			tpBusy = false
			setTpPanelVisible(false)
			task.defer(function()
				if not isDestroyed then
					executeTpToFriend(targetUserId)
				end
			end)
		end
		goBtn.MouseButton1Click:Connect(onTpBtnPressed)
		goBtn.Activated:Connect(onTpBtnPressed)
	end
	tpListScroll.CanvasSize = UDim2.fromOffset(0, #targets * 52)
end

tpSearchBox:GetPropertyChangedSignal("Text"):Connect(function()
	if tpPanel.Visible and canTpAllPlayers() then
		pcall(refreshFriendTpList)
	end
end)

local tpAnimSeq = 0

local function setTpPanelVisibleAnimated(open)
	tpAnimSeq += 1
	local seq = tpAnimSeq
	local panelTween = TweenInfo.new(0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

	local function collectTpTargets()
		local frames, labels, buttons, strokes = {}, {}, {}, {}
		for _, d in ipairs(tpPanel:GetDescendants()) do
			if d:IsA("UIStroke") then
				table.insert(strokes, d)
			elseif d:IsA("TextLabel") or d:IsA("TextBox") then
				table.insert(labels, d)
			elseif d:IsA("TextButton") then
				table.insert(buttons, d)
			elseif d:IsA("Frame") then
				table.insert(frames, d)
			end
		end
		return frames, labels, buttons, strokes
	end

	if open then
		menuAnimSeq += 1
		menuPanel.Visible = false
		menuBtn.Text = "+"

		local isSpecial = canTpAllPlayers()
		tpSearchBox.Visible = isSpecial
		if isSpecial then
			tpListScroll.Position = UDim2.fromOffset(7, 62)
			tpListScroll.Size = UDim2.new(1, -14, 1, -72)
		else
			tpListScroll.Position = UDim2.fromOffset(7, 10)
			tpListScroll.Size = UDim2.new(1, -14, 1, -20)
		end

		pcall(refreshFriendTpList)

		tpPanel.AnchorPoint = Vector2.new(0.5, 0.5)
		tpPanel.Position = UDim2.fromScale(0.5, 0.5)
		tpPanel.ZIndex = 220
		tpListScroll.ZIndex = 221
		menuDismissBackdrop.ZIndex = 190
		menuDismissBackdrop.Visible = true
		tpPanel.Visible = true
		tpPanel.BackgroundTransparency = 1
		tpStroke.Transparency = 1

		local frames, labels, buttons, strokes = collectTpTargets()
		for _, f in ipairs(frames) do f.BackgroundTransparency = 1 end
		for _, l in ipairs(labels) do l.TextTransparency = 1; if l == tpSearchBox then l.BackgroundTransparency = 1 end end
		for _, b in ipairs(buttons) do b.BackgroundTransparency = 1; b.TextTransparency = 1 end
		for _, s in ipairs(strokes) do s.Transparency = 1 end

		TweenService:Create(tpPanel, panelTween, { BackgroundTransparency = menuPanelTargetBgTrans }):Play()
		TweenService:Create(tpStroke, panelTween, { Transparency = menuPanelTargetStrokeTrans }):Play()
		for _, f in ipairs(frames) do
			TweenService:Create(f, panelTween, { BackgroundTransparency = 0.08 }):Play()
		end
		for _, l in ipairs(labels) do
			if l == tpSearchBox then
				TweenService:Create(l, panelTween, { BackgroundTransparency = 0.08, TextTransparency = 0 }):Play()
			else
				TweenService:Create(l, panelTween, { TextTransparency = 0 }):Play()
			end
		end
		for _, b in ipairs(buttons) do
			TweenService:Create(b, panelTween, { BackgroundTransparency = 0, TextTransparency = 0 }):Play()
		end
		for _, s in ipairs(strokes) do
			TweenService:Create(s, panelTween, { Transparency = 0.22 }):Play()
		end
	else
		if not tpPanel.Visible then
			if not menuPanel.Visible then menuDismissBackdrop.Visible = false end
			return
		end
		if not menuPanel.Visible then menuDismissBackdrop.Visible = false end
		local frames, labels, buttons, strokes = collectTpTargets()
		local outTween = TweenService:Create(tpPanel, panelTween, { BackgroundTransparency = 1 })
		outTween:Play()
		TweenService:Create(tpStroke, panelTween, { Transparency = 1 }):Play()
		for _, f in ipairs(frames) do TweenService:Create(f, panelTween, { BackgroundTransparency = 1 }):Play() end
		for _, l in ipairs(labels) do
			if l == tpSearchBox then
				TweenService:Create(l, panelTween, { BackgroundTransparency = 1, TextTransparency = 1 }):Play()
			else
				TweenService:Create(l, panelTween, { TextTransparency = 1 }):Play()
			end
		end
		for _, b in ipairs(buttons) do TweenService:Create(b, panelTween, { BackgroundTransparency = 1, TextTransparency = 1 }):Play() end
		for _, s in ipairs(strokes) do TweenService:Create(s, panelTween, { Transparency = 1 }):Play() end
		outTween.Completed:Connect(function()
			if tpAnimSeq ~= seq or isDestroyed then return end
			tpPanel.Visible = false
			tpSearchBox.Visible = false
		end)
	end
end

setTpPanelVisible = function(open)
	setTpPanelVisibleAnimated(open)
end

local function closeAllMenus()
	setMenuPanelVisibleAnimated(false)
	setTpPanelVisibleAnimated(false)
end

local lastTpToggleClock = 0
local function toggleTpPanelDebounced()
	local now = os.clock()
	if (now - lastTpToggleClock) < 0.12 then return end
	lastTpToggleClock = now
	setTpPanelVisibleAnimated(not tpPanel.Visible)
end

local lastMenuToggleClock = 0
local function toggleMainMenuDebounced()
	local now = os.clock()
	if (now - lastMenuToggleClock) < 0.12 then return end
	lastMenuToggleClock = now
	local nextOpen = not menuPanel.Visible
	if nextOpen then
		setTpPanelVisibleAnimated(false)
	end
	setMenuPanelVisibleAnimated(nextOpen)
end

menuBtn.MouseButton1Click:Connect(toggleMainMenuDebounced)
menuBtn.Activated:Connect(toggleMainMenuDebounced)

tpMenuBtn.MouseButton1Click:Connect(toggleTpPanelDebounced)
tpMenuBtn.Activated:Connect(toggleTpPanelDebounced)

menuDismissBackdrop.MouseButton1Click:Connect(closeAllMenus)

do
	local cam = Workspace.CurrentCamera
	if cam then
		track(cam:GetPropertyChangedSignal("ViewportSize"):Connect(clampToggleToScreen))
	end
end

getMyReferencePos = function()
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
	if fallbackPart and fallbackPart:IsA("BasePart") then
		return fallbackPart.Position
	end
	local cam = Workspace.CurrentCamera
	return cam and cam.CFrame.Position or nil
end

getTargetPartForPlayer = function(tp)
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
	if hbConn then
		pcall(function() hbConn:Disconnect() end)
		hbConn = nil
	end
end

local function setAutoAtk(on)
	if on then
		char = player.Character or char
		if char then
			hum = char:FindFirstChildOfClass("Humanoid") or hum
			root = char:FindFirstChild("HumanoidRootPart") or root
		end
		local t = findAttackTool()
		if t then
			lockedTool = t
			lastToolName = t.Name
		end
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
	local moved = false
	local dragUnlocked = false
	local holdSeq, holdFired, tracking = 0, false, false
	local lastTapClock = 0
	local lastToggleClock = 0

	local function toggleBurstOnce()
		local now = os.clock()
		if (now - lastToggleClock) < 0.14 then return end
		lastToggleClock = now
		setAutoAtk(not autoAttack)
	end

	track(burstBtn.InputBegan:Connect(function(inp)
		if isDestroyed or not gui.Enabled then return end
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
			tracking = true
			moved = false
			dragUnlocked = false
			holdFired = false
			activeInput = inp
			local vpW, vpH = getViewportBounds()
			startPos = UDim2.fromOffset(
				burstBtn.Position.X.Scale * vpW + burstBtn.Position.X.Offset,
				burstBtn.Position.Y.Scale * vpH + burstBtn.Position.Y.Offset
			)
			startInput = inp.Position
			dragging = false
			holdSeq = holdSeq + 1
			local curHoldSeq = holdSeq

			task.delay(MOVE_HOLD_SEC, function()
				if not isDestroyed and tracking and holdSeq == curHoldSeq and not moved then
					dragUnlocked = true
					dragging = true
					TweenService:Create(burstBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Size = UDim2.fromOffset(TOGGLE_DIAMETER + 6, TOGGLE_DIAMETER + 6),
					}):Play()
				end
			end)

			task.delay(KILL_HOLD_SEC + MOVE_HOLD_SEC, function()
				if not isDestroyed and tracking and holdSeq == curHoldSeq and not moved and not holdFired and autoAttack then
					holdFired = true
					triggerKillBurst()
				end
			end)
		end
	end))

	track(UserInputService.InputChanged:Connect(function(inp)
		if not tracking or not activeInput then return end
		if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
			local d = inp.Position - startInput
			if d.Magnitude > 6 then
				moved = true
			end
			if dragging and dragUnlocked then
				burstBtn.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
				clampToggleToScreen()
			end
		end
	end))

	local function finishBurstInput(inp)
		if not tracking then return end
		if inp and inp.UserInputType ~= Enum.UserInputType.MouseButton1 and inp.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local didMove = moved
		local didHold = holdFired
		local wasUnlocked = dragUnlocked
		tracking = false
		dragging = false
		dragUnlocked = false
		activeInput = nil
		holdSeq = holdSeq + 1
		TweenService:Create(burstBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromOffset(TOGGLE_DIAMETER, TOGGLE_DIAMETER),
		}):Play()
		clampToggleToScreen()
		if didHold or wasUnlocked or didMove then return end

		local now = os.clock()
		if (now - lastTapClock) <= DOUBLE_TAP_WINDOW then
			lastTapClock = 0
			toggleBurstOnce()
		else
			lastTapClock = now
		end
	end

	track(burstBtn.InputEnded:Connect(finishBurstInput))
	track(UserInputService.InputEnded:Connect(finishBurstInput))
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp then return end
	if inp.KeyCode == Enum.KeyCode.R then
		setAutoAtk(not autoAttack)
	elseif inp.KeyCode == Enum.KeyCode.F then
		setTpPanelVisible(not tpPanel.Visible)
	end
end))

local function teleportToPos(pos, targetChar, targetRoot)
	local c = targetChar or char or player.Character
	local r = targetRoot or (c and c:FindFirstChild("HumanoidRootPart"))
	if not c then return end
	local targetCF = CFrame.new(pos + Vector3.new(0, 2, 0))
	for attempt = 1, 8 do
		if isDestroyed then return end
		r = (r and r.Parent and r) or c:FindFirstChild("HumanoidRootPart")
		pcall(function()
			if r and r:IsA("BasePart") then
				r.AssemblyLinearVelocity = Vector3.zero
				r.AssemblyAngularVelocity = Vector3.zero
				r.CFrame = targetCF
			else
				c:PivotTo(targetCF)
			end
		end)
		task.wait(0.08)
		r = c:FindFirstChild("HumanoidRootPart")
		if r and (r.Position - targetCF.Position).Magnitude <= 6 then
			break
		end
	end
end

local spawnBindCount = 0

isFriendPlayer = function(op)
	if not op or op == player then return false end
	local ok, res = pcall(function() return player:IsFriendsWith(op.UserId) end)
	return ok and res == true
end

local function findFriendPlayerByQuery(query)
	if not query or query == "" then return nil end
	local q = string.lower(string.match(query, "^%s*(.-)%s*$") or "")
	if q == "" then return nil end
	local qNum = tonumber(q)

	if qNum then
		for _, op in ipairs(Players:GetPlayers()) do
			if op.UserId == qNum and isFriendPlayer(op) then
				return op
			end
		end
	end
	for _, op in ipairs(Players:GetPlayers()) do
		if isFriendPlayer(op) and string.lower(op.Name) == q then
			return op
		end
	end
	for _, op in ipairs(Players:GetPlayers()) do
		if isFriendPlayer(op) and string.lower(op.DisplayName) == q then
			return op
		end
	end
	for _, op in ipairs(Players:GetPlayers()) do
		if isFriendPlayer(op) then
			if string.sub(string.lower(op.Name), 1, #q) == q or string.sub(string.lower(op.DisplayName), 1, #q) == q then
				return op
			end
		end
	end
	return nil
end

teleportCharacterToFriend = function(targetPlayer, targetChar, targetRoot)
	if not targetPlayer or not targetPlayer.Character then return false end
	local tRoot = getTargetPartForPlayer(targetPlayer)
	if not tRoot then return false end
	local c = targetChar or char or player.Character
	local r = targetRoot or (c and c:FindFirstChild("HumanoidRootPart"))
	if not c then return false end
	local destCF = CFrame.new(tRoot.Position + Vector3.new(0, 3, 0))
	for attempt = 1, 6 do
		if isDestroyed then return false end
		tRoot = getTargetPartForPlayer(targetPlayer) or tRoot
		destCF = CFrame.new(tRoot.Position + Vector3.new(0, 3, 0))
		r = (r and r.Parent and r) or c:FindFirstChild("HumanoidRootPart")
		pcall(function()
			if r and r:IsA("BasePart") then
				r.AssemblyLinearVelocity = Vector3.zero
				r.AssemblyAngularVelocity = Vector3.zero
				r.CFrame = destCF
			else
				c:PivotTo(destCF)
			end
		end)
		task.wait(0.05)
		r = c:FindFirstChild("HumanoidRootPart")
		if r and (r.Position - destCF.Position).Magnitude <= 8 then
			return true
		end
	end
	return true
end

local function handleTpCommand(rawText)
	if isDestroyed or tpBusy then return end
	local arg = string.match(rawText or "", "^%s*/tp%s+(.+)$")
	if not arg then return end

	local myPos = getMyReferencePos()
	local friend = findFriendPlayerByQuery(arg)
	if not friend then return end

	local fRoot = getTargetPartForPlayer(friend)
	if not fRoot then return end

	if myPos then
		local dist = (myPos - fRoot.Position).Magnitude
		if dist > TP_DETECT_RANGE then
			return
		end
		if dist >= TP_RESPAWN_DISTANCE then
			pendingFriendTp = {
				userId = friend.UserId,
				name = friend.Name,
				attemptsLeft = 1,
				expiresAt = os.clock() + 15,
			}
			tpBusy = true
			task.spawn(function()
				pcall(function()
					local c = player.Character or char
					local h = c and c:FindFirstChildOfClass("Humanoid") or hum
					if h then
						h:ChangeState(Enum.HumanoidStateType.Dead)
						h.Health = 0
					end
					if c then
						c:BreakJoints()
					end
				end)
				local deadline = os.clock() + 12
				while not isDestroyed and pendingFriendTp and os.clock() < deadline do
					task.wait(0.1)
				end
				pendingFriendTp = nil
				tpBusy = false
			end)
			return
		end
	end

	teleportCharacterToFriend(friend, player.Character or char, root)
end

local function bindChar(c)
	if isDestroyed then return end
	spawnBindCount += 1
	local isInitialBind = (spawnBindCount == 1) and (not _G["__BurstModeSawSecondSpawn"])
	if spawnBindCount >= 2 then
		_G["__BurstModeSawSecondSpawn"] = true
	end
	for _, x in ipairs(charConns) do pcall(function() x:Disconnect() end) end
	table.clear(charConns)
	lockedTool = nil
	burstRunning = false
	char = c
	hum = c:WaitForChild("Humanoid", 10)
	root = c:WaitForChild("HumanoidRootPart", 10)
	if pendingFriendTp and pendingFriendTp.attemptsLeft > 0 and os.clock() <= pendingFriendTp.expiresAt then
		local tpReq = pendingFriendTp
		tpReq.attemptsLeft = 0
		pendingFriendTp = nil
		task.spawn(function()
			if hum then
				local settle = os.clock() + 2
				while not isDestroyed and os.clock() < settle do
					if hum.Health > 0 and root and root.Parent then break end
					task.wait(0.05)
				end
			end
			local targetFriend = Players:GetPlayerByUserId(tpReq.userId)
			if not isDestroyed and targetFriend then
				for _ = 1, 4 do
					if not targetFriend.Parent then break end
					if teleportCharacterToFriend(targetFriend, c, root) then break end
					task.wait(0.25)
				end
			end
			tpBusy = false
		end)
	elseif (not isInitialBind) and extraToggleState then
		task.spawn(function()
			if hum then
				local settle = os.clock() + 2
				while not isDestroyed and os.clock() < settle do
					if hum.Health > 0 and root and root.Parent then break end
					task.wait(0.05)
				end
			end
			if not isDestroyed and extraToggleState then
				teleportToPos(FLOOR_SPAWN_POS, c, root)
			end
		end)
	end
	if autoAttack then ensureLoop() end
	if c then
		table.insert(charConns, c.ChildAdded:Connect(function(ch)
			if not isDestroyed and ch:IsA("Tool") and not swappingTool then
				lockedTool = ch
				lastToolName = ch.Name
			end
		end))
	end
end

-- Glow effect for friends and oioioi_qw + shadow dimming for nearby players
local function isGlowTargetPlayer(op)
	if not op or op == player then return false end
	return string.lower(op.Name) == string.lower(SPECIAL_GLOW_USERNAME)
end

local function normalizeAvatarLight(tChar, created)
	for _, desc in ipairs(tChar:GetDescendants()) do
		if desc:IsA("BasePart") then
			if desc:GetAttribute("OrigLocalLight") == nil then
				desc:SetAttribute("OrigLocalLight", desc.LocalTransparencyModifier)
				desc:SetAttribute("OrigMaterial", desc.Material.Name)
				desc:SetAttribute("OrigReflectance", desc.Reflectance)
			end
			pcall(function()
				if desc.Material == Enum.Material.Neon then
					desc.Material = Enum.Material.SmoothPlastic
				end
				desc.Reflectance = math.min(desc.Reflectance, 0.05)
			end)
		elseif desc:IsA("PointLight") or desc:IsA("SpotLight") or desc:IsA("SurfaceLight") then
			if desc.Name ~= "GlowLight" then
				if desc:GetAttribute("OrigBrightness") == nil then
					desc:SetAttribute("OrigBrightness", desc.Brightness)
				end
				pcall(function()
					desc.Brightness = math.min(desc.Brightness, 1.5)
				end)
			end
		end
	end
end

local SOFT_OUTLINE_TRANSPARENCY = 0.97
local FULL_OUTLINE_TRANSPARENCY = 0.85

local function syncGlowRigMode(tChar, rig)
	if not rig then return end
	local targetOutlineTrans = glowBoostEnabled and FULL_OUTLINE_TRANSPARENCY or SOFT_OUTLINE_TRANSPARENCY
	for _, inst in ipairs(rig) do
		if inst and inst.Parent then
			pcall(function()
				if inst:IsA("Highlight") then
					inst.FillTransparency = 1
					inst.OutlineTransparency = targetOutlineTrans
				elseif inst:IsA("PointLight") then
					inst.Enabled = glowBoostEnabled
					inst.Brightness = 10
					inst.Range = 14
				end
			end)
		end
	end
	if not glowBoostEnabled then
		for i = #rig, 1, -1 do
			local inst = rig[i]
			if inst and inst:IsA("PointLight") then
				pcall(function() inst:Destroy() end)
				table.remove(rig, i)
			end
		end
	else
		local hasLight = false
		for _, inst in ipairs(rig) do
			if inst and inst:IsA("PointLight") then hasLight = true; break end
		end
		if not hasLight then
			local anchor = tChar:FindFirstChild("HumanoidRootPart")
				or tChar:FindFirstChild("UpperTorso")
				or tChar:FindFirstChild("Torso")
				or tChar:FindFirstChild("Head")
			if anchor and anchor:IsA("BasePart") then
				pcall(function()
					local light = Instance.new("PointLight")
					light.Name = "GlowLight"
					light.Color = Color3.fromRGB(255, 255, 255)
					light.Brightness = 10
					light.Range = 14
					light.Shadows = false
					light.Parent = anchor
					table.insert(rig, light)
				end)
			end
		end
	end
end

local function attachGlowToChar(tChar)
	if glowRigByChar[tChar] then
		syncGlowRigMode(tChar, glowRigByChar[tChar])
		return
	end
	local anchor = tChar:FindFirstChild("HumanoidRootPart")
		or tChar:FindFirstChild("UpperTorso")
		or tChar:FindFirstChild("Torso")
		or tChar:FindFirstChild("Head")
	if not anchor or not anchor:IsA("BasePart") then return end
	local created = {}
	pcall(function()
		normalizeAvatarLight(tChar, created)

		local hl = Instance.new("Highlight")
		hl.Name = "GlowHighlight"
		hl.Adornee = tChar
		hl.FillColor = Color3.fromRGB(255, 255, 255)
		hl.FillTransparency = 1
		hl.OutlineColor = Color3.fromRGB(255, 255, 255)
		hl.OutlineTransparency = glowBoostEnabled and FULL_OUTLINE_TRANSPARENCY or SOFT_OUTLINE_TRANSPARENCY
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.Parent = tChar
		table.insert(created, hl)

		if glowBoostEnabled then
			local light = Instance.new("PointLight")
			light.Name = "GlowLight"
			light.Color = Color3.fromRGB(255, 255, 255)
			light.Brightness = 10
			light.Range = 14
			light.Shadows = false
			light.Parent = anchor
			table.insert(created, light)
		end
	end)
	glowRigByChar[tChar] = created
end

function updateGlowAndShadow()
	if isDestroyed then
		clearGlowRigs()
		clearNearDimHighlights()
		return
	end

	local activeGlowChars = {}
	local glowAnchors = {}

	for _, op in ipairs(Players:GetPlayers()) do
		local tChar = op.Character
		if tChar and tChar.Parent and isGlowTargetPlayer(op) then
			activeGlowChars[tChar] = true
			attachGlowToChar(tChar)
			syncGlowRigMode(tChar, glowRigByChar[tChar])
			pcall(function() normalizeAvatarLight(tChar, glowRigByChar[tChar] or {}) end)
			if glowBoostEnabled then
				local tRoot = getTargetPartForPlayer(op)
				if tRoot then
					table.insert(glowAnchors, { char = tChar, pos = tRoot.Position })
				end
			end
		end
	end

	for mdl, rig in pairs(glowRigByChar) do
		if not activeGlowChars[mdl] or not mdl.Parent then
			if rig then
				for _, inst in ipairs(rig) do
					pcall(function() if inst and inst.Parent then inst:Destroy() end end)
				end
			end
			glowRigByChar[mdl] = nil
		end
	end

	if not glowBoostEnabled then
		clearNearDimHighlights()
		return
	end

	local activeDimChars = {}
	for _, op in ipairs(Players:GetPlayers()) do
		local oChar = op.Character
		if op ~= player and oChar and oChar.Parent and not activeGlowChars[oChar] then
			local oRoot = getTargetPartForPlayer(op)
			if oRoot then
				local closestFactor = 0
				for _, g in ipairs(glowAnchors) do
					local dist = (oRoot.Position - g.pos).Magnitude
					if dist <= NEAR_DIM_RADIUS then
						local factor = math.clamp(1 - (dist / NEAR_DIM_RADIUS), 0, 1)
						if factor > closestFactor then closestFactor = factor end
					end
				end
				if closestFactor > 0 then
					activeDimChars[oChar] = true
					local hl = nearDimHighlights[oChar]
					if not hl or not hl.Parent then
						hl = Instance.new("Highlight")
						hl.Name = "NearShadowHighlight"
						hl.Adornee = oChar
						hl.DepthMode = Enum.HighlightDepthMode.Occluded
						hl.Parent = oChar
						nearDimHighlights[oChar] = hl
					end
					hl.FillColor = Color3.fromRGB(0, 0, 0)
					hl.OutlineColor = Color3.fromRGB(0, 0, 0)
					hl.FillTransparency = 0.88 - (closestFactor * 0.62)
					hl.OutlineTransparency = 0.92 - (closestFactor * 0.55)
				end
			end
		end
	end

	for mdl, hl in pairs(nearDimHighlights) do
		if not activeDimChars[mdl] or not mdl.Parent then
			pcall(function() hl:Destroy() end)
			nearDimHighlights[mdl] = nil
		end
	end
end

-- Invisible void floor at Y = -115 + ice sliding & jump guard
local function ensureVoidFloor()
	if isDestroyed then return nil end
	if voidFloorPart and voidFloorPart.Parent then
		pcall(function()
			voidFloorPart.Size = Vector3.new(VOID_FLOOR_SPAN, VOID_FLOOR_THICKNESS, VOID_FLOOR_SPAN)
			voidFloorPart.Position = Vector3.new(0, VOID_FLOOR_Y - (VOID_FLOOR_THICKNESS * 0.5), 0)
			voidFloorPart.Anchored = true
			voidFloorPart.CanCollide = true
			voidFloorPart.CanTouch = false
			voidFloorPart.CanQuery = false
			voidFloorPart.Transparency = 1
		end)
		return voidFloorPart
	end
	if voidFloorPart then pcall(function() voidFloorPart:Destroy() end) end
	local part = Instance.new("Part")
	part.Name = "VoidSafetyFloor"
	part.Size = Vector3.new(VOID_FLOOR_SPAN, VOID_FLOOR_THICKNESS, VOID_FLOOR_SPAN)
	part.Position = Vector3.new(0, VOID_FLOOR_Y - (VOID_FLOOR_THICKNESS * 0.5), 0)
	part.Anchored = true
	part.CanCollide = true
	part.CanTouch = false
	part.CanQuery = false
	part.Transparency = 1
	part.Material = Enum.Material.SmoothPlastic
	part.Parent = Workspace
	voidFloorPart = part
	return part
end

local function applyIceSlidingAndJumpGuard(c, h, r)
	if not c or not h or not r or not r:IsA("BasePart") then return end
	pcall(function()
		h:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		h:SetStateEnabled(Enum.HumanoidStateType.Freefall, true)
		h:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
		h:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
		h.UseJumpPower = true
		if h.JumpPower < 50 then h.JumpPower = 50 end
	end)
	local floorMat = h.FloorMaterial
	local onIce = (floorMat == Enum.Material.Ice or floorMat == Enum.Material.Glacier)
	if not onIce then
		pcall(function()
			local params = RaycastParams.new()
			params.FilterDescendantsInstances = { c }
			params.FilterType = Enum.RaycastFilterType.Exclude
			local hit = Workspace:Raycast(r.Position, Vector3.new(0, -5.5, 0), params)
			if hit and hit.Instance then
				local n = string.lower(hit.Instance.Name)
				if hit.Instance.Material == Enum.Material.Ice
					or hit.Instance.Material == Enum.Material.Glacier
					or string.find(n, "ice", 1, true)
					or string.find(n, "얼음", 1, true)
					or string.find(n, "빙판", 1, true) then
					onIce = true
				end
			end
			for _, part in ipairs(c:GetDescendants()) do
				if part:IsA("BasePart") and part.CustomPhysicalProperties then
					if part.CustomPhysicalProperties.Friction < 0.5 then
						onIce = true
					end
				end
			end
		end)
	end
	if onIce then
		pcall(function()
			if h.PlatformStand then h.PlatformStand = false end
			local st = h:GetState()
			if st == Enum.HumanoidStateType.Ragdoll or st == Enum.HumanoidStateType.FallingDown or st == Enum.HumanoidStateType.Physics then
				h:ChangeState(Enum.HumanoidStateType.Running)
			end
			if h.WalkSpeed < 16 then h.WalkSpeed = 16 end
			if h.JumpPower < 50 then h.JumpPower = 50 end
			local moveDir = h.MoveDirection
			local v = r.AssemblyLinearVelocity
			r.AssemblyAngularVelocity = Vector3.zero
			if moveDir.Magnitude > 0.05 then
				local targetVel = moveDir.Unit * math.max(h.WalkSpeed, 16)
				r.AssemblyLinearVelocity = Vector3.new(targetVel.X, v.Y, targetVel.Z)
			else
				r.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
			end
			for _, part in ipairs(c:GetDescendants()) do
				if part:IsA("BasePart") then
					part.CustomPhysicalProperties = PhysicalProperties.new(0.7, 1.0, 0.0, 1.0, 1.0)
				end
			end
		end)
	end
end

track(UserInputService.JumpRequest:Connect(function()
	if isDestroyed then return end
	local c = player.Character or char
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if not h or h.Health <= 0 then return end
	local now = os.clock()
	if now - lastIceJumpTick < 0.08 then return end
	lastIceJumpTick = now
	pcall(function()
		h:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		h.UseJumpPower = true
		if h.JumpPower < 50 then h.JumpPower = 50 end
		h.Jump = true
		if r and (h.FloorMaterial == Enum.Material.Ice or h.FloorMaterial == Enum.Material.Glacier) then
			local v = r.AssemblyLinearVelocity
			if v.Y < 45 then
				r.AssemblyLinearVelocity = Vector3.new(v.X * 0.6, math.max(v.Y, 50), v.Z * 0.6)
			end
		end
	end)
end))

ensureVoidFloor()

local DEFAULT_HAZARDS = {
	"kill", "lava", "death", "dead", "spike", "hazard", "damage",
	"banana", "slip", "trip", "stun", "trap", "peel", "ragdoll", "freeze", "ice", "bat", "stunned",
	"킬", "용암", "사망", "바나나", "함정", "기절", "넉백", "동결", "얼음", "빠따"
}

local function isDefaultHazardPart(p)
	local c = player.Character or char
	if not p or not p.Parent or (c and p:IsDescendantOf(c)) then return false end
	if p:IsA("SpawnLocation") or p:IsA("Seat") or p:IsA("VehicleSeat") then return false end
	local n = string.lower(p.Name)
	for _, k in ipairs(DEFAULT_HAZARDS) do
		if string.find(n, k, 1, true) then return true end
	end
	if p.Parent and p.Parent ~= Workspace then
		local pn = string.lower(p.Parent.Name)
		for _, k in ipairs(DEFAULT_HAZARDS) do
			if string.find(pn, k, 1, true) then return true end
		end
	end
	if p:IsA("BasePart") then
		for _, child in ipairs(p:GetChildren()) do
			if child:IsA("BodyVelocity") or child:IsA("BodyPosition") or child:IsA("LinearVelocity") or child:IsA("VectorForce") or child:IsA("AlignPosition") then
				return true
			end
		end
		return p.Size.Magnitude < 120 and (p:FindFirstChildOfClass("TouchTransmitter") ~= nil or p:FindFirstChildOfClass("Script") ~= nil)
	end
	return false
end

local function guardDefaultHazardPart(p)
	if isDestroyed or not p or not p:IsA("BasePart") or hazardGuardedParts[p] then return end
	if not isDefaultHazardPart(p) then return end
	hazardGuardedParts[p] = true
	pcall(function()
		p.CanTouch = false
		p.CanQuery = false
		if not p.Anchored and p.Size.Magnitude < 40 then
			p.CanCollide = false
		end
	end)
end

track(Workspace.DescendantAdded:Connect(function(d)
	if isDestroyed then return end
	if d:IsA("BasePart") then
		guardDefaultHazardPart(d)
	elseif d:IsA("TouchTransmitter") and d.Parent and d.Parent:IsA("BasePart") then
		guardDefaultHazardPart(d.Parent)
	end
end))

task.spawn(function()
	while not isDestroyed do
		local c = player.Character or char
		local r = c and c:FindFirstChild("HumanoidRootPart")
		if not voidFloorPart or not voidFloorPart.Parent then
			ensureVoidFloor()
		end
		if c and r and r:IsA("BasePart") then
			iceGuardTimer += 0.12
			if iceGuardTimer >= 0.12 then
				iceGuardTimer = 0
				local h = c:FindFirstChildOfClass("Humanoid")
				if h and h.Health > 0 then
					applyIceSlidingAndJumpGuard(c, h, r)
				end
			end
			hazardImmTimer += 0.12
			if hazardImmTimer >= 0.12 then
				hazardImmTimer = 0
				local h = c:FindFirstChildOfClass("Humanoid")
				if h and h.Health > 0 then
					pcall(function()
						if h.PlatformStand then h.PlatformStand = false end
						local st = h:GetState()
						if st == Enum.HumanoidStateType.Ragdoll or st == Enum.HumanoidStateType.FallingDown or st == Enum.HumanoidStateType.PlatformStand or st == Enum.HumanoidStateType.Physics then
							h:ChangeState(Enum.HumanoidStateType.Running)
						end
						if r.Anchored then r.Anchored = false end
					end)
				end
			end
			hazardScanTimer += 0.12
			if hazardScanTimer >= 0.12 then
				hazardScanTimer = 0
				pcall(function()
					hazardOverlap.FilterDescendantsInstances = { c }
					for _, p in ipairs(Workspace:GetPartBoundsInRadius(r.Position, 24, hazardOverlap)) do
						if not hazardGuardedParts[p] then
							guardDefaultHazardPart(p)
						end
					end
				end)
			end
		end
		updateGlowAndShadow()
		task.wait(0.12)
	end
end)

-- Anti-AFK keepalive (always active)
task.spawn(function()
	local okIdled, idledEvent = pcall(function() return player.Idled end)
	if okIdled and idledEvent then
		track(idledEvent:Connect(function()
			if isDestroyed then return end
			pcall(function()
				local vu = game:GetService("VirtualUser")
				vu:CaptureController()
				vu:ClickButton2(Vector2.new())
			end)
			pcall(function()
				local cam = Workspace.CurrentCamera
				if cam then
					cam.CFrame = cam.CFrame * CFrame.Angles(0, math.rad(0.01), 0)
				end
			end)
		end))
	end
	while not isDestroyed do
		task.wait(600)
		if isDestroyed then break end
		pcall(function()
			local vu = game:GetService("VirtualUser")
			vu:CaptureController()
			vu:ClickButton2(Vector2.new())
		end)
	end
end)

-- Easter Egg: Jump+Move speed buff only (jump-hold ramp removed)
local baseWalkSpeed = nil
local speedBuffActive = false
local speedBuffStart = 0
local speedBuffWasMoving = false
local lastJumpTriggerClock = 0

local function captureBaseWalkSpeed(h)
	if not h then return end
	if not baseWalkSpeed then
		pcall(function()
			baseWalkSpeed = (h.WalkSpeed > 0) and h.WalkSpeed or 16
		end)
	end
end

local function resetSpeedBuff(h)
	speedBuffActive = false
	speedBuffStart = 0
	speedBuffWasMoving = false
	if h and baseWalkSpeed then
		pcall(function()
			h.WalkSpeed = baseWalkSpeed
		end)
	end
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp then return end
	if inp.KeyCode == Enum.KeyCode.Space then
		local c = player.Character or char
		local h = c and c:FindFirstChildOfClass("Humanoid")
		captureBaseWalkSpeed(h)
		lastJumpTriggerClock = os.clock()
		if h and h.MoveDirection.Magnitude > 0.05 then
			speedBuffActive = true
			speedBuffStart = os.clock()
			speedBuffWasMoving = true
		end
	end
end))

track(RunService.Heartbeat:Connect(function()
	if isDestroyed then return end
	local c = player.Character or char
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if not h or h.Health <= 0 then
		resetSpeedBuff(nil)
		baseWalkSpeed = nil
		return
	end
	captureBaseWalkSpeed(h)

	local now = os.clock()
	local moving = h.MoveDirection.Magnitude > 0.05
	if not moving then
		if speedBuffActive or speedBuffWasMoving then
			resetSpeedBuff(h)
		end
	else
		if not speedBuffActive and (now - lastJumpTriggerClock) <= 0.25 then
			speedBuffActive = true
			speedBuffStart = now
		end
		if speedBuffActive then
			speedBuffWasMoving = true
			local elapsed = now - speedBuffStart
			local baseSpd = baseWalkSpeed or 16
			local peakSpd = baseSpd * 1.5
			local targetSpd = baseSpd
			if elapsed <= 0.5 then
				local t = math.clamp(elapsed / 0.5, 0, 1)
				targetSpd = baseSpd + (peakSpd - baseSpd) * t
			elseif elapsed <= 2.5 then
				targetSpd = peakSpd
			elseif elapsed <= 3.0 then
				local t = math.clamp((elapsed - 2.5) / 0.5, 0, 1)
				targetSpd = peakSpd + (baseSpd - peakSpd) * t
			else
				resetSpeedBuff(h)
				return
			end
			pcall(function()
				h.WalkSpeed = targetSpd
			end)
		end
	end
end))

-- Built-in Fall Damping loop
track(RunService.Heartbeat:Connect(function(dt)
	if isDestroyed then return end
	local c = player.Character or char
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if not c or not h or not r or not r:IsA("BasePart") or h.Health <= 0 then
		fallActive = false
		return
	end
	local state = h:GetState()
	local vel = r.AssemblyLinearVelocity
	local isFalling = (state == Enum.HumanoidStateType.Freefall) and (vel.Y < -1)
	if isFalling then
		if not fallActive then
			fallActive = true
			fallStartClock = os.clock()
			lastFallVelY = vel.Y * 0.5
			r.AssemblyLinearVelocity = Vector3.new(vel.X, lastFallVelY, vel.Z)
			return
		end
		local elapsed = os.clock() - fallStartClock
		if elapsed < FALL_DAMP_DURATION then
			local progress = math.clamp(elapsed / FALL_DAMP_DURATION, 0, 1)
			local speedScale = 0.5 + (0.5 * progress)
			local accelScale = 0.5 + (0.5 * progress)
			local desiredVelY = vel.Y * speedScale
			local deltaY = (desiredVelY - lastFallVelY) * accelScale
			local nextVelY = lastFallVelY + deltaY
			if vel.Y < 0 and nextVelY > vel.Y * 0.5 and elapsed < 0.25 then
				nextVelY = vel.Y * 0.5
			end
			r.AssemblyLinearVelocity = Vector3.new(vel.X, nextVelY, vel.Z)
			lastFallVelY = nextVelY
		else
			lastFallVelY = vel.Y
		end
	else
		fallActive = false
		lastFallVelY = vel.Y
	end
end))

if player.Character then bindChar(player.Character) end
track(player.CharacterAdded:Connect(bindChar))
updateGlowAndShadow()
refreshBtn()
syncMenuBtnAndClamp()
task.defer(function()
	if not isDestroyed then
		clampToggleToScreen()
		syncMenuBtnAndClamp()
	end
end)
