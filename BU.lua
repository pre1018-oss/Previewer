local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local AUTO_PICKUP_RADIUS = 14
local STEP1_PICKUP_RADIUS = 2
local AUTO_PICKUP_SCAN_INTERVAL = 0.15
local POS_STEP_1 = Vector3.new(-124, 79, -93)
local POS_STEP_2 = Vector3.new(-196, 1163, -170)

local INTRO_IMAGE_URL = "https://raw.githubusercontent.com/pre1018-oss/Image-/main/Swift%20roblox.png"
local INTRO_IMAGE_FILE = "intro_swift_roblox.png"
local AU_INTRO_SESSION_KEY = "__BUIntroDone"
local AU_PREP_SESSION_KEY = "__BUPrepDone"
local TOP_DISPLAY_ORDER = 2147483647

local isDestroyed = false
local conns = {}
local savedCoreGuiStates = {}
local loadingOverlayGui = nil
local loadingBlur = nil
local loadingDismissConn = nil
local loadingDismissed = false
local topGuardConn = nil

local char, hum, root = nil, nil, nil
local autoPickupEnabled = false
local prepRunning = false
local prepPhase = "IDLE"
local prepStartItemCount = 0
local prepStep1ItemCount = 0
local promptDebounce = {}

-- Spawn anchor pin during loading (allows explicit TP while preventing getting stuck at POS_STEP_2)
local spawnAnchorPos = nil
local spawnPinEnabled = false
local spawnPinConn = nil
local allowTpOverride = false

local function track(c)
	if c then table.insert(conns, c) end
	return c
end

if _G.__BUCleanup then
	pcall(_G.__BUCleanup)
end
for _, container in ipairs({ playerGui }) do
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("ScreenGui") and child.Name == "BurstModeLoadingOverlay" then
			pcall(function() child:Destroy() end)
		end
	end
end
pcall(function()
	if type(gethui) == "function" then
		local h = gethui()
		if h then
			for _, child in ipairs(h:GetChildren()) do
				if child:IsA("ScreenGui") and child.Name == "BurstModeLoadingOverlay" then
					pcall(function() child:Destroy() end)
				end
			end
		end
	end
end)
local strayBlur = Lighting:FindFirstChild("BurstModeLoadingBlur")
if strayBlur then pcall(function() strayBlur:Destroy() end) end

local function setSpawnPin(enabled, pos)
	if pos then spawnAnchorPos = pos end
	spawnPinEnabled = enabled and (spawnAnchorPos ~= nil)
	if not spawnPinEnabled and spawnPinConn then
		pcall(function() spawnPinConn:Disconnect() end)
		spawnPinConn = nil
		return
	end
	if spawnPinEnabled and not spawnPinConn then
		spawnPinConn = RunService.Heartbeat:Connect(function()
			if isDestroyed or not spawnPinEnabled or not spawnAnchorPos or allowTpOverride then return end
			local c = player.Character or char
			local r = c and c:FindFirstChild("HumanoidRootPart")
			if r and r:IsA("BasePart") then
				if (r.Position - spawnAnchorPos).Magnitude > 14 then
					pcall(function()
						r.AssemblyLinearVelocity = Vector3.zero
						r.AssemblyAngularVelocity = Vector3.zero
						r.CFrame = CFrame.new(spawnAnchorPos + Vector3.new(0, 2, 0))
					end)
				end
			end
		end)
	end
end

_G.__BUCleanup = function()
	isDestroyed = true
	autoPickupEnabled = false
	spawnPinEnabled = false
	if spawnPinConn then pcall(function() spawnPinConn:Disconnect() end); spawnPinConn = nil end
	if topGuardConn then pcall(function() topGuardConn:Disconnect() end); topGuardConn = nil end
	if loadingDismissConn then pcall(function() loadingDismissConn:Disconnect() end); loadingDismissConn = nil end
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	table.clear(conns)
	pcall(function() if loadingOverlayGui and loadingOverlayGui.Parent then loadingOverlayGui:Destroy() end end)
	pcall(function() if loadingBlur and loadingBlur.Parent then loadingBlur:Destroy() end end)
end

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

local function triggerPromptOnce(prompt, bypassDebounce)
	if not autoPickupEnabled or isDestroyed then return false end
	if not prompt or not prompt:IsA("ProximityPrompt") or not prompt.Enabled then return false end
	local now = os.clock()
	if not bypassDebounce and (promptDebounce[prompt] or 0) > now then return false end
	promptDebounce[prompt] = now + 0.45

	local fired = false
	pcall(function()
		if type(fireproximityprompt) == "function" then
			fireproximityprompt(prompt)
			fired = true
		end
	end)
	if fired then return true end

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
		fired = true
	end)
	return fired
end

local function ensureAreaStreamed(pos, timeoutSec)
	pcall(function()
		if Workspace.StreamingEnabled and type(player.RequestStreamAroundAsync) == "function" then
			task.spawn(function()
				pcall(function()
					player:RequestStreamAroundAsync(pos, timeoutSec or 4)
				end)
			end)
		end
	end)
end

local function teleportToPos(pos, targetChar, targetRoot)
	local c = targetChar or char or player.Character
	local r = targetRoot or (c and c:FindFirstChild("HumanoidRootPart"))
	if not c then return end
	allowTpOverride = true
	local targetCF = CFrame.new(pos + Vector3.new(0, 2, 0))
	for _ = 1, 6 do
		if isDestroyed then allowTpOverride = false; return end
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
		task.wait(0.06)
		r = c:FindFirstChild("HumanoidRootPart")
		if r and (r.Position - targetCF.Position).Magnitude <= 6 then
			break
		end
	end
	allowTpOverride = false
end

local function scanAndTriggerPromptsAround(pos, radius, bypassDebounce)
	local found = 0
	for _, desc in ipairs(Workspace:GetDescendants()) do
		if desc:IsA("ProximityPrompt") and desc.Enabled then
			local pPos = getPromptPosition(desc)
			if pPos and (pPos - pos).Magnitude <= radius then
				found += 1
				triggerPromptOnce(desc, bypassDebounce)
			end
		end
	end
	return found
end

local function waitForNewItemAtPosWithTpRefresh(pos, baseCount, phaseName, timeoutSec)
	local deadline = os.clock() + (timeoutSec or 30)
	local lastStream = 0
	local confirmed = false

	while not isDestroyed and prepPhase == phaseName and os.clock() < deadline do
		if countInventoryItems() >= baseCount + 1 then
			task.wait(0.15)
			if countInventoryItems() >= baseCount + 1 then
				confirmed = true
				break
			end
		end

		local c = player.Character or char
		local r = c and c:FindFirstChild("HumanoidRootPart")
		if os.clock() - lastStream >= 1.2 then
			lastStream = os.clock()
			ensureAreaStreamed(pos, 3)
		end

		-- Force-refresh teleport every 0.2s until item is acquired
		teleportToPos(pos, c, r)

		local refPos = (r and r.Position) or pos
		scanAndTriggerPromptsAround(refPos, AUTO_PICKUP_RADIUS + 4, false)
		task.wait(0.2)
	end

	return confirmed or (countInventoryItems() >= baseCount + 1)
end


local function forceRespawn()
	local c = char or player.Character
	local h = hum or (c and c:FindFirstChildOfClass("Humanoid"))
	if h then
		pcall(function()
			h.Health = 0
			h:ChangeState(Enum.HumanoidStateType.Dead)
		end)
	end
	pcall(function()
		if c then c:BreakJoints() end
	end)
end

local function waitForNextCharacter(prevChar)
	local deadline = os.clock() + 12
	while not isDestroyed and os.clock() < deadline do
		local cur = player.Character
		if cur and cur ~= prevChar then
			local h = cur:FindFirstChildOfClass("Humanoid")
			local r = cur:FindFirstChild("HumanoidRootPart")
			if h and r and h.Health > 0 then
				return cur, h, r
			end
		end
		task.wait(0.1)
	end
	local fallback = player.CharacterAdded:Wait()
	return fallback, fallback:WaitForChild("Humanoid", 10), fallback:WaitForChild("HumanoidRootPart", 10)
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
		if ok then savedCoreGuiStates[t] = enabled end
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
		if ok and typeof(container) == "Instance" then return container end
	end
	return game:GetService("CoreGui")
end

local function attachTopmostParent(og)
	if topGuardConn then pcall(function() topGuardConn:Disconnect() end); topGuardConn = nil end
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
		if ok and guiObj.Parent == topContainer then return end
		local okCore = pcall(function() guiObj.Parent = game:GetService("CoreGui") end)
		if okCore and guiObj.Parent == game:GetService("CoreGui") then return end
		if guiObj.Parent ~= playerGui then guiObj.Parent = playerGui end
	end
	place(og)
	topGuardConn = RunService.RenderStepped:Connect(function()
		if not og or not og.Parent then return end
		if og.DisplayOrder ~= TOP_DISPLAY_ORDER then og.DisplayOrder = TOP_DISPLAY_ORDER end
		local topContainer = getTopGuiContainer()
		if og.Parent ~= topContainer then pcall(function() og.Parent = topContainer end) end
	end)
end

local function setLoadingBarProgress(p)
	local og = loadingOverlayGui
	if not (og and og.Parent) then return end
	local barBg = og:FindFirstChild("MacLoadingBarBg")
	local barFill = barBg and barBg:FindFirstChild("MacLoadingBarFill")
	if barFill and barFill:IsA("Frame") then
		TweenService:Create(barFill, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromScale(math.clamp(p, 0, 1), 1),
		}):Play()
	end
end

local function showLoadingOverlay()
	if loadingOverlayGui then return end
	hideCoreGuiForLoading()
	local og = Instance.new("ScreenGui")
	og.Name = "BurstModeLoadingOverlay"
	og.ResetOnSpawn = false
	og.IgnoreGuiInset = true
	og.DisplayOrder = TOP_DISPLAY_ORDER
	og.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	loadingOverlayGui = og
	attachTopmostParent(og)

	local blackBg = Instance.new("Frame")
	blackBg.Name = "BlackScreen"
	blackBg.Size = UDim2.fromScale(1, 1)
	blackBg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
	blackBg.BorderSizePixel = 0
	blackBg.Active = true
	blackBg.ZIndex = 200
	blackBg.Parent = og

	local displayName = (player.DisplayName and player.DisplayName ~= "") and player.DisplayName or player.Name
	local label = Instance.new("TextLabel")
	label.Name = "GreetingLabel"
	label.Size = UDim2.new(1, -40, 0, 76)
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.new(0.5, 0, 0.5, -14)
	label.BackgroundTransparency = 1
	label.RichText = true
	label.Text = string.format("Hello, <b>%s</b>.", displayName)
	label.TextColor3 = Color3.fromRGB(255, 255, 255)
	label.TextSize = 36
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
	subLabel.TextSize = 19
	subLabel.Font = Enum.Font.Gotham
	subLabel.TextTransparency = 1
	subLabel.ZIndex = 210
	subLabel.Parent = og

	local introImg = Instance.new("ImageLabel")
	introImg.Name = "IntroImage"
	introImg.AnchorPoint = Vector2.new(0.5, 0.5)
	introImg.Position = UDim2.new(0.5, 0, 0.42, 0)
	introImg.Size = UDim2.fromScale(0.78, 0.78)
	introImg.BackgroundTransparency = 1
	introImg.ScaleType = Enum.ScaleType.Fit
	introImg.ZIndex = 220
	introImg.Parent = og
	Instance.new("UIAspectRatioConstraint", introImg).AspectRatio = 1

	local barBg = Instance.new("Frame")
	barBg.Name = "MacLoadingBarBg"
	barBg.AnchorPoint = Vector2.new(0.5, 0.5)
	barBg.Position = UDim2.new(0.5, 0, 0.76, 0)
	barBg.Size = UDim2.new(0.22, 0, 0, 3)
	barBg.BackgroundColor3 = Color3.fromRGB(58, 58, 62)
	barBg.BorderSizePixel = 0
	barBg.ZIndex = 220
	barBg.Parent = og
	local barFill = Instance.new("Frame")
	barFill.Name = "MacLoadingBarFill"
	barFill.Size = UDim2.fromScale(0.08, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	barFill.BorderSizePixel = 0
	barFill.ZIndex = 230
	barFill.Parent = barBg

	task.spawn(function()
		local req = (typeof(request) == "function" and request)
			or (typeof(http_request) == "function" and http_request)
			or (syn and syn.request)
		if not req or typeof(writefile) ~= "function" or typeof(getcustomasset) ~= "function" then return end
		local ok, res = pcall(function() return req({ Url = INTRO_IMAGE_URL, Method = "GET" }) end)
		if not ok or not res or res.StatusCode ~= 200 or not res.Body then return end
		if not pcall(function() writefile(INTRO_IMAGE_FILE, res.Body) end) then return end
		local assetOk, assetId = pcall(function() return getcustomasset(INTRO_IMAGE_FILE) end)
		if assetOk and assetId and introImg and introImg.Parent and not loadingDismissed then
			introImg.Image = assetId
		end
	end)
end

local function hideLoadingOverlay()
	setSpawnPin(false)
	local og = loadingOverlayGui
	loadingOverlayGui = nil
	loadingDismissed = false
	if topGuardConn then pcall(function() topGuardConn:Disconnect() end); topGuardConn = nil end
	if loadingDismissConn then pcall(function() loadingDismissConn:Disconnect() end); loadingDismissConn = nil end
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

	local blur = Lighting:FindFirstChild("BurstModeLoadingBlur") or Instance.new("BlurEffect")
	blur.Name = "BurstModeLoadingBlur"
	blur.Size = 0
	blur.Parent = Lighting
	loadingBlur = blur

	if barFill and barFill:IsA("Frame") then
		local t = TweenService:Create(barFill, TweenInfo.new(0.25), { Size = UDim2.fromScale(1, 1) })
		t:Play(); t.Completed:Wait()
	end
	local transInfo = TweenInfo.new(0.45)
	if introImg then TweenService:Create(introImg, transInfo, { ImageTransparency = 1 }):Play() end
	if barBg then TweenService:Create(barBg, transInfo, { BackgroundTransparency = 1 }):Play() end
	if barFill then TweenService:Create(barFill, transInfo, { BackgroundTransparency = 1 }):Play() end
	task.wait(0.8)

	if blackBg then
		blackBg.BackgroundColor3 = Color3.fromRGB(11, 11, 13)
		-- 30% darker blur overlay (0.33 -> ~0.23 transparency)
		TweenService:Create(blackBg, transInfo, { BackgroundTransparency = 0.23 }):Play()
	end
	TweenService:Create(blur, transInfo, { Size = 56 }):Play()
	if greetingLabel then TweenService:Create(greetingLabel, transInfo, { TextTransparency = 0 }):Play() end
	if subLabel then TweenService:Create(subLabel, transInfo, { TextTransparency = 0 }):Play() end

	local lastTapClock = 0
	local DOUBLE_TAP_WINDOW = 0.35

	local function dismissBlurMode()
		if loadingDismissed then return end
		loadingDismissed = true
		if loadingDismissConn then pcall(function() loadingDismissConn:Disconnect() end); loadingDismissConn = nil end
		local fadeInfo = TweenInfo.new(0.55)
		local lastTween = blackBg and TweenService:Create(blackBg, fadeInfo, { BackgroundTransparency = 1 })
		if lastTween then lastTween:Play() end
		if greetingLabel then TweenService:Create(greetingLabel, fadeInfo, { TextTransparency = 1 }):Play() end
		if subLabel then TweenService:Create(subLabel, fadeInfo, { TextTransparency = 1 }):Play() end
		local blurOut = blur and TweenService:Create(blur, fadeInfo, { Size = 0 })
		if blurOut then blurOut:Play() end
		task.spawn(function()
			if lastTween then lastTween.Completed:Wait() elseif blurOut then blurOut.Completed:Wait() end
			pcall(function() if og then og:Destroy() end end)
			pcall(function() if blur then blur:Destroy() end end)
			loadingOverlayGui = nil
			loadingBlur = nil
			restoreCoreGuiAfterLoading()
		end)
	end

	-- Dismiss immediately on double-tap anywhere on screen (no 3s delay)
	loadingDismissConn = UserInputService.InputBegan:Connect(function(inp)
		if isDestroyed or loadingDismissed then return end
		if inp.UserInputType == Enum.UserInputType.MouseButton1
			or inp.UserInputType == Enum.UserInputType.Touch
			or inp.UserInputType == Enum.UserInputType.MouseButton2 then
			local now = os.clock()
			if (now - lastTapClock) <= DOUBLE_TAP_WINDOW then
				lastTapClock = 0
				dismissBlurMode()
			else
				lastTapClock = now
			end
		end
	end)
end

local function startPrepSequenceOnce()
	if _G[AU_PREP_SESSION_KEY] then return end
	_G[AU_PREP_SESSION_KEY] = true
	if isDestroyed or prepRunning then return end
	prepRunning = true
	prepPhase = "STEP1_WAIT_ITEM"
	autoPickupEnabled = true
	prepStartItemCount = countInventoryItems()
	showLoadingOverlay()
	setLoadingBarProgress(0.15)

	task.spawn(function()
		local c0 = player.Character or player.CharacterAdded:Wait()
		local r0 = c0:WaitForChild("HumanoidRootPart", 10)
		local spawnPos = r0 and r0.Position or POS_STEP_1
		setSpawnPin(true, spawnPos)

		-- Step 1: Teleport & strictly confirm item acquisition before moving on
		teleportToPos(POS_STEP_1, c0, r0)
		setLoadingBarProgress(0.35)

		local step1Acquired = false
		local deadline1 = os.clock() + 30
		while not isDestroyed and prepPhase == "STEP1_WAIT_ITEM" and os.clock() < deadline1 do
			local curC = player.Character or c0
			local curR = curC and curC:FindFirstChild("HumanoidRootPart")
			teleportToPos(POS_STEP_1, curC, curR)
			scanAndTriggerPromptsAround(POS_STEP_1, AUTO_PICKUP_RADIUS + 4, true)
			if countInventoryItems() >= prepStartItemCount + 1 then
				task.wait(0.25)
				if countInventoryItems() >= prepStartItemCount + 1 then
					step1Acquired = true
					break
				end
			end
			task.wait(0.2)
		end
		if isDestroyed then setSpawnPin(false); prepRunning = false; return end

		-- Return to spawn after Step 1
		setLoadingBarProgress(0.55)
		teleportToPos(spawnPos, player.Character or c0, root)

		-- Step 2: Refresh TP every 0.2s; if not acquired within 5s, fallback to respawn -> acquire -> respawn
		prepPhase = "STEP2_WAIT_ITEM"
		autoPickupEnabled = true
		table.clear(promptDebounce)
		prepStep1ItemCount = countInventoryItems()
		setLoadingBarProgress(0.75)

		local curC2 = player.Character or c0
		local curR2 = curC2 and curC2:FindFirstChild("HumanoidRootPart")
		teleportToPos(POS_STEP_2, curC2, curR2)

		local step2Acquired = waitForNewItemAtPosWithTpRefresh(POS_STEP_2, prepStep1ItemCount, "STEP2_WAIT_ITEM", 5)
		if not step2Acquired and not isDestroyed then
			local oldChar = player.Character
			forceRespawn()
			local rChar, rHum, rRoot = waitForNextCharacter(oldChar)
			char, hum, root = rChar, rHum, rRoot
			teleportToPos(POS_STEP_2, rChar, rRoot)
			step2Acquired = waitForNewItemAtPosWithTpRefresh(POS_STEP_2, prepStep1ItemCount, "STEP2_WAIT_ITEM", 25)
			local finalOldChar = player.Character
			forceRespawn()
			local fChar, fHum, fRoot = waitForNextCharacter(finalOldChar)
			char, hum, root = fChar, fHum, fRoot
			if fRoot and fRoot:IsA("BasePart") then
				spawnPos = fRoot.Position
				setSpawnPin(true, spawnPos)
			end
		end

		-- Return to spawn, wait 1s, then exit blackout/blur mode
		setLoadingBarProgress(0.92)
		autoPickupEnabled = false
		prepPhase = "DONE"
		prepRunning = false
		teleportToPos(spawnPos, player.Character or c0, root)
		setLoadingBarProgress(1.0)
		task.wait(1.0)
		hideLoadingOverlay()
	end)
end

task.spawn(function()
	while not isDestroyed do
		if autoPickupEnabled then
			local c = char or player.Character
			local r = root or (c and c:FindFirstChild("HumanoidRootPart"))
			if r then
				local scanRadius = (prepPhase == "STEP1_WAIT_ITEM") and STEP1_PICKUP_RADIUS or AUTO_PICKUP_RADIUS
				scanAndTriggerPromptsAround(r.Position, scanRadius, false)
			end
			if prepPhase == "DONE" or (prepPhase == "STEP2_WAIT_ITEM" and countInventoryItems() >= prepStep1ItemCount + 1) then
				autoPickupEnabled = false
			end
		end
		task.wait(AUTO_PICKUP_SCAN_INTERVAL)
	end
end)


-- Easter Egg: Jump-hold ramp (+10% every 0.5s after 5s) & Jump+Move speed buff
local jumpHoldStart = nil
local jumpLastStepClock = 0
local jumpRampStacks = 0
local baseJumpPower = nil
local baseWalkSpeed = nil
local speedBuffActive = false
local speedBuffStart = 0
local speedBuffWasMoving = false
local lastJumpTriggerClock = 0

local function captureBaseStats(h)
	if not h then return end
	if not baseJumpPower then
		pcall(function()
			h.UseJumpPower = true
			baseJumpPower = (h.JumpPower > 0) and h.JumpPower or 50
		end)
	end
	if not baseWalkSpeed then
		pcall(function()
			baseWalkSpeed = (h.WalkSpeed > 0) and h.WalkSpeed or 16
		end)
	end
end

local function resetJumpRamp(h)
	jumpHoldStart = nil
	jumpLastStepClock = 0
	jumpRampStacks = 0
	if h and baseJumpPower then
		pcall(function()
			h.UseJumpPower = true
			h.JumpPower = baseJumpPower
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
		captureBaseStats(h)
		if not jumpHoldStart then
			jumpHoldStart = os.clock()
			jumpLastStepClock = jumpHoldStart
			jumpRampStacks = 0
		end
		lastJumpTriggerClock = os.clock()
		if h and h.MoveDirection.Magnitude > 0.05 then
			speedBuffActive = true
			speedBuffStart = os.clock()
			speedBuffWasMoving = true
		end
	end
end))

track(UserInputService.InputEnded:Connect(function(inp)
	if isDestroyed then return end
	if inp.KeyCode == Enum.KeyCode.Space then
		local c = player.Character or char
		local h = c and c:FindFirstChildOfClass("Humanoid")
		resetJumpRamp(h)
	end
end))

track(RunService.Heartbeat:Connect(function()
	if isDestroyed then return end
	local c = player.Character or char
	local h = c and c:FindFirstChildOfClass("Humanoid")
	if not h or h.Health <= 0 then
		resetJumpRamp(nil)
		resetSpeedBuff(nil)
		baseJumpPower = nil
		baseWalkSpeed = nil
		return
	end
	captureBaseStats(h)

	local now = os.clock()
	local isSpaceDown = UserInputService:IsKeyDown(Enum.KeyCode.Space)
	if isSpaceDown then
		if not jumpHoldStart then
			jumpHoldStart = now
			jumpLastStepClock = now
			jumpRampStacks = 0
		end
		local heldSec = now - jumpHoldStart
		if heldSec >= 5.0 and (now - jumpLastStepClock) >= 0.5 then
			jumpLastStepClock = now
			jumpRampStacks += 1
			local mult = 1 + (0.10 * jumpRampStacks)
			pcall(function()
				h.UseJumpPower = true
				h.JumpPower = (baseJumpPower or 50) * mult
			end)
		end
	elseif jumpHoldStart then
		resetJumpRamp(h)
	end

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


-- Slow-fall loop: only active when falling without jump key held / jumping
local SLOW_FALL_MAX_SPEED = -22
local slowFallActive = false
track(RunService.Heartbeat:Connect(function()
	if isDestroyed then return end
	local c = player.Character or char
	local h = c and c:FindFirstChildOfClass("Humanoid")
	local r = c and c:FindFirstChild("HumanoidRootPart")
	if not h or not r or not r:IsA("BasePart") or h.Health <= 0 then
		slowFallActive = false
		return
	end
	local state = h:GetState()
	local isSpaceDown = UserInputService:IsKeyDown(Enum.KeyCode.Space)
	local isJumping = (state == Enum.HumanoidStateType.Jumping)
	local isFreefallFalling = (state == Enum.HumanoidStateType.Freefall) and (r.AssemblyLinearVelocity.Y < -2)
	if isFreefallFalling and not isSpaceDown and not isJumping then
		slowFallActive = true
		if r.AssemblyLinearVelocity.Y < SLOW_FALL_MAX_SPEED then
			pcall(function()
				r.AssemblyLinearVelocity = Vector3.new(
					r.AssemblyLinearVelocity.X,
					SLOW_FALL_MAX_SPEED,
					r.AssemblyLinearVelocity.Z
				)
			end)
		end
	else
		slowFallActive = false
	end
end))

local function bindChar(c)
	char = c
	hum = c and c:WaitForChild("Humanoid", 10) or nil
	root = c and c:WaitForChild("HumanoidRootPart", 10) or nil
	if spawnPinEnabled and spawnAnchorPos and root and root:IsA("BasePart") then
		spawnAnchorPos = root.Position
	end
end
if player.Character then bindChar(player.Character) end
track(player.CharacterAdded:Connect(bindChar))

if _G[AU_INTRO_SESSION_KEY] then return end
_G[AU_INTRO_SESSION_KEY] = true
startPrepSequenceOnce()
