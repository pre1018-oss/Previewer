-- Patch: AT | Auto Tool Swapper (Simple ON/OFF Core Toggle + Hold-to-Drag + Clamp + 1s Auto-Refresh Cache Cleanup)
-- Integrated with AT4 Mode 2 (runs strictly when MODE2 is ON; otherwise preserves original AT behavior)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local backpack = player:WaitForChild("Backpack")
local playerGui = player:WaitForChild("PlayerGui")

local PATCH_NAME = "AT"
local FIXED_SLOT_1_NAME = "Banana Peel"
local FIXED_SLOT_1_CLASS = "Tool"
local FIXED_SLOT_2_NAME = "Bat"
local FIXED_SLOT_2_CLASS = "Tool"

local PRIMARY_DETECT_RANGE = 3.9
local BURST_DETECT_RANGE = 3.0
local PRIMARY_ATTACK_INTERVAL = 0.2
local BURST_SPAM_INTERVAL = 0 -- 0 = Heartbeat full speed
local BURST_COOLDOWN = 5.0
local BURST_MAX_WINDOW = 0.65

local FAIL_STREAK_LIMIT = 6
local NO_FEEDBACK_WINDOW = 0.35
local TARGET_HP_STALE_WINDOW = 0.45

local TOGGLE_DIAMETER = 56
local ANCHOR_BAR_HEIGHT = 18
local ANCHOR_BAR_GAP = 5
local MODE2_BUTTON_HEIGHT = 18
local MODE2_BUTTON_GAP = 4
local ANCHOR_DRIFT_STUDS = 6
local MARGIN = 4
local MOVE_HOLD_SEC = 0.35
local DOUBLE_TAP_WINDOW = 0.45
local MISSING_RETRY_INTERVAL = 1.0

-- Integrated DoorButton Preset (Workspace.!!!!22.!.Code door.Open)
local PRESET_TARGET_NAME = "Open"
local PRESET_TARGET_POS = Vector3.new(-173.10, 80.52, -126.13)
local PRESET_CHAR_CFRAME = CFrame.new(-174.13, 79.23, -126.19) * CFrame.Angles(-0.000, -1.542, 0.000)
local PRESET_CAM_CFRAME = CFrame.new(-174.62, 80.78, -126.17) * CFrame.Angles(-0.099, -1.542, 0.000)
local NO_PLAYER_DETECT_TIMEOUT = 13.0
local PRESET_RETURN_DELAY = 1.0
local PRESET_ALIGN_WAIT = 0.12

-- Mode 2 Config (only active when mode2Enabled == true)
local MODE2_DETECT_RANGE = 15.0
local MODE2_HITBOX_SIZE = 15.0
local MODE2_CARPET_CONFIRM_WAIT_SEC = 0.12
local MODE2_REMOUNT_DELAY_SEC = 0.15
local MODE2_REHIT_GRACE_SEC = 1.00
local MODE2_SWAP_GUARD_SEC = 0.10
local MODE2_ITEMS = {
	carpet = { name = "Golden Carpet",   className = "Tool", toolTip = "",           cooldown = 0,  isMount = true },
	bat    = { name = "Bat",             className = "Tool", toolTip = "Batter Up!", cooldown = 8.5, isMount = false },
	s67    = { name = "67 Slap",         className = "Tool", toolTip = "Slap",       cooldown = 7, isMount = false },
	bh     = { name = "Black Hole Slap", className = "Tool", toolTip = "Slap",       cooldown = 15, isMount = false },
	slap   = { name = "Slap Hand",       className = "Tool", toolTip = "",           cooldown = 15, isMount = false },
}
local MODE2_ATTACK_ORDER = { "s67", "bat", "bh", "slap" }

local C_AT_BG = Color3.fromRGB(28, 28, 30)
local C_AT_RING_OUTER = Color3.fromRGB(255, 255, 255)
local C_AT_RING_MID = Color3.fromRGB(205, 205, 210)
local C_AT_CORE_OFF = Color3.fromRGB(235, 235, 240)
local C_AT_CORE_ON = Color3.fromRGB(255, 255, 255)

local function invertColor(c)
	return Color3.new(1 - c.R, 1 - c.G, 1 - c.B)
end

if _G.__AT_Cleanup then
	pcall(_G.__AT_Cleanup)
end
if _G.__AT2_Cleanup then
	pcall(_G.__AT2_Cleanup)
end
if _G.__AT4_Cleanup then
	pcall(_G.__AT4_Cleanup)
end

local isDestroyed = false
local running = false
local mode2Enabled = false
local burstModeActive = false
local burstStartedAt = 0
local burstSeq = 0

local doorWatchEnabled = false
local noPlayerSince = nil
local doorTriggerBusy = false

local lastPrimaryTick = 0
local lastBurstTick = -BURST_COOLDOWN
local lastBurstSpamTick = 0
local lastScanTick = 0

local cachedTool1 = nil
local cachedTool2 = nil
local hasBatAvailable = false
local cacheCleanedAfterEquip = false
local missingRefreshTask = nil

local anchorEnabled = false
local anchorCFrame = nil

local failStreak = 0
local lastFeedbackAt = 0
local observedTargetUserId = nil
local observedTargetHp = nil
local lastHpChangeAt = 0

-- Mode 2 state (isolated)
local m2LastHitAt = { s67 = -1e9, bat = -1e9, bh = -1e9, slap = -1e9 }
local m2HitByTarget = {}
local m2GlobalLastHitAt = -1e9
local m2AttrWatchers = {}
local m2OriginalHitboxes = {}
local m2WasMountedCarpet = false
local m2ManualUnequipArmed = false
local m2PendingHitConfirm = nil
local m2CarpetLostHitOnly = false -- true when carpet was lost/unmountable -> hit-only mode (no tool swap), until remounted
local m2TargetLockedUid = nil -- lock to one target until 1 hit + carpet remount cycle completes
local m2TargetLockExpiresAt = 0
local m2LastRemountTry = 0
local m2LastHitboxSyncAt = 0
local m2NoclipActive = false
local m2NoclipUntil = 0
local m2SavedCollisions = {}
local m2LastSwapAt = 0
local m2SwapBusy = false

local hbConn = nil
local conns = {}
local feedbackConns = {}
local targetHighlight = nil
local highlightedChar = nil

local function track(c)
	if c then table.insert(conns, c) end
	return c
end

local function clearFeedbackConns()
	for _, c in ipairs(feedbackConns) do
		pcall(function() c:Disconnect() end)
	end
	table.clear(feedbackConns)
end

local function resetNoPlayerTimer(now)
	noPlayerSince = now or os.clock()
end

local function syncDoorWatchWithBurst(isBurstOn)
	if isBurstOn then
		doorWatchEnabled = true
		if not noPlayerSince then
			noPlayerSince = os.clock()
		end
	else
		doorTriggerBusy = false
	end
end

local function disarmDoorWatch()
	doorWatchEnabled = false
	noPlayerSince = nil
	doorTriggerBusy = false
end

local function getCharParts()
	local c = player.Character
	if not c then return nil, nil, nil end
	return c, c:FindFirstChildOfClass("Humanoid"), c:FindFirstChild("HumanoidRootPart")
end

local function getTargetPartForPlayer(op)
	local tChar = op and op.Character
	if not tChar then return nil end
	return tChar:FindFirstChild("HumanoidRootPart")
		or tChar:FindFirstChild("UpperTorso")
		or tChar:FindFirstChild("Torso")
		or tChar:FindFirstChild("Head")
		or tChar:FindFirstChildWhichIsA("BasePart", true)
end

local function clearTargetHighlight()
	if targetHighlight then
		pcall(function() targetHighlight:Destroy() end)
		targetHighlight = nil
	end
	highlightedChar = nil
end

local function setTargetHighlight(op)
	local tChar = op and op.Character
	if not tChar or not tChar.Parent then
		clearTargetHighlight()
		return
	end
	if highlightedChar == tChar and targetHighlight and targetHighlight.Parent then
		return
	end
	clearTargetHighlight()
	local hl = Instance.new("Highlight")
	hl.Name = "AT_TargetHighlight"
	hl.Adornee = tChar
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = Color3.fromRGB(255, 110, 110)
	hl.FillTransparency = 0.72
	hl.OutlineColor = Color3.fromRGB(255, 140, 140)
	hl.OutlineTransparency = 0.35
	hl.Parent = tChar
	targetHighlight = hl
	highlightedChar = tChar
end

local function findToolInContainers(toolName, expectedClass)
	if not toolName or toolName == "" then return nil end
	local char = player.Character
	local bp = player:FindFirstChild("Backpack") or backpack
	if char then
		local item = char:FindFirstChild(toolName)
		if item and item:IsA(expectedClass) then return item end
	end
	if bp then
		local item = bp:FindFirstChild(toolName)
		if item and item:IsA(expectedClass) then return item end
	end
	return nil
end

local function cleanupLegacyCacheOnce()
	if cacheCleanedAfterEquip then return end
	cacheCleanedAfterEquip = true
	pcall(function()
		if type(table.clear) == "function" then
			table.clear(feedbackConns)
		else
			feedbackConns = {}
		end
	end)
end

local function refreshToolCache()
	local t1 = findToolInContainers(FIXED_SLOT_1_NAME, FIXED_SLOT_1_CLASS)
	local t2 = findToolInContainers(FIXED_SLOT_2_NAME, FIXED_SLOT_2_CLASS)
	cachedTool1 = t1
	cachedTool2 = t2
	hasBatAvailable = (t2 ~= nil)
	if t1 and t2 then
		cleanupLegacyCacheOnce()
	end
	return (t1 ~= nil and t2 ~= nil)
end

local function findClosestEnemies(maxRange1, maxRange2)
	local _, _, myRoot = getCharParts()
	if not myRoot then return nil, nil, math.huge, nil, nil end
	local myPos = myRoot.Position
	local maxSq1 = maxRange1 * maxRange1
	local maxSq2 = maxRange2 * maxRange2

	local p1, part1, bestSq1 = nil, nil, maxSq1
	local p2, part2, bestSq2 = nil, nil, maxSq2

	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player then
			local oChar = op.Character
			if oChar then
				local oRoot = getTargetPartForPlayer(op)
				local oHum = oChar:FindFirstChildOfClass("Humanoid")
				if oRoot and (not oHum or oHum.Health > 0) then
					local delta = oRoot.Position - myPos
					local dSq = delta.X * delta.X + delta.Y * delta.Y + delta.Z * delta.Z
					if dSq <= bestSq1 then
						bestSq1 = dSq
						p1 = op
						part1 = oRoot
					end
					if dSq <= bestSq2 then
						bestSq2 = dSq
						p2 = op
						part2 = oRoot
					end
				end
			end
		end
	end

	local dist1 = p1 and math.sqrt(bestSq1) or math.huge
	return p1, part1, dist1, p2, part2
end

local function m2ResetCombatBlockersOnCarpetToggle()
	m2SwapBusy = false
	m2PendingHitConfirm = nil
	m2CarpetLostHitOnly = false
	m2LastSwapAt = -1e9
	m2ClearTargetLock()
end

local function m2BindCharacterCarpetWatch(char)
	if not char then return end
	track(char.ChildAdded:Connect(function(child)
		if isDestroyed or not mode2Enabled then return end
		if child and child.Name == MODE2_ITEMS.carpet.name then
			m2ManualUnequipArmed = true
			m2WasMountedCarpet = true
			m2ResetCombatBlockersOnCarpetToggle()
			refreshCoreToggleVisuals()
		end
	end))
	track(char.ChildRemoved:Connect(function(child)
		if isDestroyed or not mode2Enabled then return end
		if child and child.Name == MODE2_ITEMS.carpet.name and m2ManualUnequipArmed and not m2SwapBusy and not m2PendingHitConfirm and (os.clock() - m2LastRemountTry) > 0.6 then
			task.defer(function()
				if not isDestroyed and mode2Enabled and not m2IsCarpetMounted() then
					m2ResetCombatBlockersOnCarpetToggle()
					refreshCoreToggleVisuals()
				end
			end)
		end
	end))
end

local function bindFeedbackWatchers()
	clearFeedbackConns()
	local char, hum = getCharParts()
	if char then
		table.insert(feedbackConns, char.DescendantAdded:Connect(function(d)
			if d:IsA("Sound") or d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("Trail") then
				lastFeedbackAt = os.clock()
			end
		end))
	end
	if hum then
		table.insert(feedbackConns, hum.AnimationPlayed:Connect(function()
			lastFeedbackAt = os.clock()
		end))
	end
end

local function applyAnchorKeepingAim(root, hum, lookTargetPos)
	if not anchorEnabled or not anchorCFrame or not root or not root.Parent then return end
	pcall(function()
		if hum then
			hum.Sit = false
			hum.PlatformStand = false
		end
		local anchorPos = anchorCFrame.Position
		if (root.Position - anchorPos).Magnitude > ANCHOR_DRIFT_STUDS or not lookTargetPos then
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
		if lookTargetPos then
			local flatTarget = Vector3.new(lookTargetPos.X, anchorPos.Y, lookTargetPos.Z)
			if (flatTarget - anchorPos).Magnitude > 1e-3 then
				root.CFrame = CFrame.lookAt(anchorPos, flatTarget)
				return
			end
		end
		root.CFrame = CFrame.new(anchorPos) * anchorCFrame.Rotation
	end)
end

local function updateTargetHpObservation(op, now)
	if not op or not op.Character then
		observedTargetUserId = nil
		observedTargetHp = nil
		return false
	end
	local oHum = op.Character:FindFirstChildOfClass("Humanoid")
	if not oHum then return false end

	if observedTargetUserId ~= op.UserId then
		observedTargetUserId = op.UserId
		observedTargetHp = oHum.Health
		lastHpChangeAt = now
		return false
	end

	if math.abs(oHum.Health - (observedTargetHp or oHum.Health)) > 0.05 then
		observedTargetHp = oHum.Health
		lastHpChangeAt = now
		lastFeedbackAt = now
		return true
	end
	return false
end

local function fireAimedSwapAttack(tool, targetPlayer, targetPart, now)
	local char, hum, myRoot = getCharParts()
	if not char or not hum or hum.Health <= 0 or not tool or not tool.Parent or not targetPart then
		return false, false
	end

	local equipOk = false
	pcall(function()
		if myRoot and myRoot:IsA("BasePart") then
			if anchorEnabled and anchorCFrame then
				applyAnchorKeepingAim(myRoot, hum, targetPart.Position)
			else
				local lookTarget = Vector3.new(targetPart.Position.X, myRoot.Position.Y, targetPart.Position.Z)
				if (lookTarget - myRoot.Position).Magnitude > 1e-3 then
					myRoot.CFrame = CFrame.lookAt(myRoot.Position, lookTarget)
				end
			end
		end
		if tool.Enabled == false then
			return
		end
		hum:UnequipTools()
		hum:EquipTool(tool)
		if tool.Parent == char then
			equipOk = true
			tool:Activate()
		end
	end)

	local hpChanged = updateTargetHpObservation(targetPlayer, now)
	return equipOk, hpChanged
end

local function evaluateHitEnded(now, equipOk, hpChanged, checkHpStale)
	if not equipOk then
		failStreak += 1
		if failStreak >= FAIL_STREAK_LIMIT then
			return true, "NO_EQUIP"
		end
		return false, nil
	end

	if hpChanged then
		failStreak = 0
		return false, nil
	end

	local noFeedbackTooLong = (now - lastFeedbackAt) >= NO_FEEDBACK_WINDOW
	local hpStaleTooLong = checkHpStale and ((now - lastHpChangeAt) >= TARGET_HP_STALE_WINDOW)

	if noFeedbackTooLong or hpStaleTooLong then
		failStreak += 1
	else
		failStreak = math.max(0, failStreak - 1)
	end

	if failStreak >= FAIL_STREAK_LIMIT then
		return true, hpStaleTooLong and "NO_HP_DELTA" or "NO_FEEDBACK"
	end
	return false, nil
end

local function resetHitObservation(now)
	failStreak = 0
	lastFeedbackAt = now
	lastHpChangeAt = now
end

local function resolvePresetDoorPart()
	local ok, inst = pcall(function()
		local f1 = Workspace:FindFirstChild("!!!!22")
		local f2 = f1 and f1:FindFirstChild("!")
		local f3 = f2 and f2:FindFirstChild("Code door")
		return f3 and f3:FindFirstChild(PRESET_TARGET_NAME)
	end)
	if ok and inst and inst:IsA("BasePart") then
		return inst
	end
	local best, bestDist = nil, 4.0
	for _, desc in ipairs(Workspace:GetDescendants()) do
		if desc:IsA("BasePart") then
			local d = (desc.Position - PRESET_TARGET_POS).Magnitude
			if d < bestDist then
				bestDist = d
				best = desc
			end
		end
	end
	return best
end

local function firePresetDoorTouch(root, part)
	local fn = rawget(_G, "firetouchinterest") or (type(firetouchinterest) == "function" and firetouchinterest)
	if type(fn) ~= "function" or not root or not part then return false end
	local ok = pcall(function()
		fn(root, part, 0)
		task.wait(0.06)
		fn(root, part, 1)
	end)
	return ok
end

local function performPresetDoorAction(root, cam)
	local hitPart = resolvePresetDoorPart()
	if not hitPart and cam then
		local vp = cam.ViewportSize
		local ray = cam:ViewportPointToRay(math.floor(vp.X * 0.5), math.floor(vp.Y * 0.5))
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { player.Character }
		local res = Workspace:Raycast(ray.Origin, ray.Direction * 80, params)
		if res and res.Instance and res.Instance:IsA("BasePart") then
			hitPart = res.Instance
		end
	end
	if not hitPart then return false end

	local prompt = hitPart:FindFirstChildOfClass("ProximityPrompt")
		or (hitPart.Parent and hitPart.Parent:FindFirstChildOfClass("ProximityPrompt"))
	if prompt then
		local firePrompt = rawget(_G, "fireproximityprompt") or (type(fireproximityprompt) == "function" and fireproximityprompt)
		if type(firePrompt) == "function" then
			local ok = pcall(function() firePrompt(prompt) end)
			if ok then return true end
		end
	end

	local cd = hitPart:FindFirstChildOfClass("ClickDetector")
		or (hitPart.Parent and hitPart.Parent:FindFirstChildOfClass("ClickDetector"))
	if cd then
		local fireClick = rawget(_G, "fireclickdetector") or (type(fireclickdetector) == "function" and fireclickdetector)
		if type(fireClick) == "function" then
			local ok = pcall(function() fireClick(cd) end)
			if ok then return true end
		end
	end

	if firePresetDoorTouch(root, hitPart) then
		return true
	end

	if root then
		local prevCF = root.CFrame
		local wasAnchored = root.Anchored
		pcall(function()
			root.Anchored = true
			root.CFrame = hitPart.CFrame + Vector3.new(0, (hitPart.Size.Y * 0.5) + 2.0, 0)
		end)
		task.wait(0.18)
		pcall(function()
			if root and root.Parent then
				root.CFrame = prevCF
				root.Anchored = wasAnchored
			end
		end)
		return true
	end
	return false
end

local function runPresetDoorAndReturn()
	if doorTriggerBusy or isDestroyed then return end
	local char, hum, root = getCharParts()
	local cam = Workspace.CurrentCamera
	if not char or not hum or not root then return end

	doorTriggerBusy = true
	local prevCharCF = root.CFrame
	local prevCamCF = cam and cam.CFrame or nil
	local origAnchored = root.Anchored
	local prevCamType = cam and cam.CameraType or nil
	local prevCamSubject = cam and cam.CameraSubject or nil
	local bindName = "AT_DoorCam_" .. tostring(math.floor(os.clock() * 1000))
	local activeTarget = PRESET_CAM_CFRAME or prevCamCF
	local bound = false

	local function bindCam(cf)
		if not cam or not cf then return end
		activeTarget = cf
		pcall(function()
			cam.CameraType = Enum.CameraType.Scriptable
			cam.CFrame = cf
		end)
		if not bound then
			bound = pcall(function()
				RunService:BindToRenderStep(bindName, Enum.RenderPriority.Camera.Value + 2, function()
					if isDestroyed or not cam or not cam.Parent or not activeTarget then return end
					cam.CameraType = Enum.CameraType.Scriptable
					cam.CFrame = activeTarget
				end)
			end)
		end
	end

	local function unbindCam(restoreCF)
		if bound then
			pcall(function() RunService:UnbindFromRenderStep(bindName) end)
			bound = false
		end
		if cam then
			pcall(function()
				if restoreCF then cam.CFrame = restoreCF end
				if prevCamSubject and prevCamSubject.Parent then
					cam.CameraSubject = prevCamSubject
				elseif hum and hum.Parent then
					cam.CameraSubject = hum
				end
				cam.CameraType = (prevCamType and prevCamType ~= Enum.CameraType.Scriptable) and prevCamType or Enum.CameraType.Custom
			end)
		end
	end

	pcall(function()
		hum.WalkSpeed = 0
		hum.JumpPower = 0
		hum:Move(Vector3.zero, false)
		root.Anchored = true
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		root.CFrame = PRESET_CHAR_CFRAME
	end)
	bindCam(PRESET_CAM_CFRAME)

	task.wait(PRESET_ALIGN_WAIT)
	performPresetDoorAction(root, cam)

	local holdEnd = os.clock() + PRESET_RETURN_DELAY
	while os.clock() < holdEnd and not isDestroyed do
		if not root or not root.Parent then break end
		pcall(function()
			root.Anchored = true
			root.CFrame = PRESET_CHAR_CFRAME
			if cam then
				cam.CameraType = Enum.CameraType.Scriptable
				cam.CFrame = PRESET_CAM_CFRAME
			end
		end)
		task.wait(0.05)
	end

	unbindCam(nil)

	local _, hNow, rNow = getCharParts()
	if rNow and rNow.Parent then
		pcall(function()
			rNow.Anchored = origAnchored
			rNow.AssemblyLinearVelocity = Vector3.zero
			rNow.AssemblyAngularVelocity = Vector3.zero
			rNow.CFrame = prevCharCF
		end)
	end
	if hNow and hNow.Parent then
		pcall(function()
			if hNow.UseJumpPower then hNow.JumpPower = 50 end
			hNow.WalkSpeed = 16
		end)
	end

	if prevCamCF then
		bindCam(prevCamCF)
		task.wait(0.25)
		unbindCam(prevCamCF)
	end

	resetNoPlayerTimer(os.clock())
	doorTriggerBusy = false
end

-- Mode 2 helpers (strictly isolated; never run when mode2Enabled == false)
local function m2SetTempNoclip(enabled, durationSec)
	local char = player.Character
	if not char then return end
	if enabled then
		m2NoclipActive = true
		m2NoclipUntil = math.max(m2NoclipUntil, os.clock() + (durationSec or 1.0))
		for _, part in ipairs(char:GetDescendants()) do
			if part:IsA("BasePart") then
				if m2SavedCollisions[part] == nil then
					m2SavedCollisions[part] = part.CanCollide
				end
				pcall(function() part.CanCollide = false end)
			end
		end
	else
		m2NoclipActive = false
		m2NoclipUntil = 0
		for part, origCollide in pairs(m2SavedCollisions) do
			if part and part.Parent then
				pcall(function() part.CanCollide = origCollide end)
			end
		end
		table.clear(m2SavedCollisions)
	end
end

local function m2IsInSafeZone(char, root)
	return false
end
local function m2TriggerSingleJump(hum)
	if not hum or hum.Health <= 0 then return end
	pcall(function()
		hum.Sit = false
		hum.PlatformStand = false
		if hum:GetState() ~= Enum.HumanoidStateType.Jumping then
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
		end
		hum.Jump = true
	end)
end

local function m2SetHitboxes(enabled)
	local targetSize = Vector3.new(MODE2_HITBOX_SIZE, MODE2_HITBOX_SIZE, MODE2_HITBOX_SIZE)
	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player and op.Character then
			local hrp = op.Character:FindFirstChild("HumanoidRootPart")
				or getTargetPartForPlayer(op)
			if hrp and hrp:IsA("BasePart") then
				if enabled then
					if not m2OriginalHitboxes[hrp] then
						m2OriginalHitboxes[hrp] = {
							Size = hrp.Size,
							CanCollide = hrp.CanCollide,
							Massless = hrp.Massless,
						}
					end
					pcall(function()
						if hrp.Size ~= targetSize then
							hrp.Size = targetSize
							hrp.CanCollide = false
						end
					end)
				else
					local orig = m2OriginalHitboxes[hrp]
					if orig then
						pcall(function()
							hrp.Size = orig.Size
							hrp.CanCollide = orig.CanCollide
							hrp.Massless = orig.Massless
						end)
						m2OriginalHitboxes[hrp] = nil
					end
				end
			end
		end
	end
end

local function m2RestoreHitboxes()
	for part, orig in pairs(m2OriginalHitboxes) do
		if part and part.Parent then
			pcall(function()
				part.Size = orig.Size
				part.CanCollide = orig.CanCollide
				part.Massless = orig.Massless
			end)
		end
	end
	table.clear(m2OriginalHitboxes)
end

local function m2DeactivateCoreOnManualUnequip()
	if not mode2Enabled and not running then return end
	mode2Enabled = false
	running = false
	burstModeActive = false
	m2PendingHitConfirm = nil
	m2CarpetLostHitOnly = false
	m2ManualUnequipArmed = false
	m2ClearTargetLock()
	m2SetTempNoclip(false)
	m2RestoreHitboxes()
	clearTargetHighlight()
	stopLoop()
	refreshCoreToggleVisuals()
end

local function m2IsCarpetMounted()
	local char, hum = getCharParts()
	if not char then return false end
	if char:FindFirstChild(MODE2_ITEMS.carpet.name) then
		m2ManualUnequipArmed = true
		return true
	end
	if hum and hum.SeatPart then
		m2ManualUnequipArmed = true
		return true
	end
	return false
end

local function m2SyncCooldown(slotKey, cfg, tool)
	local cd = cfg.cooldown or 1.0
	if tool and tool.Parent then
		local cdVal = tool:FindFirstChild("Cooldown", true)
		if cdVal and cdVal:IsA("ValueBase") and type(cdVal.Value) == "number" and cdVal.Value > 0 then
			cd = cdVal.Value
		end
		local attrCd = tool:GetAttribute("Cooldown")
		if type(attrCd) == "number" and attrCd > 0 then
			cd = attrCd
		end
		if not m2AttrWatchers[tool] then
			m2AttrWatchers[tool] = true
			track(tool:GetAttributeChangedSignal("OnCooldown"):Connect(function()
				if tool:GetAttribute("OnCooldown") == true then
					m2LastHitAt[slotKey] = os.clock()
				end
			end))
		end
		if tool.Enabled == false then
			return cd, false
		end
	end
	return cd, true
end

local function m2IsSlotReady(slotKey, cfg, tool, now)
	local cd = cfg.cooldown or 1.0
	if tool and tool.Parent and tool.Enabled == false then
		return false
	end
	return (now - (m2LastHitAt[slotKey] or -1e9)) >= cd
end

local function m2GetTargetHp(op)
	if not op or not op.Character then return nil end
	local h = op.Character:FindFirstChildOfClass("Humanoid")
	return h and h.Health or nil
end

local function m2IsHitConfirmed(pending, now)
	if not pending then return false end
	if pending.confirmed then return true end
	if pending.targetPlayer and pending.startHp then
		local curHp = m2GetTargetHp(pending.targetPlayer)
		if curHp and (pending.startHp - curHp) > 0.05 then
			pending.confirmed = true
			return true
		end
	end
	if pending.slotKey then
		local cfg = MODE2_ITEMS[pending.slotKey]
		local tool = cfg and findToolInContainers(cfg.name, cfg.className)
		if tool and (tool.Enabled == false or tool:GetAttribute("OnCooldown") == true) then
			pending.confirmed = true
			return true
		end
	end
	return (now - (pending.startedAt or now)) >= MODE2_CARPET_CONFIRM_WAIT_SEC
end

local function m2TryMountCarpet(now)
	if (now - m2LastRemountTry) < 0.18 then return m2IsCarpetMounted() end
	local char, hum, root = getCharParts()
	if not char or not hum or hum.Health <= 0 then return false end
	local carpet = findToolInContainers(MODE2_ITEMS.carpet.name, "Tool")
	if not carpet then return false end
	m2LastRemountTry = now
	m2SetTempNoclip(true, MODE2_REHIT_GRACE_SEC)
	pcall(function()
		if carpet.Parent ~= char then
			hum:UnequipTools()
			hum:EquipTool(carpet)
		end
		if carpet.Parent == char then
			carpet:Activate()
		end
	end)
	local mounted = m2IsCarpetMounted()
	if mounted then
		m2WasMountedCarpet = true
		m2CarpetLostHitOnly = false
		m2PendingHitConfirm = nil
	end
	return mounted
end

-- Cleanup old GUI
for _, child in ipairs(playerGui:GetChildren()) do
	if child:IsA("ScreenGui") and (child.Name == "AutoToolSwapperGui" or child.Name == "AT2_Gui" or child.Name == "AT4_Gui" or child.Name == "AT_Gui") then
		pcall(function() child:Destroy() end)
	end
end

local guiParent = playerGui
pcall(function()
	if type(gethui) == "function" then
		local h = gethui()
		if h then guiParent = h end
	end
end)

local gui = Instance.new("ScreenGui")
gui.Name = "AT_Gui"
gui.ResetOnSpawn = false
gui.DisplayOrder = 2147483647
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
pcall(function() gui.IgnoreGuiInset = true end)
gui.Parent = guiParent

local function getViewportSize()
	local abs = gui.AbsoluteSize
	if abs.X > 10 and abs.Y > 10 then return abs.X, abs.Y end
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	return vp.X, vp.Y
end

-- Original AT Core Toggle
local coreToggleBtn = Instance.new("TextButton")
coreToggleBtn.Name = "BurstCoreToggle"
coreToggleBtn.Size = UDim2.fromOffset(TOGGLE_DIAMETER, TOGGLE_DIAMETER)
coreToggleBtn.Position = UDim2.fromOffset(120, 120)
coreToggleBtn.BackgroundColor3 = C_AT_BG
coreToggleBtn.BackgroundTransparency = 0.58
coreToggleBtn.BorderSizePixel = 0
coreToggleBtn.Text = ""
coreToggleBtn.AutoButtonColor = false
coreToggleBtn.Active = true
coreToggleBtn.ZIndex = 1005
coreToggleBtn.Parent = gui
Instance.new("UICorner", coreToggleBtn).CornerRadius = UDim.new(1, 0)

local coreStroke = Instance.new("UIStroke", coreToggleBtn)
coreStroke.Color = C_AT_RING_OUTER
coreStroke.Transparency = 0.85
coreStroke.Thickness = 1.5
coreStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border

local ringOuter = Instance.new("Frame")
ringOuter.Size = UDim2.fromOffset(38, 38)
ringOuter.AnchorPoint = Vector2.new(0.5, 0.5)
ringOuter.Position = UDim2.fromScale(0.5, 0.5)
ringOuter.BackgroundColor3 = C_AT_RING_OUTER
ringOuter.BackgroundTransparency = 0.90
ringOuter.BorderSizePixel = 0
ringOuter.Active = false
ringOuter.ZIndex = 1006
ringOuter.Parent = coreToggleBtn
Instance.new("UICorner", ringOuter).CornerRadius = UDim.new(1, 0)

local ringMid = Instance.new("Frame")
ringMid.Size = UDim2.fromOffset(29, 29)
ringMid.AnchorPoint = Vector2.new(0.5, 0.5)
ringMid.Position = UDim2.fromScale(0.5, 0.5)
ringMid.BackgroundColor3 = C_AT_RING_MID
ringMid.BackgroundTransparency = 0.78
ringMid.BorderSizePixel = 0
ringMid.Active = false
ringMid.ZIndex = 1007
ringMid.Parent = coreToggleBtn
Instance.new("UICorner", ringMid).CornerRadius = UDim.new(1, 0)

local ringCore = Instance.new("Frame")
ringCore.Size = UDim2.fromOffset(20, 20)
ringCore.AnchorPoint = Vector2.new(0.5, 0.5)
ringCore.Position = UDim2.fromScale(0.5, 0.5)
ringCore.BackgroundColor3 = C_AT_CORE_OFF
ringCore.BackgroundTransparency = 0.45
ringCore.BorderSizePixel = 0
ringCore.Active = false
ringCore.ZIndex = 1008
ringCore.Parent = coreToggleBtn
Instance.new("UICorner", ringCore).CornerRadius = UDim.new(1, 0)

local coreTag = Instance.new("TextLabel")
coreTag.Size = UDim2.fromScale(1, 1)
coreTag.BackgroundTransparency = 1
coreTag.Text = PATCH_NAME
coreTag.TextColor3 = Color3.fromRGB(28, 28, 30)
coreTag.TextSize = 8
coreTag.Font = Enum.Font.GothamBold
coreTag.ZIndex = 1009
coreTag.Parent = ringCore

-- A-PIN pill below core
local anchorToggleBtn = Instance.new("TextButton")
anchorToggleBtn.Name = "AnchorPinBtn"
anchorToggleBtn.Size = UDim2.fromOffset(TOGGLE_DIAMETER, ANCHOR_BAR_HEIGHT)
anchorToggleBtn.Position = UDim2.fromOffset(120, 120 + TOGGLE_DIAMETER + ANCHOR_BAR_GAP)
anchorToggleBtn.BackgroundColor3 = Color3.fromRGB(36, 36, 38)
anchorToggleBtn.BackgroundTransparency = 0.28
anchorToggleBtn.BorderSizePixel = 0
anchorToggleBtn.Text = "A-PIN"
anchorToggleBtn.TextColor3 = Color3.fromRGB(242, 242, 247)
anchorToggleBtn.Font = Enum.Font.GothamBold
anchorToggleBtn.TextSize = 8
anchorToggleBtn.AutoButtonColor = false
anchorToggleBtn.Active = true
anchorToggleBtn.ZIndex = 1005
anchorToggleBtn.Parent = gui
Instance.new("UICorner", anchorToggleBtn).CornerRadius = UDim.new(1, 0)

local anchorStroke = Instance.new("UIStroke", anchorToggleBtn)
anchorStroke.Color = Color3.fromRGB(72, 72, 78)
anchorStroke.Transparency = 0.45
anchorStroke.Thickness = 1

-- MODE2 pill below A-PIN
local mode2Btn = Instance.new("TextButton")
mode2Btn.Name = "Mode2Btn"
mode2Btn.Size = UDim2.fromOffset(TOGGLE_DIAMETER, MODE2_BUTTON_HEIGHT)
mode2Btn.BackgroundColor3 = Color3.fromRGB(36, 36, 38)
mode2Btn.BackgroundTransparency = 0.28
mode2Btn.BorderSizePixel = 0
mode2Btn.Text = "MODE2"
mode2Btn.TextColor3 = Color3.fromRGB(242, 242, 247)
mode2Btn.Font = Enum.Font.GothamBold
mode2Btn.TextSize = 8
mode2Btn.AutoButtonColor = false
mode2Btn.Active = true
mode2Btn.ZIndex = 1005
mode2Btn.Parent = gui
Instance.new("UICorner", mode2Btn).CornerRadius = UDim.new(1, 0)

local function clampCorePosition()
	local vpW, vpH = getViewportSize()
	local w = coreToggleBtn.AbsoluteSize.X
	local h = coreToggleBtn.AbsoluteSize.Y
	if w < 10 then w = TOGGLE_DIAMETER end
	if h < 10 then h = TOGGLE_DIAMETER end
	local curX = coreToggleBtn.Position.X.Scale * vpW + coreToggleBtn.Position.X.Offset
	local curY = coreToggleBtn.Position.Y.Scale * vpH + coreToggleBtn.Position.Y.Offset
	local clusterH = h + ANCHOR_BAR_GAP + ANCHOR_BAR_HEIGHT + MODE2_BUTTON_GAP + MODE2_BUTTON_HEIGHT
	local clampedX = math.floor(math.clamp(curX, MARGIN, math.max(MARGIN, vpW - w - MARGIN)) + 0.5)
	local clampedY = math.floor(math.clamp(curY, MARGIN, math.max(MARGIN, vpH - clusterH - MARGIN)) + 0.5)
	coreToggleBtn.Position = UDim2.fromOffset(clampedX, clampedY)
	anchorToggleBtn.Position = UDim2.fromOffset(clampedX, clampedY + h + ANCHOR_BAR_GAP)
	mode2Btn.Position = UDim2.fromOffset(clampedX, clampedY + h + ANCHOR_BAR_GAP + ANCHOR_BAR_HEIGHT + MODE2_BUTTON_GAP)
end

local function refreshCoreToggleVisuals()
	local tInfo = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	coreToggleBtn.Active = true

	if mode2Enabled then
		coreTag.Text = m2CarpetLostHitOnly and "M2H" or "M2"
		coreTag.TextColor3 = Color3.fromRGB(16, 16, 18)
		TweenService:Create(coreToggleBtn, tInfo, { BackgroundColor3 = Color3.fromRGB(242, 242, 247), BackgroundTransparency = 0.12 }):Play()
		TweenService:Create(ringOuter, tInfo, { BackgroundColor3 = Color3.fromRGB(52, 199, 89), BackgroundTransparency = 0.42 }):Play()
		TweenService:Create(ringMid, tInfo, { BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.25 }):Play()
		TweenService:Create(ringCore, tInfo, { BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.04 }):Play()
		TweenService:Create(coreStroke, tInfo, { Color = Color3.fromRGB(52, 199, 89), Transparency = 0.08, Thickness = 2.6 }):Play()
	elseif not hasBatAvailable then
		coreTag.Text = "OFF"
		coreTag.TextColor3 = Color3.fromRGB(120, 120, 128)
		TweenService:Create(coreToggleBtn, tInfo, { BackgroundColor3 = C_AT_BG, BackgroundTransparency = 0.65 }):Play()
		TweenService:Create(ringOuter, tInfo, { BackgroundColor3 = C_AT_RING_OUTER, BackgroundTransparency = 0.92 }):Play()
		TweenService:Create(ringMid, tInfo, { BackgroundColor3 = C_AT_RING_MID, BackgroundTransparency = 0.82 }):Play()
		TweenService:Create(ringCore, tInfo, { BackgroundColor3 = Color3.fromRGB(90, 90, 96), BackgroundTransparency = 0.55 }):Play()
		TweenService:Create(coreStroke, tInfo, { Color = Color3.fromRGB(120, 120, 128), Transparency = 0.85, Thickness = 1.2 }):Play()
	elseif running then
		coreTag.Text = burstModeActive and "BST" or "ON"
		coreTag.TextColor3 = Color3.fromRGB(20, 20, 22)
		TweenService:Create(coreToggleBtn, tInfo, { BackgroundColor3 = invertColor(C_AT_BG), BackgroundTransparency = 0.15 }):Play()
		TweenService:Create(ringOuter, tInfo, { BackgroundColor3 = invertColor(C_AT_RING_OUTER), BackgroundTransparency = 0.55 }):Play()
		TweenService:Create(ringMid, tInfo, { BackgroundColor3 = C_AT_CORE_ON, BackgroundTransparency = 0.35 }):Play()
		TweenService:Create(ringCore, tInfo, { BackgroundColor3 = C_AT_CORE_ON, BackgroundTransparency = 0.05 }):Play()
		TweenService:Create(coreStroke, tInfo, { Color = Color3.fromRGB(255, 59, 48), Transparency = 0.12, Thickness = 2.5 }):Play()
	else
		coreTag.Text = PATCH_NAME
		coreTag.TextColor3 = Color3.fromRGB(28, 28, 30)
		TweenService:Create(coreToggleBtn, tInfo, { BackgroundColor3 = C_AT_BG, BackgroundTransparency = 0.28 }):Play()
		TweenService:Create(ringOuter, tInfo, { BackgroundColor3 = C_AT_RING_OUTER, Transparency = 0.78 }):Play()
		TweenService:Create(ringMid, tInfo, { BackgroundColor3 = C_AT_RING_MID, Transparency = 0.55 }):Play()
		TweenService:Create(ringCore, tInfo, { BackgroundColor3 = C_AT_CORE_OFF, Transparency = 0.12 }):Play()
		TweenService:Create(coreStroke, tInfo, { Color = C_AT_RING_OUTER, Transparency = 0.65, Thickness = 1.5 }):Play()
	end

	if mode2Enabled then
		anchorToggleBtn.Active = false
		anchorToggleBtn.Text = "A-PIN LOCK"
		TweenService:Create(anchorToggleBtn, tInfo, {
			BackgroundColor3 = Color3.fromRGB(28, 28, 30),
			BackgroundTransparency = 0.65,
			TextColor3 = Color3.fromRGB(120, 120, 128),
		}):Play()
		TweenService:Create(anchorStroke, tInfo, {
			Color = Color3.fromRGB(60, 60, 66),
			Transparency = 0.75,
			Thickness = 1,
		}):Play()
	elseif anchorEnabled and anchorCFrame then
		anchorToggleBtn.Active = true
		anchorToggleBtn.Text = "A-PIN ON"
		TweenService:Create(anchorToggleBtn, tInfo, {
			BackgroundColor3 = Color3.fromRGB(255, 59, 48),
			BackgroundTransparency = 0.15,
			TextColor3 = Color3.fromRGB(255, 255, 255),
		}):Play()
		TweenService:Create(anchorStroke, tInfo, {
			Color = Color3.fromRGB(255, 120, 110),
			Transparency = 0.15,
			Thickness = 1.5,
		}):Play()
	else
		anchorToggleBtn.Text = "A-PIN"
		TweenService:Create(anchorToggleBtn, tInfo, {
			BackgroundColor3 = Color3.fromRGB(36, 36, 38),
			BackgroundTransparency = 0.28,
			TextColor3 = Color3.fromRGB(242, 242, 247),
		}):Play()
		TweenService:Create(anchorStroke, tInfo, {
			Color = Color3.fromRGB(72, 72, 78),
			Transparency = 0.45,
			Thickness = 1,
		}):Play()
	end

	if mode2Enabled then
		mode2Btn.Text = m2CarpetLostHitOnly and "M2 HIT" or "MODE2 ON"
		TweenService:Create(mode2Btn, tInfo, {
			BackgroundColor3 = Color3.fromRGB(52, 199, 89),
			BackgroundTransparency = 0.15,
			TextColor3 = Color3.fromRGB(20, 20, 22),
		}):Play()
	else
		mode2Btn.Text = "MODE2"
		TweenService:Create(mode2Btn, tInfo, {
			BackgroundColor3 = Color3.fromRGB(36, 36, 38),
			BackgroundTransparency = 0.28,
			TextColor3 = Color3.fromRGB(242, 242, 247),
		}):Play()
	end
end

local function forceReturnToPrimary()
	local now = os.clock()
	burstModeActive = false
	doorTriggerBusy = false
	lastBurstTick = now
	lastPrimaryTick = 0
	lastBurstSpamTick = 0

	local _, hum = getCharParts()
	if hum and hum.Health > 0 then
		pcall(function()
			hum:UnequipTools()
			if cachedTool1 and cachedTool1.Parent then
				hum:EquipTool(cachedTool1)
			end
		end)
	end
	refreshCoreToggleVisuals()
end

local function m2FindReadyTool(targetHits, now)
	for _, slotKey in ipairs(MODE2_ATTACK_ORDER) do
		local cfg = MODE2_ITEMS[slotKey]
		if cfg and not cfg.isMount then
			if not (targetHits and targetHits[slotKey]) then
				local tool = findToolInContainers(cfg.name, cfg.className)
				if tool and m2IsSlotReady(slotKey, cfg, tool, now) then
					return slotKey, cfg, tool
				end
			end
		end
	end
	return nil, nil, nil
end

local function m2GetEquippedOrPrimaryTool()
	local char = player.Character
	if char then
		local eq = char:FindFirstChildOfClass("Tool")
		if eq and eq.Name ~= MODE2_ITEMS.carpet.name then
			return eq
		end
	end
	return findToolInContainers(FIXED_SLOT_1_NAME, FIXED_SLOT_1_CLASS)
		or findToolInContainers(FIXED_SLOT_2_NAME, FIXED_SLOT_2_CLASS)
		or findToolInContainers(MODE2_ITEMS.slap.name, MODE2_ITEMS.slap.className)
end

local function m2ClearTargetLock()
	m2TargetLockedUid = nil
	m2TargetLockExpiresAt = 0
end

local function runMode2Step(now)
	local myChar, myHum, myRoot = getCharParts()
	if m2IsInSafeZone(myChar, myRoot) then
		m2ClearTargetLock()
		m2PendingHitConfirm = nil
		return
	end
	if m2NoclipActive then
		if now >= m2NoclipUntil then
			m2SetTempNoclip(false)
		else
			m2SetTempNoclip(true, math.max(0.05, m2NoclipUntil - now))
		end
	end
	local mountedNow = m2IsCarpetMounted()
	if mountedNow then
		if m2NoclipActive then
			m2SetTempNoclip(false)
		end
		if not m2WasMountedCarpet or m2CarpetLostHitOnly or m2PendingHitConfirm then
			m2ResetCombatBlockersOnCarpetToggle()
			refreshCoreToggleVisuals()
		end
		m2WasMountedCarpet = true
	elseif m2WasMountedCarpet and not m2PendingHitConfirm and not m2CarpetLostHitOnly then
		-- Carpet was lost/unmounted while not mid-swap -> try remount once; if still unmounted, enter hit-only mode
		if not m2TryMountCarpet(now) then
			m2CarpetLostHitOnly = true
			refreshCoreToggleVisuals()
		end
	end

	if (now - m2LastHitboxSyncAt) >= 0.5 then
		m2LastHitboxSyncAt = now
		m2SetHitboxes(true)
	end

	local targetPlayer, targetPart = findClosestEnemies(MODE2_DETECT_RANGE, MODE2_DETECT_RANGE)
	if not targetPart then
		m2ClearTargetLock()
		if anchorEnabled and anchorCFrame then
			local _, hum, root = getCharParts()
			applyAnchorKeepingAim(root, hum, nil)
		end
		return
	end

	-- Enforce single-target lock so we never multi-hit the same player
	if m2TargetLockedUid and now < m2TargetLockExpiresAt then
		if targetPlayer and targetPlayer.UserId ~= m2TargetLockedUid then
			local lockedPlayer = Players:GetPlayerByUserId(m2TargetLockedUid)
			local lockedPart = lockedPlayer and getTargetPartForPlayer(lockedPlayer)
			local _, _, myRoot = getCharParts()
			if lockedPart and myRoot and (lockedPart.Position - myRoot.Position).Magnitude <= (MODE2_DETECT_RANGE * 1.25) then
				targetPlayer = lockedPlayer
				targetPart = lockedPart
			else
				m2ClearTargetLock()
			end
		end
	else
		m2ClearTargetLock()
	end

	setTargetHighlight(targetPlayer)

	if anchorEnabled and anchorCFrame then
		local _, hum, root = getCharParts()
		applyAnchorKeepingAim(root, hum, targetPart.Position)
	end

	-- 1. Confirm hit, wait 0.3s after hit, then attempt 1 carpet remount
	if m2PendingHitConfirm then
		local elapsed = now - (m2PendingHitConfirm.startedAt or now)
		if mountedNow then
			m2PendingHitConfirm = nil
			m2CarpetLostHitOnly = false
			m2ClearTargetLock()
				refreshCoreToggleVisuals()
			return
		end
		if elapsed >= MODE2_REMOUNT_DELAY_SEC then
			m2PendingHitConfirm.mountAttempted = true
			if not m2PendingHitConfirm.jumped then
				m2PendingHitConfirm.jumped = true
				m2TriggerSingleJump(myHum)
			end
			if m2TryMountCarpet(now) then
				m2PendingHitConfirm = nil
				m2CarpetLostHitOnly = false
				m2ClearTargetLock()
				refreshCoreToggleVisuals()
				return
			end
		end
		if m2PendingHitConfirm.mountAttempted and elapsed >= (MODE2_REMOUNT_DELAY_SEC + 0.18) then
			m2PendingHitConfirm = nil
			refreshCoreToggleVisuals()
		else
			return
		end
	end

	if m2SwapBusy then
		if (now - m2LastSwapAt) > 1.0 then
			m2SwapBusy = false
		else
			return
		end
	end


	local targetUid = targetPlayer and targetPlayer.UserId or nil
	local targetHits = targetUid and m2HitByTarget[targetUid] or nil

	-- 2. Carpet-loss hit-only fallback: NO auto-swap, direct contact hit until carpet is remounted
	if m2CarpetLostHitOnly then
		if m2TryMountCarpet(now) then
			m2CarpetLostHitOnly = false
			m2ClearTargetLock()
				refreshCoreToggleVisuals()
			return
		end
		if (now - m2GlobalLastHitAt) < MODE2_REHIT_GRACE_SEC then
			return
		end
		local directTool = m2GetEquippedOrPrimaryTool()
		if directTool then
			m2SwapBusy = true
			local char, hum, root = getCharParts()
			pcall(function()
				if root and hum then
					if directTool.Parent ~= char then
						hum:EquipTool(directTool)
					end
					if directTool.Parent == char and directTool.Enabled ~= false then
						directTool:Activate()
					end
				end
			end)
			m2LastSwapAt = now
			m2SwapBusy = false
		end
		return
	end

	-- 3. Normal Mode 2: global 1.0s post-hit filter (one target at a time; no multi-hit sweep while landing/remounting)
	local lastAnyHit = m2GlobalLastHitAt
	if targetHits then
		for _, t in pairs(targetHits) do
			if type(t) == "number" and t > lastAnyHit then
				lastAnyHit = t
			end
		end
		if (now - lastAnyHit) < MODE2_REHIT_GRACE_SEC then
			if m2WasMountedCarpet and not mountedNow then
				m2TryMountCarpet(now)
			end
			return
		end
	elseif (now - lastAnyHit) < MODE2_REHIT_GRACE_SEC then
		if m2WasMountedCarpet and not mountedNow then
			m2TryMountCarpet(now)
		end
		return
	end

	local slotKey, cfg, tool = m2FindReadyTool(nil, now)
	if not tool then
		if m2WasMountedCarpet and not mountedNow then
			m2TryMountCarpet(now)
		end
		return
	end

	m2SwapBusy = true
	local okHit = false
	local startHp = m2GetTargetHp(targetPlayer)
	local char, hum, root = getCharParts()
	pcall(function()
		if root and hum then
			if tool.Parent ~= char then
				hum:EquipTool(tool)
			end
			if tool.Parent == char then
				tool:Activate()
				okHit = true
			end
		end
	end)
	if okHit then
		m2LastHitAt[slotKey] = now
		m2LastSwapAt = now
		m2GlobalLastHitAt = now
		if targetUid then
			m2HitByTarget[targetUid] = m2HitByTarget[targetUid] or {}
			m2HitByTarget[targetUid][slotKey] = now
			m2TargetLockedUid = targetUid
			m2TargetLockExpiresAt = now + MODE2_REHIT_GRACE_SEC
		end
		m2SetTempNoclip(true, MODE2_REHIT_GRACE_SEC)
		m2TriggerSingleJump(hum)
		m2PendingHitConfirm = {
			slotKey = slotKey,
			targetUid = targetUid,
			targetPlayer = targetPlayer,
			startedAt = now,
			startHp = startHp,
			confirmed = false,
			remounted = false,
			jumped = true,
		}
	end
	m2SwapBusy = false
end


local function startLoop()
	if hbConn then return end
	hbConn = RunService.Heartbeat:Connect(function()
		if isDestroyed then return end
		local now = os.clock()

		-- Strict gate: Mode 2 runs ONLY when mode2Enabled is true
		if mode2Enabled then
			runMode2Step(now)
			return
		end

		-- Original AT loop (Banana Peel + Bat swap + Burst + Door preset)
		if not running then return end

		if (now - lastScanTick) >= 0.25 then
			lastScanTick = now
			local prevBat = hasBatAvailable
			refreshToolCache()
			if prevBat ~= hasBatAvailable then
				refreshCoreToggleVisuals()
			end
		end

		if not cachedTool1 then
			cachedTool1 = findToolInContainers(FIXED_SLOT_1_NAME, FIXED_SLOT_1_CLASS)
		end
		if not cachedTool2 then
			cachedTool2 = findToolInContainers(FIXED_SLOT_2_NAME, FIXED_SLOT_2_CLASS)
		end

		local p1, part1, _, p2, part2 = findClosestEnemies(PRIMARY_DETECT_RANGE, BURST_DETECT_RANGE)
		local anyPlayerInUseRange = (p1 ~= nil or p2 ~= nil)

		if doorWatchEnabled or burstModeActive then
			if anyPlayerInUseRange then
				noPlayerSince = nil
			else
				if not noPlayerSince then
					noPlayerSince = now
				elseif not doorTriggerBusy and (now - noPlayerSince) >= NO_PLAYER_DETECT_TIMEOUT then
					noPlayerSince = now
					burstModeActive = false
					doorTriggerBusy = false
					task.spawn(runPresetDoorAndReturn)
					return
				end
			end
		end

		if not cachedTool1 then
			if anchorEnabled and anchorCFrame then
				local _, rHum, rRoot = getCharParts()
				applyAnchorKeepingAim(rRoot, rHum, nil)
			end
			return
		end

		if anchorEnabled and anchorCFrame then
			local _, rHum, rRoot = getCharParts()
			local aimPart = (burstModeActive and part2) or part1 or part2
			applyAnchorKeepingAim(rRoot, rHum, aimPart and aimPart.Position or nil)
		end
		setTargetHighlight(p2 or p1)

		if burstModeActive then
			syncDoorWatchWithBurst(true)
			if not cachedTool2 then
				burstModeActive = false
				syncDoorWatchWithBurst(false)
				refreshCoreToggleVisuals()
				return
			end
			if (now - burstStartedAt) >= BURST_MAX_WINDOW then
				forceReturnToPrimary()
				return
			end

			if part2 and (BURST_SPAM_INTERVAL <= 0 or (now - lastBurstSpamTick) >= BURST_SPAM_INTERVAL) then
				lastBurstSpamTick = now
				local equipOk, hpChanged = fireAimedSwapAttack(cachedTool2, p2, part2, now)
				local ended = evaluateHitEnded(now, equipOk, hpChanged, true)
				if ended then
					forceReturnToPrimary()
					return
				end
			end
			return
		end

		local remCd = math.max(0, BURST_COOLDOWN - (now - lastBurstTick))
		if cachedTool2 and part2 and remCd <= 0 then
			burstSeq += 1
			burstModeActive = true
			syncDoorWatchWithBurst(true)
			burstStartedAt = now
			lastBurstSpamTick = 0
			resetHitObservation(now)
			refreshCoreToggleVisuals()
			local equipOk, hpChanged = fireAimedSwapAttack(cachedTool2, p2, part2, now)
			evaluateHitEnded(now, equipOk, hpChanged, false)
			return
		end

		if part1 and (now - lastPrimaryTick) >= PRIMARY_ATTACK_INTERVAL then
			lastPrimaryTick = now
			local equipOk, hpChanged = fireAimedSwapAttack(cachedTool1, p1, part1, now)
			evaluateHitEnded(now, equipOk, hpChanged, false)
		end
	end)
end

local function stopLoop()
	if hbConn then
		pcall(function() hbConn:Disconnect() end)
		hbConn = nil
	end
	burstModeActive = false
	disarmDoorWatch()
	clearTargetHighlight()
	refreshCoreToggleVisuals()
	local _, hum = getCharParts()
	if hum then
		pcall(function() hum:UnequipTools() end)
	end
end

local function startMissingToolAutoRefresh()
	if missingRefreshTask then return end
	missingRefreshTask = task.spawn(function()
		while not isDestroyed do
			local allReady = refreshToolCache()
			refreshCoreToggleVisuals()
			if allReady then
				break
			end
			task.wait(MISSING_RETRY_INTERVAL)
		end
		missingRefreshTask = nil
	end)
end

local function setRunningState(nextRunning)
	refreshToolCache()
	if nextRunning and not cachedTool1 then
		startMissingToolAutoRefresh()
		refreshCoreToggleVisuals()
		return
	end
	running = nextRunning
	if running then
		lastPrimaryTick = 0
		burstModeActive = false
		doorWatchEnabled = true
		noPlayerSince = os.clock()
		doorTriggerBusy = false
		resetHitObservation(os.clock())
bindFeedbackWatchers()
		startLoop()
	else
		stopLoop()
	end
	refreshCoreToggleVisuals()
end

-- ABX hold-to-drag + screen clamp + double-tap ON/OFF
do
	local dragging, startPos, startInput, activeInput = false, Vector2.zero, Vector3.zero, nil
	local moved, tracking, holdSeq = false, false, 0
	local lastTapClock = 0
	local lastTapHandledClock = 0

	local function handleTapRelease()
		local now = os.clock()
		if (now - lastTapHandledClock) < 0.06 then return end
		lastTapHandledClock = now

		if (now - lastTapClock) <= DOUBLE_TAP_WINDOW then
			lastTapClock = 0
			if mode2Enabled then
				running = false
				burstModeActive = false
				disarmDoorWatch()
				refreshCoreToggleVisuals()
			else
				setRunningState(not running)
			end
		else
			lastTapClock = now
		end
	end

	track(coreToggleBtn.InputBegan:Connect(function(inp)
		if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
			tracking = true
			moved = false
			dragging = false
			activeInput = inp
			startInput = inp.Position
			local vpW, vpH = getViewportSize()
			startPos = Vector2.new(
				coreToggleBtn.Position.X.Scale * vpW + coreToggleBtn.Position.X.Offset,
				coreToggleBtn.Position.Y.Scale * vpH + coreToggleBtn.Position.Y.Offset
			)
			holdSeq += 1
			local curSeq = holdSeq
			task.delay(MOVE_HOLD_SEC, function()
				if tracking and holdSeq == curSeq and not moved then
					dragging = true
					TweenService:Create(coreToggleBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
						Size = UDim2.fromOffset(TOGGLE_DIAMETER + 6, TOGGLE_DIAMETER + 6),
					}):Play()
				end
			end)
		end
	end))

	track(UserInputService.InputChanged:Connect(function(inp)
		if not tracking or not activeInput then return end
		if inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch then
			local d = inp.Position - startInput
			if d.Magnitude > 8 then moved = true end
			if dragging then
				coreToggleBtn.Position = UDim2.fromOffset(startPos.X + d.X, startPos.Y + d.Y)
				clampCorePosition()
			end
		end
	end))

	local function finishCoreInput(inp)
		if not tracking then return end
		if inp and inp.UserInputType ~= Enum.UserInputType.MouseButton1 and inp.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local didMove = moved
		local wasDragging = dragging
		tracking = false
		dragging = false
		activeInput = nil
		holdSeq += 1
		TweenService:Create(coreToggleBtn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.fromOffset(TOGGLE_DIAMETER, TOGGLE_DIAMETER),
		}):Play()
		clampCorePosition()
		if didMove or wasDragging then return end
		handleTapRelease()
	end

	track(coreToggleBtn.InputEnded:Connect(finishCoreInput))
	track(UserInputService.InputEnded:Connect(finishCoreInput))
	track(coreToggleBtn.Activated:Connect(function()
		if not tracking and not dragging and not moved then
			handleTapRelease()
		end
	end))
end

track(anchorToggleBtn.MouseButton1Click:Connect(function()
	if mode2Enabled then return end
	if not anchorEnabled then
		local _, _, root = getCharParts()
		if root and root.Parent then
			anchorCFrame = root.CFrame
			anchorEnabled = true
		end
	else
		anchorEnabled = false
		anchorCFrame = nil
	end
	refreshCoreToggleVisuals()
end))

track(mode2Btn.MouseButton1Click:Connect(function()
	mode2Enabled = not mode2Enabled
	if mode2Enabled then
		running = false
		burstModeActive = false
		disarmDoorWatch()
		anchorEnabled = false
		anchorCFrame = nil
		m2WasMountedCarpet = m2IsCarpetMounted()
		m2ManualUnequipArmed = m2WasMountedCarpet
		table.clear(m2HitByTarget)
		m2GlobalLastHitAt = -1e9
		m2SetHitboxes(true)
		startLoop()
	else
		m2RestoreHitboxes()
		clearTargetHighlight()
		if not running then
			stopLoop()
		end
	end
	refreshCoreToggleVisuals()
end))

do
	local cam = Workspace.CurrentCamera
	if cam then
		track(cam:GetPropertyChangedSignal("ViewportSize"):Connect(clampCorePosition))
	end
	clampCorePosition()
end

track(player.CharacterAdded:Connect(function(char)
	if isDestroyed then return end
	m2BindCharacterCarpetWatch(char)
	burstModeActive = false
	m2WasMountedCarpet = false
	m2CarpetLostHitOnly = false
	m2PendingHitConfirm = nil
	m2TargetLockedUid = nil
	m2TargetLockExpiresAt = 0
	disarmDoorWatch()
	cacheCleanedAfterEquip = false
	task.defer(function()
		bindFeedbackWatchers()
		if not refreshToolCache() then
			startMissingToolAutoRefresh()
		end
		if mode2Enabled then
			m2SetHitboxes(true)
		end
		refreshCoreToggleVisuals()
		clampCorePosition()
	end)
end))

local m2HookedPlayers = {}
local function m2HookPlayerCharacter(op)
	if not op or op == player or m2HookedPlayers[op] then return end
	m2HookedPlayers[op] = true
	track(op.CharacterAdded:Connect(function()
		if isDestroyed or not mode2Enabled then return end
		task.defer(function() m2SetHitboxes(true) end)
	end))
end
track(Players.PlayerAdded:Connect(m2HookPlayerCharacter))
for _, op in ipairs(Players:GetPlayers()) do
	m2HookPlayerCharacter(op)
end
bindFeedbackWatchers()
if not refreshToolCache() then
	startMissingToolAutoRefresh()
end
refreshCoreToggleVisuals()

_G.__AT4_Cleanup = function()
	isDestroyed = true
	running = false
	mode2Enabled = false
	doorWatchEnabled = false
	doorTriggerBusy = false
	noPlayerSince = nil
	m2RestoreHitboxes()
	if missingRefreshTask then
		pcall(function() task.cancel(missingRefreshTask) end)
		missingRefreshTask = nil
	end
	stopLoop()
	clearFeedbackConns()
	for _, c in ipairs(conns) do
		pcall(function() c:Disconnect() end)
	end
	table.clear(conns)
	pcall(function()
		if gui and gui.Parent then gui:Destroy() end
	end)
end
_G.__AT_Cleanup = _G.__AT4_Cleanup
