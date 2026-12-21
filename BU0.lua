local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local backpack = player:WaitForChild("Backpack")
local playerGui = player:WaitForChild("PlayerGui")

local BASE_DETECT_RANGE = 5
local KILL_BURST_COUNT = 3
local KILL_BURST_INTERVAL = 0.055
local KILL_HOLD_SEC = 0.35

local C_AT_BG = Color3.fromRGB(28, 28, 30)
local C_AT_RING_OUTER = Color3.fromRGB(255, 255, 255)
local C_AT_RING_MID = Color3.fromRGB(205, 205, 210)
local C_AT_CORE_OFF = Color3.fromRGB(235, 235, 240)
local C_AT_CORE_ON = Color3.fromRGB(255, 255, 255)
local C_AT_LOCK_STROKE = Color3.fromRGB(255, 159, 10)

local TOGGLE_DIAMETER = 56 -- 기존 토글 높이(28)의 2배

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
local posLocked = false
local lockedTool, lastToolName, swappingTool = nil, nil, false

local gui = Instance.new("ScreenGui")
gui.Name = "BurstOnlyGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
pcall(function() gui.IgnoreGuiInset = true end)
gui.Parent = playerGui

-- 애플 어시스티드 터치(AssistiveTouch) 스타일 원형 베이스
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

-- 동심원 1 (외곽 링)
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

-- 동심원 2 (중간 링)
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

-- 동심원 3 (중앙 코어)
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

local function invertColor(c)
	return Color3.new(1 - c.R, 1 - c.G, 1 - c.B)
end

local function refreshBtn()
	if isDestroyed then return end
	clampToggleToScreen()
	burstBtn.Text = ""
	if autoAttack then
		-- ON: 기본 어시스티드 터치 색상을 그대로 반전
		burstBtn.BackgroundColor3 = invertColor(C_AT_BG)
		burstBtn.BackgroundTransparency = 0.15
		ringOuter.BackgroundColor3 = invertColor(C_AT_RING_OUTER)
		ringOuter.BackgroundTransparency = 0.55
		ringMid.BackgroundColor3 = invertColor(C_AT_RING_MID)
		ringMid.BackgroundTransparency = 0.35
		ringCore.BackgroundColor3 = invertColor(C_AT_CORE_OFF)
		ringCore.BackgroundTransparency = 0.05
	else
		-- OFF: 기본 어시스티드 터치 색상
		burstBtn.BackgroundColor3 = C_AT_BG
		burstBtn.BackgroundTransparency = 0.28
		ringOuter.BackgroundColor3 = C_AT_RING_OUTER
		ringOuter.BackgroundTransparency = 0.78
		ringMid.BackgroundColor3 = C_AT_RING_MID
		ringMid.BackgroundTransparency = 0.55
		ringCore.BackgroundColor3 = C_AT_CORE_OFF
		ringCore.BackgroundTransparency = 0.12
	end
	if posLocked then
		btnStroke.Color = C_AT_LOCK_STROKE
		btnStroke.Transparency = 0.1
		btnStroke.Thickness = 2.5
	else
		local baseStroke = autoAttack and invertColor(C_AT_RING_OUTER) or C_AT_RING_OUTER
		btnStroke.Color = baseStroke
		btnStroke.Transparency = 0.65
		btnStroke.Thickness = 1.5
	end
end

-- 화면 이탈 방지 (ViewportSize 기반 클램프)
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
		if op ~= player and op.Character then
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
	hbConn = RunService.Heartbeat:Connect(function()
		if isDestroyed or not autoAttack or burstRunning then return end
		local activeTool = findAttackTool()
		if not activeTool then return end
		lockedTool = activeTool
		fireSingleAttack(activeTool)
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
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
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
			dragging = not posLocked

			-- 0.35초 홀드: 활성화 상태에서 3연타 버스트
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
			if dragging and not posLocked and moved then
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
		-- 3초 위치고정이나 0.35초 버스트, 드래그가 아니면 탭으로 ON/OFF 토글
		if holdFired or moved then return end
		setAutoAtk(not autoAttack)
	end))
end

track(UserInputService.InputBegan:Connect(function(inp, gp)
	if isDestroyed or gp then return end
	if inp.KeyCode == Enum.KeyCode.R then
		setAutoAtk(not autoAttack)
	elseif inp.KeyCode == Enum.KeyCode.L then
		posLocked = not posLocked
		refreshBtn()
	end
end))

local function bindChar(c)
	if isDestroyed then return end
	for _, x in ipairs(charConns) do pcall(function() x:Disconnect() end) end
	table.clear(charConns)
	lockedTool = nil
	burstRunning = false
	char = c
	hum = c:WaitForChild("Humanoid", 10)
	root = c:WaitForChild("HumanoidRootPart", 10)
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

if player.Character then bindChar(player.Character) end
track(player.CharacterAdded:Connect(bindChar))
refreshBtn()
