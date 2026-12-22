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
local AUTO_PICKUP_SCAN_INTERVAL = 0.15
local POS_STEP_1 = Vector3.new(-124, 79, -93)
local POS_STEP_2 = Vector3.new(-196, 1163, -170)

local INTRO_IMAGE_URL = "https://raw.githubusercontent.com/pre1018-oss/Image-/main/Swift%20roblox.png"
local INTRO_IMAGE_FILE = "intro_swift_roblox.png"
local AU_INTRO_SESSION_KEY = "__AUIntroDone"
local AU_PREP_SESSION_KEY = "__AUPrepDone"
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

local function track(c)
	if c then table.insert(conns, c) end
	return c
end

if _G.__AUCleanup then
	pcall(_G.__AUCleanup)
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

_G.__AUCleanup = function()
	isDestroyed = true
	autoPickupEnabled = false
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
			return req({ Url = INTRO_IMAGE_URL, Method = "GET" })
		end)
		if not ok or not res or res.StatusCode ~= 200 or not res.Body then
			return
		end
		if not pcall(function() writefile(INTRO_IMAGE_FILE, res.Body) end) then return end
		local assetOk, assetId = pcall(function() return getcustomasset(INTRO_IMAGE_FILE) end)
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

	local blur = Lighting:FindFirstChild("BurstModeLoadingBlur")
	if not blur then
		blur = Instance.new("BlurEffect")
		blur.Name = "BurstModeLoadingBlur"
		blur.Size = 0
		blur.Parent = Lighting
	end
	loadingBlur = blur

	if barFill and barFill:IsA("Frame") then
		local finishBar = TweenService:Create(barFill, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromScale(1, 1) })
		finishBar:Play()
		finishBar.Completed:Wait()
	end

	local transInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local barFadeInfo = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	if introImg and introImg:IsA("ImageLabel") then TweenService:Create(introImg, barFadeInfo, { ImageTransparency = 1 }):Play() end
	if barBg and barBg:IsA("Frame") then TweenService:Create(barBg, barFadeInfo, { BackgroundTransparency = 1 }):Play() end
	if barFill and barFill:IsA("Frame") then TweenService:Create(barFill, barFadeInfo, { BackgroundTransparency = 1 }):Play() end
	task.wait(0.8)

	if blackBg and blackBg:IsA("Frame") then
		blackBg.BackgroundColor3 = Color3.fromRGB(16, 16, 18)
		TweenService:Create(blackBg, transInfo, { BackgroundTransparency = 0.33 }):Play()
	end
	TweenService:Create(blur, transInfo, { Size = 130 }):Play()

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
		if loadingDismissConn then pcall(function() loadingDismissConn:Disconnect() end); loadingDismissConn = nil end
		local fadeInfo = TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
		local lastTween = nil
		if blackBg and blackBg.Parent and blackBg:IsA("Frame") then
			lastTween = TweenService:Create(blackBg, fadeInfo, { BackgroundTransparency = 1 })
			lastTween:Play()
		end
		if greetingLabel and greetingLabel.Parent and greetingLabel:IsA("TextLabel") then
			local t = TweenService:Create(greetingLabel, fadeInfo, { TextTransparency = 1 })
			t:Play(); lastTween = t
		end
		if subLabel and subLabel.Parent and subLabel:IsA("TextLabel") then
			local t = TweenService:Create(subLabel, fadeInfo, { TextTransparency = 1 })
			t:Play(); lastTween = t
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
			if lastTween then lastTween.Completed:Wait() elseif blurOut then blurOut.Completed:Wait() end
			pcall(function()
				if og then
					for _, d in ipairs(og:GetDescendants()) do
						if d:IsA("ImageLabel") then d.Image = ""; d.ImageContent = Content.none end
						pcall(function() d:Destroy() end)
					end
					og:Destroy()
				end
			end)
			pcall(function() if blur then blur.Enabled = false; blur:Destroy() end end)
			pcall(function() local s = Lighting:FindFirstChild("BurstModeLoadingBlur"); if s then s:Destroy() end end)
			loadingOverlayGui = nil
			if loadingBlur == blur then loadingBlur = nil end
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
		local c1 = player.Character or player.CharacterAdded:Wait()
		local r1 = c1:WaitForChild("HumanoidRootPart", 10)
		teleportToPos(POS_STEP_1, c1, r1)
		setLoadingBarProgress(0.35)

		local deadline1 = os.clock() + 30
		while not isDestroyed and prepPhase == "STEP1_WAIT_ITEM" and os.clock() < deadline1 do
			if countInventoryItems() >= prepStartItemCount + 1 then break end
			task.wait(0.15)
		end
		if isDestroyed then prepRunning = false; return end

		setLoadingBarProgress(0.55)
		prepPhase = "STEP2_WAIT_ITEM"
		autoPickupEnabled = true
		table.clear(promptDebounce)
		local oldChar = player.Character
		forceRespawn()

		local newChar = player.CharacterAdded:Wait()
		if newChar == oldChar then newChar = player.CharacterAdded:Wait() end
		char = newChar
		local newHum = newChar:WaitForChild("Humanoid", 10)
		local newRoot = newChar:WaitForChild("HumanoidRootPart", 10)
		hum = newHum; root = newRoot
		local settleDeadline = os.clock() + 3
		while not isDestroyed and os.clock() < settleDeadline do
			if newHum and newHum.Health > 0 and newRoot and newRoot.Parent then break end
			task.wait(0.1)
		end

		setLoadingBarProgress(0.75)
		prepStep1ItemCount = countInventoryItems()
		autoPickupEnabled = true
		teleportToPos(POS_STEP_2, newChar, newRoot)

		local deadline2 = os.clock() + 30
		while not isDestroyed and prepPhase == "STEP2_WAIT_ITEM" and os.clock() < deadline2 do
			if countInventoryItems() >= prepStep1ItemCount + 1 then break end
			task.wait(0.15)
		end

		setLoadingBarProgress(0.92)
		autoPickupEnabled = false
		prepPhase = "DONE"
		prepRunning = false
		local finalOldChar = player.Character
		forceRespawn()
		local finalNewChar = player.CharacterAdded:Wait()
		if finalNewChar == finalOldChar then finalNewChar = player.CharacterAdded:Wait() end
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

local function bindChar(c)
	char = c
	hum = c and c:WaitForChild("Humanoid", 10) or nil
	root = c and c:WaitForChild("HumanoidRootPart", 10) or nil
end
if player.Character then bindChar(player.Character) end
track(player.CharacterAdded:Connect(bindChar))

if _G[AU_INTRO_SESSION_KEY] then return end
_G[AU_INTRO_SESSION_KEY] = true
startPrepSequenceOnce()
