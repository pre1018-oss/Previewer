local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
local backpack = player:WaitForChild("Backpack")
local playerGui = player:WaitForChild("PlayerGui")

local BASE_DETECT_RANGE = 5
local KILL_BURST_COUNT = 3
local KILL_BURST_INTERVAL = 0.055
local KILL_HOLD_SEC = 0.35
local AUTO_PICKUP_RADIUS = 14
local AUTO_PICKUP_SCAN_INTERVAL = 0.15
local POS_STEP_1 = Vector3.new(-124, 79, -93) -- First coordinate (change as needed)
local POS_STEP_2 = Vector3.new(-196, 1163, -170)
local FLOOR_SPAWN_POS = Vector3.new(-197, 1163, -122)
local TARGET_ITEMS_FOR_AUTO_OFF = 2

local C_AT_BG = Color3.fromRGB(28, 28, 30)
local C_AT_RING_OUTER = Color3.fromRGB(255, 255, 255)
local C_AT_RING_MID = Color3.fromRGB(205, 205, 210)
local C_AT_CORE_OFF = Color3.fromRGB(235, 235, 240)
local C_AT_CORE_ON = Color3.fromRGB(255, 255, 255)

local TOGGLE_DIAMETER = 56
local INTRO_IMAGE_URL = "https://raw.githubusercontent.com/pre1018-oss/Image-/main/Swift%20roblox.png"
local INTRO_IMAGE_FILE = "intro_swift_roblox.png"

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
local autoPickupEnabled = false
local prepRunning = false
local prepPhase = "IDLE"
local prepStartItemCount = 0
local prepStep1ItemCount = 0
local promptDebounce = {}
local attackSpeedMode = "DEFAULT" -- "DEFAULT" | "FPS"
local includeFriends = false
local extraToggleState = false
local lastAttackTick = 0
local fpsAccumulator = 0

local loadingOverlayGui = nil
local loadingBlur = nil
local loadingDismissConn = nil
local loadingDismissed = false
local savedCoreGuiStates = {}
local TOP_DISPLAY_ORDER = 2147483647
local topGuardConn = nil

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
				if child:IsA("ScreenGui") and (child.Name == "BurstOnlyGui" or child.Name == "BurstModeLoadingOverlay") then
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
pcall(function() gui.IgnoreGuiInset = true end)
gui.Parent = playerGui

_G.__BurstModeCleanup = function()
	isDestroyed = true
	if hbConn then pcall(function() hbConn:Disconnect() end); hbConn = nil end
	if topGuardConn then pcall(function() topGuardConn:Disconnect() end); topGuardConn = nil end
	if loadingDismissConn then pcall(function() loadingDismissConn:Disconnect() end); loadingDismissConn = nil end
	pcall(function() if loadingOverlayGui and loadingOverlayGui.Parent then loadingOverlayGui:Destroy() end end)
	pcall(function() if loadingBlur and loadingBlur.Parent then loadingBlur:Destroy() end end)
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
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

local function getViewportBounds()
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local guiSize = gui.AbsoluteSize
	local w = (guiSize.X > 10) and guiSize.X or vp.X
	local h = (guiSize.Y > 10) and guiSize.Y or vp.Y
	return w, h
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
	if autoAttack then
		burstBtn.BackgroundColor3 = invertColor(C_AT_BG)
		burstBtn.BackgroundTransparency = 0.15
		ringOuter.BackgroundColor3 = invertColor(C_AT_RING_OUTER)
		ringOuter.BackgroundTransparency = 0.55
		ringMid.BackgroundColor3 = C_AT_CORE_ON
		ringMid.BackgroundTransparency = 0.35
		ringCore.BackgroundColor3 = C_AT_CORE_ON
		ringCore.BackgroundTransparency = 0.05
		btnStroke.Color = invertColor(C_AT_RING_OUTER)
		btnStroke.Transparency = 0.65
		btnStroke.Thickness = 1.5
	else
		burstBtn.BackgroundColor3 = C_AT_BG
		burstBtn.BackgroundTransparency = 0.28
		ringOuter.BackgroundColor3 = C_AT_RING_OUTER
		ringOuter.BackgroundTransparency = 0.78
		ringMid.BackgroundColor3 = C_AT_RING_MID
		ringMid.BackgroundTransparency = 0.55
		ringCore.BackgroundColor3 = C_AT_CORE_OFF
		ringCore.BackgroundTransparency = 0.12
		btnStroke.Color = C_AT_RING_OUTER
		btnStroke.Transparency = 0.65
		btnStroke.Thickness = 1.5
	end
	syncBurstOuterBorder()
end

-- Menu button below toggle (same width as main toggle)
local MENU_BTN_WIDTH = TOGGLE_DIAMETER
local MENU_BTN_HEIGHT = 24
local MENU_PANEL_SIZE = 166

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

-- Full menu panel (compact switch-only panel)
local MENU_PANEL_HEIGHT = 166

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
		local halfW = MENU_PANEL_SIZE * 0.5
		local halfH = MENU_PANEL_HEIGHT * 0.5
		local px = math.clamp(menuPanel.Position.X.Offset, halfW + 4, math.max(halfW + 4, vpW - halfW - 4))
		local py = math.clamp(menuPanel.Position.Y.Offset, halfH + 4, math.max(halfH + 4, vpH - halfH - 4))
		menuPanel.AnchorPoint = Vector2.new(0.5, 0.5)
		menuPanel.Position = UDim2.fromOffset(px, py)
	end
end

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
			elseif d:IsA("TextLabel") then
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
		local vpW, vpH = getViewportBounds()
		menuPanel.Position = UDim2.fromOffset(vpW * 0.5, vpH * 0.5)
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

menuBtn.MouseButton1Click:Connect(function()
	setMenuPanelVisibleAnimated(not menuPanel.Visible)
end)

menuDismissBackdrop.MouseButton1Click:Connect(function()
	setMenuPanelVisibleAnimated(false)
end)

local origClamp = clampToggleToScreen
clampToggleToScreen = function()
	origClamp()
	syncMenuBtnAndClamp()
end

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
	if fallbackPart and fallbackPart:IsA("BasePart") then
		return fallbackPart.Position
	end
	local cam = Workspace.CurrentCamera
	return cam and cam.CFrame.Position or nil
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
	local dragging, startPos, startInput, activeInput = false, UDim2.new(), Vector3.zero, nil
	local moved = false
	local holdSeq, holdFired, tracking = 0, false, false

	track(burstBtn.InputBegan:Connect(function(inp)
		if isDestroyed then return end
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType.Touch then
			tracking = true
			moved = false
			holdFired = false
			activeInput = inp
			local vpW, vpH = getViewportBounds()
			startPos = UDim2.fromOffset(
				burstBtn.Position.X.Scale * vpW + burstBtn.Position.X.Offset,
				burstBtn.Position.Y.Scale * vpH + burstBtn.Position.Y.Offset
			)
			startInput = inp.Position
			dragging = true
			holdSeq = holdSeq + 1
			local curHoldSeq = holdSeq
			task.delay(KILL_HOLD_SEC, function()
				if not isDestroyed and tracking and holdSeq == curHoldSeq and not moved and not holdFired and autoAttack then
					holdFired = true
					triggerKillBurst()
				end
			end)
		end
	end))

	track(UserInputService.InputChanged:Connect(function(inp)
		if not tracking or inp ~= activeInput then return end
		if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
			local d = inp.Position - startInput
			if d.Magnitude > 6 then
				moved = true
			end
			if dragging and moved then
				burstBtn.Position = UDim2.fromOffset(startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
				clampToggleToScreen()
			end
		end
	end))

	track(UserInputService.InputEnded:Connect(function(inp)
		if inp ~= activeInput then return end
		tracking = false
		dragging = false
		activeInput = nil
		holdSeq = holdSeq + 1
		clampToggleToScreen()
		if holdFired or moved then return end
		setAutoAtk(not autoAttack)
	end))
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp then return end
	if inp.KeyCode == Enum.KeyCode.R then
		setAutoAtk(not autoAttack)
	end
end))

local function countInventoryItems()
	local total = 0
	local bp = player:FindFirstChildOfClass("Backpack")
	if bp then
		for _, item in ipairs(bp:GetChildren()) do
			if item:IsA("Tool") then total += 1 end
		end
	end
	local c = player.Character or char
	if c then
		for _, item in ipairs(c:GetChildren()) do
			if item:IsA("Tool") then total += 1 end
		end
	end
	return total
end

local function getPromptPosition(prompt)
	local parent = prompt.Parent
	if not parent then return nil end
	if parent:IsA("BasePart") then return parent.Position end
	if parent:IsA("Attachment") then return parent.WorldPosition end
	if parent:IsA("Model") and parent.PrimaryPart then return parent.PrimaryPart.Position end
	return nil
end

local function triggerPromptOnce(prompt)
	if not autoPickupEnabled or isDestroyed then return end
	if not prompt or not prompt:IsA("ProximityPrompt") or not prompt.Enabled then return end
	local now = os.clock()
	if (promptDebounce[prompt] or 0) > now then return end
	promptDebounce[prompt] = now + 0.6

	pcall(function()
		if type(fireproximityprompt) == "function" then
			fireproximityprompt(prompt)
			return
		end
	end)

	pcall(function()
		local origHold = prompt.HoldDuration
		prompt.HoldDuration = 0
		prompt:InputHoldBegin()
		task.defer(function()
			pcall(function()
				prompt:InputHoldEnd()
				if prompt and prompt.Parent then
					prompt.HoldDuration = origHold
				end
			end)
		end)
	end)
end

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

local function forceRespawn()
	local c = char or player.Character
	local h = hum or (c and c:FindFirstChildOfClass("Humanoid"))
	if h then
		pcall(function()
			h.Sit = false
			h.PlatformStand = false
			h:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
			h.Health = 0
			h:ChangeState(Enum.HumanoidStateType.Dead)
		end)
	end
	task.delay(2.5, function()
		if not isDestroyed and player.Character == c and (not hum or hum.Health <= 0) then
			pcall(function() player:LoadCharacter() end)
		end
	end)
end

local function hideCoreGuiForLoading()
	local types = {
		Enum.CoreGuiType.Backpack,
		Enum.CoreGuiType.PlayerList,
		Enum.CoreGuiType.Chat,
		Enum.CoreGuiType.EmotesMenu,
		Enum.CoreGuiType.Health,
	}
	for _, t in ipairs(types) do
		local ok, enabled = pcall(function() return StarterGui:GetCoreGuiEnabled(t) end)
		if ok then
			savedCoreGuiStates[t] = enabled
		end
		pcall(function() StarterGui:SetCoreGuiEnabled(t, false) end)
	end
end

local function restoreCoreGuiAfterLoading()
	for t, enabled in pairs(savedCoreGuiStates) do
		pcall(function() StarterGui:SetCoreGuiEnabled(t, enabled) end)
	end
	table.clear(savedCoreGuiStates)
end

local function getTopGuiContainer()
	local fn = rawget(_G, "gethui") or (type(gethui) == "function" and gethui)
	if type(fn) == "function" then
		local ok, container = pcall(fn)
		if ok and typeof(container) == "Instance" then
			return container
		end
	end
	return game:GetService("CoreGui")
end

local function attachTopmostParent(og)
	if topGuardConn then
		pcall(function() topGuardConn:Disconnect() end)
		topGuardConn = nil
	end
	local function place(guiObj)
		if not guiObj then return end
		guiObj.ResetOnSpawn = false
		guiObj.IgnoreGuiInset = true
		guiObj.DisplayOrder = TOP_DISPLAY_ORDER
		guiObj.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		pcall(function() guiObj.ScreenInsets = Enum.ScreenInsets.None end)
		pcall(function() guiObj.AutoLocalize = false end)
		local topContainer = getTopGuiContainer()
		local ok = pcall(function() guiObj.Parent = topContainer end)
		if ok and guiObj.Parent == topContainer then
			pcall(function()
				if type(syn) == "table" and type(syn.protect_gui) == "function" then
					syn.protect_gui(guiObj)
				end
			end)
			return
		end
		local okCore = pcall(function() guiObj.Parent = game:GetService("CoreGui") end)
		if okCore and guiObj.Parent == game:GetService("CoreGui") then return end
		if guiObj.Parent ~= playerGui then
			guiObj.Parent = playerGui
		end
	end
	place(og)
	topGuardConn = RunService.RenderStepped:Connect(function()
		if not og or not og.Parent then return end
		if og.DisplayOrder ~= TOP_DISPLAY_ORDER then
			og.DisplayOrder = TOP_DISPLAY_ORDER
		end
		local topContainer = getTopGuiContainer()
		if og.Parent ~= topContainer then
			pcall(function() og.Parent = topContainer end)
		end
		for _, container in ipairs({ playerGui, game:GetService("CoreGui"), topContainer }) do
			pcall(function()
				for _, g in ipairs(container:GetChildren()) do
					if g:IsA("ScreenGui") and g ~= og and g.Name ~= "ValentineChatLayerToggleGui_v7" and g.DisplayOrder >= TOP_DISPLAY_ORDER then
						g.DisplayOrder = TOP_DISPLAY_ORDER - 1
					end
				end
			end)
		end
	end)
end

local function setLoadingBarProgress(p)
	local og = loadingOverlayGui
	if not (og and og.Parent) then return end
	local barBg = og:FindFirstChild("MacLoadingBarBg")
	local barFill = barBg and barBg:FindFirstChild("MacLoadingBarFill")
	if barFill and barFill:IsA("Frame") then
		local clamped = math.clamp(p, 0, 1)
		TweenService:Create(barFill, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(clamped, 1),
		}):Play()
	end
end

local function showLoadingOverlay()
	if loadingOverlayGui then return end
	hideCoreGuiForLoading()

	local existingBlur = Lighting:FindFirstChild("BurstModeLoadingBlur")
	if existingBlur then pcall(function() existingBlur:Destroy() end) end
	loadingBlur = nil

	local og = Instance.new("ScreenGui")
	og.Name = "BurstModeLoadingOverlay"
	og.ResetOnSpawn = false
	og.IgnoreGuiInset = true
	og.DisplayOrder = TOP_DISPLAY_ORDER
	og.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	loadingOverlayGui = og
	attachTopmostParent(og)

	-- Black screen (no fade-in animation)
	local blackBg = Instance.new("Frame")
	blackBg.Name = "BlackScreen"
	blackBg.Size = UDim2.fromScale(1, 1)
	blackBg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	blackBg.BackgroundTransparency = 0
	blackBg.BorderSizePixel = 0
	blackBg.Active = true
	blackBg.ZIndex = 200
	blackBg.Parent = og

	local displayName = (player.DisplayName and player.DisplayName ~= "") and player.DisplayName or player.Name
	local mainTextSize = math.floor(28 * 1.3 + 0.5)
	local subTextSize = math.floor(mainTextSize * 0.52 + 0.5)

	-- Greeting & credit texts (hidden during black loading screen, shown on blur screen)
	local label = Instance.new("TextLabel")
	label.Name = "GreetingLabel"
	label.Size = UDim2.new(1, -40, 0, 76)
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.new(0.5, 0, 0.5, -14)
	label.BackgroundTransparency = 1
	label.RichText = true
	label.Text = string.format("Hello, <b>%s</b>.", displayName)
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextSize = mainTextSize
	label.Font = Enum.Font.Gotham
	label.TextTransparency = 1
	label.ZIndex = 210
	label.Parent = og

	local subLabel = Instance.new("TextLabel")
	subLabel.Name = "SubLoadingLabel"
	subLabel.Size = UDim2.new(1, -40, 0, 32)
	subLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	subLabel.Position = UDim2.new(0.5, 0, 0.5, 32)
	subLabel.BackgroundTransparency = 1
	subLabel.Text = "Design by Fleur"
	subLabel.TextColor3 = Color3.fromRGB(235, 235, 240)
	subLabel.TextSize = subTextSize
	subLabel.Font = Enum.Font.Gotham
	subLabel.TextTransparency = 1
	subLabel.ZIndex = 210
	subLabel.Parent = og

	-- Intro image: 20% of screen size, no fade-in animation
	local introImg = Instance.new("ImageLabel")
	introImg.Name = "IntroImage"
	introImg.AnchorPoint = Vector2.new(0.5, 0.5)
	introImg.Position = UDim2.new(0.5, 0, 0.42, 0)
	introImg.Size = UDim2.fromScale(0.78, 0.78)
	introImg.BackgroundTransparency = 1
	introImg.ImageTransparency = 0
	introImg.ScaleType = Enum.ScaleType.Fit
	introImg.ZIndex = 220
	introImg.Parent = og

	local imgAspect = Instance.new("UIAspectRatioConstraint")
	imgAspect.AspectRatio = 1
	imgAspect.Parent = introImg

	-- MacBook-style thin loading bar below image
	local barBg = Instance.new("Frame")
	barBg.Name = "MacLoadingBarBg"
	barBg.AnchorPoint = Vector2.new(0.5, 0.5)
	barBg.Position = UDim2.new(0.5, 0, 0.76, 0)
	barBg.Size = UDim2.new(0.22, 0, 0, 3)
	barBg.BackgroundColor3 = Color3.fromRGB(58, 58, 62)
	barBg.BackgroundTransparency = 0
	barBg.BorderSizePixel = 0
	barBg.ZIndex = 220
	barBg.Parent = og
	local barFill = Instance.new("Frame")
	barFill.Name = "MacLoadingBarFill"
	barFill.Size = UDim2.fromScale(0.08, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	barFill.BackgroundTransparency = 0
	barFill.BorderSizePixel = 0
	barFill.ZIndex = 230
	barFill.Parent = barBg
	task.spawn(function()
		local req = (typeof(request) == "function" and request)
			or (typeof(http_request) == "function" and http_request)
			or (syn and syn.request)
		if not req or typeof(writefile) ~= "function" or typeof(getcustomasset) ~= "function" then
			return
		end
		local ok, res = pcall(function()
			return req({
				Url = INTRO_IMAGE_URL,
				Method = "GET",
			})
		end)
		if not ok or not res or res.StatusCode ~= 200 or not res.Body then
			return
		end
		local writeOk = pcall(function()
			writefile(INTRO_IMAGE_FILE, res.Body)
		end)
		if not writeOk then return end
		local assetOk, assetId = pcall(function()
			return getcustomasset(INTRO_IMAGE_FILE)
		end)
		if not assetOk or not assetId then return end
		if introImg and introImg.Parent and not loadingDismissed then
			introImg.Image = assetId
		end
	end)
end

local function hideLoadingOverlay()
	local og = loadingOverlayGui
	loadingOverlayGui = nil
	loadingDismissed = false
	if topGuardConn then
		pcall(function() topGuardConn:Disconnect() end)
		topGuardConn = nil
	end
	if loadingDismissConn then
		pcall(function() loadingDismissConn:Disconnect() end)
		loadingDismissConn = nil
	end
	if not (og and og.Parent) then
		restoreCoreGuiAfterLoading()
		return
	end

	local blackBg = og:FindFirstChild("BlackScreen")
	local greetingLabel = og:FindFirstChild("GreetingLabel")
	local subLabel = og:FindFirstChild("SubLoadingLabel")
	local introImg = og:FindFirstChild("IntroImage")
	local barBg = og:FindFirstChild("MacLoadingBarBg")
	local barFill = barBg and barBg:FindFirstChild("MacLoadingBarFill")

	local blur = Lighting:FindFirstChild("BurstModeLoadingBlur")
	if not blur then
		blur = Instance.new("BlurEffect")
		blur.Name = "BurstModeLoadingBlur"
		blur.Size = 0
		blur.Parent = Lighting
	end
	loadingBlur = blur

	-- Complete loading bar right before transitioning to blur
	if barFill and barFill:IsA("Frame") then
		local finishBar = TweenService:Create(barFill, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromScale(1, 1) })
		finishBar:Play()
		finishBar.Completed:Wait()
	end

	local transInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	-- Fade out image and loading bar together 0.8s earlier, then transition black screen into blur screen
	local barFadeInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	if introImg and introImg:IsA("ImageLabel") then
		TweenService:Create(introImg, barFadeInfo, { ImageTransparency = 1 }):Play()
	end
	if barBg and barBg:IsA("Frame") then
		TweenService:Create(barBg, barFadeInfo, { BackgroundTransparency = 1 }):Play()
	end
	if barFill and barFill:IsA("Frame") then
		TweenService:Create(barFill, barFadeInfo, { BackgroundTransparency = 1 }):Play()
	end
	task.wait(0.8)

	if blackBg and blackBg:IsA("Frame") then
		blackBg.BackgroundColor3 = Color3.fromRGB(16, 16, 18)
		TweenService:Create(blackBg, transInfo, { BackgroundTransparency = 0.33 }):Play()
	end
	TweenService:Create(blur, transInfo, { Size = 130 }):Play()

	-- Show greeting + "Design by Fleur" on the blur screen
	if greetingLabel and greetingLabel:IsA("TextLabel") then
		TweenService:Create(greetingLabel, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { TextTransparency = 0 }):Play()
	end
	if subLabel and subLabel:IsA("TextLabel") then
		subLabel.Text = "Design by Fleur"
		subLabel.TextColor3 = Color3.fromRGB(235, 235, 240)
		TweenService:Create(subLabel, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { TextTransparency = 0 }):Play()
	end

	local blurStartedAt = os.clock()
	local canDismiss = false

	local function dismissBlurMode()
		if loadingDismissed then return end
		loadingDismissed = true
		if loadingDismissConn then
			pcall(function() loadingDismissConn:Disconnect() end)
			loadingDismissConn = nil
		end
		local fadeInfo = TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
		local lastTween = nil
		if blackBg and blackBg.Parent and blackBg:IsA("Frame") then
			lastTween = TweenService:Create(blackBg, fadeInfo, { BackgroundTransparency = 1 })
			lastTween:Play()
		end
		if greetingLabel and greetingLabel.Parent and greetingLabel:IsA("TextLabel") then
			local t = TweenService:Create(greetingLabel, fadeInfo, { TextTransparency = 1 })
			t:Play()
			lastTween = t
		end
		if subLabel and subLabel.Parent and subLabel:IsA("TextLabel") then
			local t = TweenService:Create(subLabel, fadeInfo, { TextTransparency = 1 })
			t:Play()
			lastTween = t
		end
		if introImg and introImg.Parent and introImg:IsA("ImageLabel") then
			TweenService:Create(introImg, fadeInfo, { ImageTransparency = 1 }):Play()
		end
		if barBg and barBg.Parent and barBg:IsA("Frame") then
			TweenService:Create(barBg, fadeInfo, { BackgroundTransparency = 1 }):Play()
		end
		if barFill and barFill.Parent and barFill:IsA("Frame") then
			TweenService:Create(barFill, fadeInfo, { BackgroundTransparency = 1 }):Play()
		end
		local blurOut = nil
		if blur and blur.Parent then
			blurOut = TweenService:Create(blur, fadeInfo, { Size = 0 })
			blurOut:Play()
		end
		task.spawn(function()
			if lastTween then
				lastTween.Completed:Wait()
			elseif blurOut then
				blurOut.Completed:Wait()
			end
			pcall(function()
				if og then
					for _, d in ipairs(og:GetDescendants()) do
						if d:IsA("ImageLabel") then
							d.Image = ""
							d.ImageContent = Content.none
						end
						pcall(function() d:Destroy() end)
					end
					og:Destroy()
				end
			end)
			pcall(function()
				if blur then
					blur.Enabled = false
					blur:Destroy()
				end
			end)
			pcall(function()
				local strayBlur = Lighting:FindFirstChild("BurstModeLoadingBlur")
				if strayBlur then strayBlur:Destroy() end
			end)
			loadingOverlayGui = nil
			if loadingBlur == blur then
				loadingBlur = nil
			end
			og = nil
			blur = nil
			INTRO_IMAGE_URL = nil
			INTRO_IMAGE_FILE = nil
			restoreCoreGuiAfterLoading()
		end)
	end

	loadingDismissConn = UserInputService.InputBegan:Connect(function(inp, gp)
		if isDestroyed or loadingDismissed then return end
		if not canDismiss and (os.clock() - blurStartedAt) < 3.0 then return end
		if inp.UserInputType == Enum.UserInputType.MouseButton1
			or inp.UserInputType == Enum.UserInputType.Touch
			or inp.UserInputType == Enum.UserInputType.MouseButton2
			or inp.UserInputType == Enum.UserInputType.Keyboard then
			dismissBlurMode()
		end
	end)

	task.delay(3.0, function()
		if isDestroyed or loadingDismissed then return end
		canDismiss = true
	end)
end

local PREP_SESSION_KEY = "__BurstModePrepDone"

local function startPrepSequenceOnce()
	if _G[PREP_SESSION_KEY] then return end
	_G[PREP_SESSION_KEY] = true
	if isDestroyed or prepRunning then return end
	prepRunning = true
	prepPhase = "STEP1_WAIT_ITEM"
	autoPickupEnabled = true
	prepStartItemCount = countInventoryItems()
	showLoadingOverlay()
	setLoadingBarProgress(0.15)

	task.spawn(function()
		local c1 = player.Character or player.CharacterAdded:Wait()
		local r1 = c1:WaitForChild("HumanoidRootPart", 10)
		teleportToPos(POS_STEP_1, c1, r1)
		setLoadingBarProgress(0.35)

		local deadline1 = os.clock() + 30
		while not isDestroyed and prepPhase == "STEP1_WAIT_ITEM" and os.clock() < deadline1 do
			if countInventoryItems() >= prepStartItemCount + 1 then
				break
			end
			task.wait(0.15)
		end

		if isDestroyed then
			prepRunning = false
			return
		end

		setLoadingBarProgress(0.55)
		prepPhase = "STEP2_WAIT_ITEM"
		autoPickupEnabled = true
		table.clear(promptDebounce)
		local oldChar = player.Character
		forceRespawn()

		local newChar = player.CharacterAdded:Wait()
		if newChar == oldChar then
			newChar = player.CharacterAdded:Wait()
		end
		char = newChar
		local newHum = newChar:WaitForChild("Humanoid", 10)
		local newRoot = newChar:WaitForChild("HumanoidRootPart", 10)
		hum = newHum
		root = newRoot
		local settleDeadline = os.clock() + 3
		while not isDestroyed and os.clock() < settleDeadline do
			if newHum and newHum.Health > 0 and newRoot and newRoot.Parent then
				break
			end
			task.wait(0.1)
		end

		setLoadingBarProgress(0.75)
		prepStep1ItemCount = countInventoryItems()
		autoPickupEnabled = true
		teleportToPos(POS_STEP_2, newChar, newRoot)

		local deadline2 = os.clock() + 30
		while not isDestroyed and prepPhase == "STEP2_WAIT_ITEM" and os.clock() < deadline2 do
			if countInventoryItems() >= prepStep1ItemCount + 1 then
				break
			end
			task.wait(0.15)
		end

		setLoadingBarProgress(0.92)
		autoPickupEnabled = false
		prepPhase = "DONE"
		prepRunning = false
		local finalOldChar = player.Character
		forceRespawn()
		local finalNewChar = player.CharacterAdded:Wait()
		if finalNewChar == finalOldChar then
			finalNewChar = player.CharacterAdded:Wait()
		end
		finalNewChar:WaitForChild("HumanoidRootPart", 8)
		setLoadingBarProgress(1.0)
		task.wait(0.25)
		hideLoadingOverlay()
	end)
end

task.spawn(function()
	while not isDestroyed do
		if autoPickupEnabled then
			local c = char or player.Character
			local r = root or (c and c:FindFirstChild("HumanoidRootPart"))
			if r then
				for _, desc in ipairs(Workspace:GetDescendants()) do
					if desc:IsA("ProximityPrompt") and desc.Enabled then
						local pos = getPromptPosition(desc)
						if pos and (pos - r.Position).Magnitude <= AUTO_PICKUP_RADIUS then
							triggerPromptOnce(desc)
						end
					end
				end
			end
			if prepPhase == "DONE" or (prepPhase == "STEP2_WAIT_ITEM" and countInventoryItems() >= prepStep1ItemCount + 1) then
				autoPickupEnabled = false
			end
		end
		task.wait(AUTO_PICKUP_SCAN_INTERVAL)
	end
end)

local spawnBindCount = 0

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
	if (not isInitialBind) and extraToggleState and (not prepRunning) then
		task.spawn(function()
			if hum then
				local settle = os.clock() + 2
				while not isDestroyed and os.clock() < settle do
					if hum.Health > 0 and root and root.Parent then break end
					task.wait(0.05)
				end
			end
			if not isDestroyed and extraToggleState and (not prepRunning) then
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

if player.Character then bindChar(player.Character) end
track(player.CharacterAdded:Connect(bindChar))
refreshBtn()
syncMenuBtnAndClamp()
task.defer(function()
	if not isDestroyed then
		clampToggleToScreen()
		syncMenuBtnAndClamp()
	end
end)
startPrepSequenceOnce()
