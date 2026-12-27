-- Patch: ATplus | Auto Tool Swapper + Auto Server Hop (Burst Default Anchor -177,454,-125, Persistent HOP State & Count)
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local backpack = player:WaitForChild("Backpack")
local playerGui = player:WaitForChild("PlayerGui")

local PATCH_NAME = "AT+"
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
local HOP_BAR_HEIGHT = 18
local HOP_BAR_GAP = 5
local ANCHOR_DRIFT_STUDS = 6
local MARGIN = 4
local MOVE_HOLD_SEC = 0.35
local DOUBLE_TAP_WINDOW = 0.45
local MISSING_RETRY_INTERVAL = 1.0

-- Burst default anchor (X:-177, Y:454, Z:-125)
local BURST_DEFAULT_ANCHOR_POS = Vector3.new(-177, 454, -125)
local BURST_DEFAULT_ANCHOR_CFRAME = CFrame.new(BURST_DEFAULT_ANCHOR_POS)

-- Integrated DoorButton Preset (Workspace.!!!!22.!.Code door.Open)
local PRESET_TARGET_NAME = "Open"
local PRESET_TARGET_POS = Vector3.new(-173.10, 80.52, -126.13)
local PRESET_CHAR_CFRAME = CFrame.new(-174.13, 79.23, -126.19) * CFrame.Angles(-0.000, -1.542, 0.000)
local PRESET_CAM_CFRAME = CFrame.new(-174.62, 80.78, -126.17) * CFrame.Angles(-0.099, -1.542, 0.000)
local NO_PLAYER_DETECT_TIMEOUT = 13.0
local PRESET_RETURN_DELAY = 1.0
local PRESET_ALIGN_WAIT = 0.12

-- Auto HOP config (independent of Burst ON/OFF)
local BURST_TETHER_MAX_DIST = 60.0
local BAT_STEP1_POS = Vector3.new(-124, 79, -93)
local BAT_STEP1_RADIUS = 2
local BAT_PICKUP_RADIUS = 14
local BAT_ACQUIRE_TIMEOUT = 7.0
local BAT_ACQUIRE_RETRY_COOLDOWN = 2.0
local HOP_PLAYER_THRESHOLD = 50
local HOP_CHECK_INTERVAL = 3.0
local HOP_TELEPORT_COOLDOWN = 8.0
local MAX_SERVERS_TO_CHECK = 100
local COUNT_FILE_PATH = "HOP_count.txt"
local STATE_FILE_PATH = "ATplus_hop_auto.txt"
local RUNNING_STATE_FILE_PATH = "ATplus_running_auto.txt"
local HOP_HIGH_KILL_THRESHOLD = 1000
local HOP_HIGH_KILL_PLAYER_COUNT = 6
local HOP_KILL_WINDOW_SEC = 1200.0
local HOP_KILL_MIN_GAIN = 100

local C_AT_BG = Color3.fromRGB(28, 28, 30)
local C_AT_RING_OUTER = Color3.fromRGB(255, 255, 255)
local C_AT_RING_MID = Color3.fromRGB(205, 205, 210)
local C_AT_CORE_OFF = Color3.fromRGB(235, 235, 240)
local C_AT_CORE_ON = Color3.fromRGB(255, 255, 255)

local function invertColor(c)
	return Color3.new(1 - c.R, 1 - c.G, 1 - c.B)
end

if _G.__ATplus_Cleanup then
	pcall(_G.__ATplus_Cleanup)
end
if _G.__AT_Cleanup then
	pcall(_G.__AT_Cleanup)
end
if _G.__AT2_Cleanup then
	pcall(_G.__AT2_Cleanup)
end

local isDestroyed = false
local running = false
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

local failStreak = 0
local lastFeedbackAt = 0
local observedTargetUserId = nil
local observedTargetHp = nil
local lastHpChangeAt = 0

local hbConn = nil
local conns = {}
local feedbackConns = {}
local targetHighlight = nil
local highlightedChar = nil

-- HOP state (persistent auto state & count; NO permanent job exclusion)
local hopAutoEnabled = false
local hopBusy = false
local hopStatusState = "IDLE" -- IDLE | BUSY | ERR
local lastHopCheckTick = 0
local lastHopAttemptAt = -HOP_TELEPORT_COOLDOWN
local hopLoopTask = nil

_G.__ATplus_HopCount = _G.__ATplus_HopCount or 0
_G.__ATplus_HopAuto = _G.__ATplus_HopAuto or false
_G.__ATplus_RunningAuto = _G.__ATplus_RunningAuto or false

local function track(c)
	if c then table.insert(conns, c) end
	return c
end

local function hasFileIo()
	return type(isfile) == "function" and type(readfile) == "function" and type(writefile) == "function"
end

local function loadHopCount()
	if hasFileIo() then
		local okExists, exists = pcall(isfile, COUNT_FILE_PATH)
		if okExists and exists then
			local okRead, raw = pcall(readfile, COUNT_FILE_PATH)
			if okRead and type(raw) == "string" then
				local num = tonumber(raw:match("%d+"))
				if num then
					_G.__ATplus_HopCount = num
					return num
				end
			end
		end
	end
	return tonumber(_G.__ATplus_HopCount) or 0
end

local function saveHopCount(count)
	local safeCount = math.max(0, math.floor(tonumber(count) or 0))
	_G.__ATplus_HopCount = safeCount
	if hasFileIo() then
		pcall(writefile, COUNT_FILE_PATH, tostring(safeCount))
	end
	return safeCount
end

local function loadHopAutoState()
	if hasFileIo() then
		local okExists, exists = pcall(isfile, STATE_FILE_PATH)
		if okExists and exists then
			local okRead, raw = pcall(readfile, STATE_FILE_PATH)
			if okRead and type(raw) == "string" then
				local trimmed = raw:gsub("%s+", ""):upper()
				if trimmed == "1" or trimmed == "TRUE" or trimmed == "ON" then
					_G.__ATplus_HopAuto = true
					return true
				elseif trimmed == "0" or trimmed == "FALSE" or trimmed == "OFF" then
					_G.__ATplus_HopAuto = false
					return false
				end
			end
		end
	end
	return _G.__ATplus_HopAuto == true
end

local function saveHopAutoState(enabled)
	local flag = (enabled == true)
	_G.__ATplus_HopAuto = flag
	if hasFileIo() then
		pcall(writefile, STATE_FILE_PATH, flag and "1" or "0")
	end
	return flag
end

local function loadRunningState()
	if hasFileIo() then
		local okExists, exists = pcall(isfile, RUNNING_STATE_FILE_PATH)
		if okExists and exists then
			local okRead, raw = pcall(readfile, RUNNING_STATE_FILE_PATH)
			if okRead and type(raw) == "string" then
				local trimmed = raw:gsub("%s+", ""):upper()
				if trimmed == "1" or trimmed == "TRUE" or trimmed == "ON" then
					_G.__ATplus_RunningAuto = true
					return true
				elseif trimmed == "0" or trimmed == "FALSE" or trimmed == "OFF" then
					_G.__ATplus_RunningAuto = false
					return false
				end
			end
		end
	end
	return _G.__ATplus_RunningAuto == true
end

local function saveRunningState(enabled)
	local flag = (enabled == true)
	_G.__ATplus_RunningAuto = flag
	if hasFileIo() then
		pcall(writefile, RUNNING_STATE_FILE_PATH, flag and "1" or "0")
	end
	return flag
end

local hopCount = loadHopCount()
hopAutoEnabled = loadHopAutoState()
local persistedRunningAuto = loadRunningState()
local serverSessionStartAt = os.clock()
local serverStartKills = nil
local lastRespawnTeleportAt = 0
local respawnTeleportBusy = false
local batAcquireBusy = false
local lastBatAcquireAt = 0
local batPromptDebounce = {}
local burstAnchorPinned = false
local pendingBurstAfterBat = false

local function parseStatNumber(val)
	if typeof(val) == "number" then return val end
	if type(val) == "number" then return val end
	if type(val) == "string" then
		local cleaned = val:gsub(",", ""):match("%-?%d+%.?%d*")
		return tonumber(cleaned)
	end
	return nil
end

local function getPlayerKillsFromLeaderboard(targetPlayer)
	if not targetPlayer then return nil end
	local best = nil
	local function scanContainer(container)
		if not container then return end
		for _, child in ipairs(container:GetDescendants()) do
			if child:IsA("ValueBase") then
				local n = child.Name:lower()
				if n:find("kill") or n:find("ko") or n == "k" then
					local num = parseStatNumber(child.Value)
					if num and (not best or num > best) then
						best = num
					end
				end
			end
		end
	end
	scanContainer(targetPlayer:FindFirstChild("leaderstats"))
	if best == nil then
		scanContainer(targetPlayer:FindFirstChild("Stats"))
		scanContainer(targetPlayer:FindFirstChild("Data"))
	end
	return best
end

local function hasTooManyHighKillPlayers()
	local highKillCount = 0
	for _, op in ipairs(Players:GetPlayers()) do
		if op ~= player then
			local kills = getPlayerKillsFromLeaderboard(op)
			if kills and kills >= HOP_HIGH_KILL_THRESHOLD then
				highKillCount += 1
				if highKillCount >= HOP_HIGH_KILL_PLAYER_COUNT then
					return true
				end
			end
		end
	end
	return false
end

local function isKillGainStagnantForOneHour(now)
	local curKills = getPlayerKillsFromLeaderboard(player)
	if curKills == nil then return false end
	if serverStartKills == nil then
		serverStartKills = curKills
		serverSessionStartAt = now
		return false
	end
	if (curKills - serverStartKills) >= HOP_KILL_MIN_GAIN then
		serverStartKills = curKills
		serverSessionStartAt = now
		return false
	end
	return (now - serverSessionStartAt) >= HOP_KILL_WINDOW_SEC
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
	hl.Name = "ATplus_TargetHighlight"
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

local function getPromptPosition(prompt)
	local parent = prompt and prompt.Parent
	if not parent then return nil end
	if parent:IsA("BasePart") then return parent.Position end
	if parent:IsA("Attachment") then return parent.WorldPosition end
	if parent:IsA("Model") and parent.PrimaryPart then return parent.PrimaryPart.Position end
	return nil
end

local function triggerBatPromptOnce(prompt)
	if not prompt or not prompt:IsA("ProximityPrompt") or not prompt.Enabled then return false end
	local now = os.clock()
	if (batPromptDebounce[prompt] or 0) > now then return false end
	batPromptDebounce[prompt] = now + 0.45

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

local function scanAndTriggerBatPrompts(centerPos, radius)
	for _, desc in ipairs(Workspace:GetDescendants()) do
		if desc:IsA("ProximityPrompt") and desc.Enabled then
			local pPos = getPromptPosition(desc)
			if pPos and (pPos - centerPos).Magnitude <= radius then
				triggerBatPromptOnce(desc)
			end
		end
	end
end

local refreshToolCache = nil
local resetHitObservation = nil
local refreshCoreToggleVisuals = nil

local function acquireBatAtStep1AndReturnToBurst(resumeBurstAfter)
	if isDestroyed then return false end
	if batAcquireBusy then return false end
	local now = os.clock()
	if (now - lastBatAcquireAt) < BAT_ACQUIRE_RETRY_COOLDOWN then return false end

	batAcquireBusy = true
	lastBatAcquireAt = now

	local ok = pcall(function()
		local char, hum, root = getCharParts()
		if not char or not root then return end

		pcall(function()
			if Workspace.StreamingEnabled and type(player.RequestStreamAroundAsync) == "function" then
				task.spawn(function()
					pcall(function() player:RequestStreamAroundAsync(BAT_STEP1_POS, 4) end)
				end)
			end
		end)

		local targetCF = CFrame.new(BAT_STEP1_POS + Vector3.new(0, 2, 0))
		for _ = 1, 8 do
			if isDestroyed then break end
			char, hum, root = getCharParts()
			if not root then break end
			pcall(function()
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
				root.CFrame = targetCF
			end)
			task.wait(0.08)
			if (root.Position - targetCF.Position).Magnitude <= 6 then break end
		end

		local deadline = os.clock() + BAT_ACQUIRE_TIMEOUT
		while not isDestroyed and os.clock() < deadline do
			char, hum, root = getCharParts()
			local refPos = (root and root.Position) or BAT_STEP1_POS
			scanAndTriggerBatPrompts(refPos, math.max(BAT_STEP1_RADIUS, BAT_PICKUP_RADIUS))
			if findToolInContainers(FIXED_SLOT_2_NAME, FIXED_SLOT_2_CLASS) ~= nil then
				break
			end
			task.wait(0.15)
		end
	end)

	if refreshToolCache then refreshToolCache() end
	hasBatAvailable = (cachedTool2 ~= nil)

	if not hasBatAvailable then
		batAcquireBusy = false
		return false
	end

	-- 배트 획득 후 1초 대기 -> 즉시 리스폰 -> 새 캐릭터 로드 직후 버스트 앵커 이동
	task.wait(1.0)
	if not isDestroyed then
		local oldChar = player.Character
		local _, oldHum = getCharParts()
		if oldHum then
			pcall(function()
				oldHum.Sit = false
				oldHum.PlatformStand = false
				oldHum:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
				oldHum.Health = 0
				oldHum:ChangeState(Enum.HumanoidStateType.Dead)
			end)
		end
		if oldChar then
			pcall(function() oldChar:BreakJoints() end)
		end
		local deadline = os.clock() + 10.0
		while not isDestroyed and os.clock() < deadline do
			local cur = player.Character
			if cur and cur ~= oldChar then
				local h = cur:FindFirstChildOfClass("Humanoid")
				local r = cur:FindFirstChild("HumanoidRootPart")
				if h and r and h.Health > 0 then
					break
				end
			end
			task.wait(0.06)
		end
		if refreshToolCache then refreshToolCache() end
		pendingBurstAfterBat = false
		burstModeActive = true
		burstAnchorPinned = true
		burstStartedAt = os.clock()
		lastBurstSpamTick = 0
		if resetHitObservation then resetHitObservation(os.clock()) end
		syncDoorWatchWithBurst(true)
		if refreshCoreToggleVisuals then refreshCoreToggleVisuals() end
	end

	batAcquireBusy = false
	return ok
end

refreshToolCache = function()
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

local function activateEquippedTool(tool, char)
	if not tool or tool.Parent ~= char then return false end
	local ok = pcall(function()
		tool:Activate()
	end)
	return ok
end

local function fireAimedSwapAttack(tool, targetPlayer, targetPart, now, useBurstAnchor)
	local char, hum, myRoot = getCharParts()
	if not char or not hum or hum.Health <= 0 or not targetPart then
		return false, false
	end

	if not tool or not tool.Parent or (tool.Parent ~= char and tool.Parent ~= (player:FindFirstChild("Backpack") or backpack)) then
		local expectedName = (tool and tool.Name) or (useBurstAnchor and FIXED_SLOT_2_NAME or FIXED_SLOT_1_NAME)
		tool = findToolInContainers(expectedName, "Tool")
	end
	if not tool then
		return false, false
	end

	local equipOk = false
	pcall(function()
		if myRoot and myRoot:IsA("BasePart") then
			local lookTarget = Vector3.new(targetPart.Position.X, myRoot.Position.Y, targetPart.Position.Z)
			if (lookTarget - myRoot.Position).Magnitude > 1e-3 then
				myRoot.CFrame = CFrame.lookAt(myRoot.Position, lookTarget)
			end
		end
		if tool.Enabled == false then
			return
		end
		hum:UnequipTools()
		hum:EquipTool(tool)
		if tool.Parent == char then
			equipOk = activateEquippedTool(tool, char)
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

resetHitObservation = function(now)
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
	local bindName = "ATplus_DoorCam_" .. tostring(math.floor(os.clock() * 1000))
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

local function httpGetJson(url)
	local reqFn = (type(request) == "function" and request)
		or (syn and type(syn.request) == "function" and syn.request)
		or (http and type(http.request) == "function" and http.request)

	local raw = nil
	if reqFn then
		local ok, res = pcall(reqFn, { Url = url, Method = "GET" })
		if ok and res and type(res.Body) == "string" then
			raw = res.Body
		end
	end

	if not raw then
		local ok, res = pcall(function()
			return game:HttpGet(url)
		end)
		if ok and type(res) == "string" then
			raw = res
		end
	end

	if not raw then return nil end
	local okDecode, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	return okDecode and decoded or nil
end

local HOP_REENTRY_COOLDOWN_SEC = 180.0
local HOP_MAX_PAGES = 8
local recentVisitedServers = {}

local function pruneVisitedServers(now)
	for jobId, ts in pairs(recentVisitedServers) do
		if (now - ts) >= HOP_REENTRY_COOLDOWN_SEC then
			recentVisitedServers[jobId] = nil
		end
	end
end

local function fetchBestServer(placeId, allowReentry)
	local cursor = ""
	local bestServer = nil
	local pages = 0
	local currentJobId = game.JobId
	local now = os.clock()
	pruneVisitedServers(now)

	while pages < HOP_MAX_PAGES do
		pages += 1
		local url = string.format(
			"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&limit=%d%s",
			placeId,
			MAX_SERVERS_TO_CHECK,
			cursor ~= "" and ("&cursor=" .. HttpService:UrlEncode(cursor)) or ""
		)

		local data = httpGetJson(url)
		if not data or type(data.data) ~= "table" then
			break
		end

		for _, srv in ipairs(data.data) do
			local id = srv.id
			local playing = tonumber(srv.playing) or 0
			local maxPlayers = tonumber(srv.maxPlayers) or 0

			if id and id ~= "" and id ~= currentJobId and maxPlayers > 0 and playing < maxPlayers then
				local recentlyVisited = recentVisitedServers[id] ~= nil
				if allowReentry or not recentlyVisited then
					if not bestServer or playing > bestServer.playing then
						bestServer = { id = id, playing = playing, maxPlayers = maxPlayers, reentry = recentlyVisited }
					end
				end
			end
		end

		if bestServer then
			break
		end

		if type(data.nextPageCursor) == "string" and data.nextPageCursor ~= "" then
			cursor = data.nextPageCursor
		else
			break
		end
	end

	return bestServer
end

for _, child in ipairs(playerGui:GetChildren()) do
	if child:IsA("ScreenGui") and (child.Name == "AutoToolSwapperGui" or child.Name == "AT2_Gui" or child.Name == "AT_Gui" or child.Name == "ATplus_Gui") then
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
gui.Name = "ATplus_Gui"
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

local hopToggleBtn = Instance.new("TextButton")
hopToggleBtn.Name = "HopAutoBtn"
hopToggleBtn.Size = UDim2.fromOffset(TOGGLE_DIAMETER, HOP_BAR_HEIGHT)
hopToggleBtn.Position = UDim2.fromOffset(120, 120 + TOGGLE_DIAMETER + HOP_BAR_GAP)
hopToggleBtn.BackgroundColor3 = Color3.fromRGB(36, 36, 38)
hopToggleBtn.BackgroundTransparency = 0.28
hopToggleBtn.BorderSizePixel = 0
hopToggleBtn.Text = ""
hopToggleBtn.TextColor3 = Color3.fromRGB(242, 242, 247)
hopToggleBtn.Font = Enum.Font.GothamBold
hopToggleBtn.TextSize = 8
hopToggleBtn.AutoButtonColor = false
hopToggleBtn.Active = true
hopToggleBtn.ZIndex = 1005
hopToggleBtn.Parent = gui
Instance.new("UICorner", hopToggleBtn).CornerRadius = UDim.new(1, 0)

local hopStroke = Instance.new("UIStroke", hopToggleBtn)
hopStroke.Color = Color3.fromRGB(72, 72, 78)
hopStroke.Transparency = 0.45
hopStroke.Thickness = 1

local hopLabel = Instance.new("TextLabel")
hopLabel.Size = UDim2.fromScale(1, 1)
hopLabel.BackgroundTransparency = 1
hopLabel.Text = "HOP " .. tostring(hopCount)
hopLabel.TextColor3 = Color3.fromRGB(242, 242, 247)
hopLabel.Font = Enum.Font.GothamBold
hopLabel.TextSize = 8
hopLabel.ZIndex = 1006
hopLabel.Parent = hopToggleBtn

-- Ach (Anchor) pill directly below HOP button (same size)
local achToggleBtn = Instance.new("TextButton")
achToggleBtn.Name = "AchAnchorBtn"
achToggleBtn.Size = UDim2.fromOffset(TOGGLE_DIAMETER, HOP_BAR_HEIGHT)
achToggleBtn.Position = UDim2.fromOffset(120, 120 + TOGGLE_DIAMETER + HOP_BAR_GAP + HOP_BAR_HEIGHT + HOP_BAR_GAP)
achToggleBtn.BackgroundColor3 = Color3.fromRGB(36, 36, 38)
achToggleBtn.BackgroundTransparency = 0.28
achToggleBtn.BorderSizePixel = 0
achToggleBtn.Text = ""
achToggleBtn.AutoButtonColor = false
achToggleBtn.Active = true
achToggleBtn.ZIndex = 1005
achToggleBtn.Parent = gui
Instance.new("UICorner", achToggleBtn).CornerRadius = UDim.new(1, 0)

local achStroke = Instance.new("UIStroke", achToggleBtn)
achStroke.Color = Color3.fromRGB(72, 72, 78)
achStroke.Transparency = 0.45
achStroke.Thickness = 1

local achLabel = Instance.new("TextLabel")
achLabel.Size = UDim2.fromScale(1, 1)
achLabel.BackgroundTransparency = 1
achLabel.Text = "Ach"
achLabel.TextColor3 = Color3.fromRGB(242, 242, 247)
achLabel.Font = Enum.Font.GothamBold
achLabel.TextSize = 8
achLabel.ZIndex = 1006
achLabel.Parent = achToggleBtn

local function clampCorePosition()
	local vpW, vpH = getViewportSize()
	local w = coreToggleBtn.AbsoluteSize.X
	local h = coreToggleBtn.AbsoluteSize.Y
	if w < 10 then w = TOGGLE_DIAMETER end
	if h < 10 then h = TOGGLE_DIAMETER end
	local curX = coreToggleBtn.Position.X.Scale * vpW + coreToggleBtn.Position.X.Offset
	local curY = coreToggleBtn.Position.Y.Scale * vpH + coreToggleBtn.Position.Y.Offset
	local clusterH = h + HOP_BAR_GAP + HOP_BAR_HEIGHT + HOP_BAR_GAP + HOP_BAR_HEIGHT
	local clampedX = math.floor(math.clamp(curX, MARGIN, math.max(MARGIN, vpW - w - MARGIN)) + 0.5)
	local clampedY = math.floor(math.clamp(curY, MARGIN, math.max(MARGIN, vpH - clusterH - MARGIN)) + 0.5)
	coreToggleBtn.Position = UDim2.fromOffset(clampedX, clampedY)
	hopToggleBtn.Position = UDim2.fromOffset(clampedX, clampedY + h + HOP_BAR_GAP)
	achToggleBtn.Position = UDim2.fromOffset(clampedX, clampedY + h + HOP_BAR_GAP + HOP_BAR_HEIGHT + HOP_BAR_GAP)
end

refreshCoreToggleVisuals = function()
	local tInfo = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	coreToggleBtn.Active = true

	if not hasBatAvailable then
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

	if hopStatusState == "BUSY" then
		hopLabel.Text = "WAIT " .. tostring(hopCount)
		TweenService:Create(hopToggleBtn, tInfo, {
			BackgroundColor3 = Color3.fromRGB(255, 149, 0),
			BackgroundTransparency = 0.15,
		}):Play()
		TweenService:Create(hopStroke, tInfo, {
			Color = Color3.fromRGB(255, 214, 10),
			Transparency = 0.15,
			Thickness = 1.5,
		}):Play()
	elseif hopStatusState == "ERR" then
		hopLabel.Text = "ERR " .. tostring(hopCount)
		TweenService:Create(hopToggleBtn, tInfo, {
			BackgroundColor3 = Color3.fromRGB(160, 40, 35),
			BackgroundTransparency = 0.15,
		}):Play()
		TweenService:Create(hopStroke, tInfo, {
			Color = Color3.fromRGB(255, 69, 58),
			Transparency = 0.15,
			Thickness = 1.5,
		}):Play()
	elseif hopAutoEnabled then
		hopLabel.Text = "AUTO " .. tostring(hopCount)
		TweenService:Create(hopToggleBtn, tInfo, {
			BackgroundColor3 = Color3.fromRGB(52, 199, 89),
			BackgroundTransparency = 0.18,
		}):Play()
		TweenService:Create(hopStroke, tInfo, {
			Color = Color3.fromRGB(160, 240, 180),
			Transparency = 0.15,
			Thickness = 1.5,
		}):Play()
	else
		hopLabel.Text = "HOP " .. tostring(hopCount)
		TweenService:Create(hopToggleBtn, tInfo, {
			BackgroundColor3 = Color3.fromRGB(36, 36, 38),
			BackgroundTransparency = 0.28,
		}):Play()
		TweenService:Create(hopStroke, tInfo, {
			Color = Color3.fromRGB(72, 72, 78),
			Transparency = 0.45,
			Thickness = 1,
		}):Play()
	end
end

local function triggerAutoServerHop()
	if hopBusy or isDestroyed then return end
	local now = os.clock()
	if (now - lastHopAttemptAt) < HOP_TELEPORT_COOLDOWN then return end

	hopBusy = true
	lastHopAttemptAt = now
	hopStatusState = "BUSY"
	refreshCoreToggleVisuals()

	task.spawn(function()
		local target = fetchBestServer(game.PlaceId, false)
		if not target then
			target = fetchBestServer(game.PlaceId, true)
		end
		if not target then
			hopBusy = false
			hopStatusState = "ERR"
			refreshCoreToggleVisuals()
			task.delay(1.5, function()
				if not isDestroyed and not hopBusy then
					hopStatusState = "IDLE"
					refreshCoreToggleVisuals()
				end
			end)
			return
		end

		recentVisitedServers[game.JobId] = os.clock()
		recentVisitedServers[target.id] = os.clock()
		hopCount = saveHopCount(hopCount + 1)
		refreshCoreToggleVisuals()

		local ok = pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, target.id, player)
		end)

		if not ok then
			recentVisitedServers[target.id] = nil
			hopBusy = false
			hopStatusState = "ERR"
			refreshCoreToggleVisuals()
			task.delay(1.5, function()
				if not isDestroyed and not hopBusy then
					hopStatusState = "IDLE"
					refreshCoreToggleVisuals()
				end
			end)
		end
	end)
end

track(TeleportService.TeleportInitFailed:Connect(function(plr)
	if plr ~= player then return end
	hopBusy = false
	hopStatusState = "ERR"
	refreshCoreToggleVisuals()
	task.delay(1.5, function()
		if not isDestroyed and not hopBusy then
			hopStatusState = "IDLE"
			refreshCoreToggleVisuals()
		end
	end)
	task.delay(HOP_TELEPORT_COOLDOWN + 0.5, function()
		if not isDestroyed and hopAutoEnabled and not hopBusy then
			triggerAutoServerHop()
		end
	end)
end))

local function startHopWatcherLoop()
	if hopLoopTask then return end
	hopLoopTask = task.spawn(function()
		while not isDestroyed do
			if hopAutoEnabled and not hopBusy then
				local now = os.clock()
				if (now - lastHopCheckTick) >= HOP_CHECK_INTERVAL then
					lastHopCheckTick = now
					local playerCount = #Players:GetPlayers()
					local tooManyHighKills = hasTooManyHighKillPlayers()
					local killStagnant1h = isKillGainStagnantForOneHour(now)
					if playerCount < HOP_PLAYER_THRESHOLD or tooManyHighKills or killStagnant1h then
						if killStagnant1h then
							serverSessionStartAt = now
							serverStartKills = getPlayerKillsFromLeaderboard(player)
						end
						triggerAutoServerHop()
					end
				end
			end
			task.wait(0.5)
		end
		hopLoopTask = nil
	end)
end

local function forceReturnToPrimary()
	local now = os.clock()
	burstModeActive = false
	burstAnchorPinned = false
	pendingBurstAfterBat = false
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

local function startLoop()
	if hbConn then return end
	hbConn = RunService.Heartbeat:Connect(function()
		if isDestroyed or not running then return end
		local now = os.clock()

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

		if running and not doorWatchEnabled then
			doorWatchEnabled = true
			if not noPlayerSince then noPlayerSince = now end
		end
		if doorWatchEnabled or burstModeActive then
			if anyPlayerInUseRange then
				noPlayerSince = nil
			else
				if not noPlayerSince then
					noPlayerSince = now
				elseif not doorTriggerBusy and (now - noPlayerSince) >= NO_PLAYER_DETECT_TIMEOUT then
					noPlayerSince = now
					burstModeActive = false
					burstAnchorPinned = false
					doorTriggerBusy = false
					task.spawn(runPresetDoorAndReturn)
					return
				end
			end
		end

		if not cachedTool1 then
			return
		end

		setTargetHighlight(p2 or p1)

		if burstModeActive then
			syncDoorWatchWithBurst(true)
			cachedTool2 = cachedTool2 or findToolInContainers(FIXED_SLOT_2_NAME, FIXED_SLOT_2_CLASS)
			if not cachedTool2 then
				pendingBurstAfterBat = true
				task.spawn(function()
					acquireBatAtStep1AndReturnToBurst(true)
				end)
				return
			end
			if (now - burstStartedAt) >= BURST_MAX_WINDOW then
				forceReturnToPrimary()
				return
			end

			if part2 and (BURST_SPAM_INTERVAL <= 0 or (now - lastBurstSpamTick) >= BURST_SPAM_INTERVAL) then
				lastBurstSpamTick = now
				local equipOk, hpChanged = fireAimedSwapAttack(cachedTool2, p2, part2, now, true)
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
			local equipOk, hpChanged = fireAimedSwapAttack(cachedTool2, p2, part2, now, true)
			evaluateHitEnded(now, equipOk, hpChanged, false)
			return
		end

		if part1 and (now - lastPrimaryTick) >= PRIMARY_ATTACK_INTERVAL then
			lastPrimaryTick = now
			cachedTool1 = cachedTool1 or findToolInContainers(FIXED_SLOT_1_NAME, FIXED_SLOT_1_CLASS)
			local equipOk, hpChanged = fireAimedSwapAttack(cachedTool1, p1, part1, now, false)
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
	burstAnchorPinned = false
	pendingBurstAfterBat = false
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
	running = nextRunning
	saveRunningState(running)
	if running then
		lastPrimaryTick = 0
		burstModeActive = false
		doorWatchEnabled = true
		noPlayerSince = os.clock()
		doorTriggerBusy = false
		resetHitObservation(os.clock())
		bindFeedbackWatchers()
		startLoop()
		pendingBurstAfterBat = true
		if not cachedTool2 then
			task.spawn(function()
				acquireBatAtStep1AndReturnToBurst(true)
			end)
		else
			pendingBurstAfterBat = false
			burstModeActive = true
			burstStartedAt = os.clock()
			syncDoorWatchWithBurst(true)
		end
	else
		stopLoop()
	end
	refreshCoreToggleVisuals()
end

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
			setRunningState(not running)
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

track(hopToggleBtn.MouseButton1Click:Connect(function()
	hopAutoEnabled = saveHopAutoState(not hopAutoEnabled)
	lastHopCheckTick = 0
	refreshCoreToggleVisuals()
	if hopAutoEnabled and not hopBusy and #Players:GetPlayers() < HOP_PLAYER_THRESHOLD then
		triggerAutoServerHop()
	end
end))

do
	local cam = Workspace.CurrentCamera
	if cam then
		track(cam:GetPropertyChangedSignal("ViewportSize"):Connect(clampCorePosition))
	end
	clampCorePosition()
end

track(player.CharacterAdded:Connect(function()
	if isDestroyed then return end
	if not burstAnchorPinned then burstModeActive = false end
	disarmDoorWatch()
	cacheCleanedAfterEquip = false
	task.defer(function()
		bindFeedbackWatchers()
		if not refreshToolCache() then
			startMissingToolAutoRefresh()
		end
		if running then
			doorWatchEnabled = true
			noPlayerSince = os.clock()
			doorTriggerBusy = false
			startLoop()
		end
		refreshCoreToggleVisuals()
		clampCorePosition()
	end)
end))

bindFeedbackWatchers()
if not refreshToolCache() then
	startMissingToolAutoRefresh()
end
refreshCoreToggleVisuals()
startHopWatcherLoop()
if persistedRunningAuto then
	task.defer(function()
		if not isDestroyed and not running then
			refreshToolCache()
			running = true
			lastPrimaryTick = 0
			burstModeActive = false
			doorWatchEnabled = true
			noPlayerSince = os.clock()
			doorTriggerBusy = false
			resetHitObservation(os.clock())
			bindFeedbackWatchers()
			startLoop()
			refreshCoreToggleVisuals()
			pendingBurstAfterBat = true
			task.spawn(function()
				local deadline = os.clock() + 5.0
				while not isDestroyed and os.clock() < deadline do
					local _, _, r = getCharParts()
					if r and r.Parent then break end
					task.wait(0.15)
				end
				refreshToolCache()
				if not cachedTool2 then
					acquireBatAtStep1AndReturnToBurst(true)
				else
					pendingBurstAfterBat = false
					burstModeActive = true
					burstStartedAt = os.clock()
					syncDoorWatchWithBurst(true)
					refreshCoreToggleVisuals()
				end
			end)
		end
	end)
end

_G.__ATplus_Cleanup = function()
	isDestroyed = true
	running = false
	doorWatchEnabled = false
	doorTriggerBusy = false
	noPlayerSince = nil
	if missingRefreshTask then
		pcall(function() task.cancel(missingRefreshTask) end)
		missingRefreshTask = nil
	end
	if hopLoopTask then
		pcall(function() task.cancel(hopLoopTask) end)
		hopLoopTask = nil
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


-- ============================================================================
-- Anchor5s Module (Integrated into Ach bar below HOP; no separate GUI)
-- ============================================================================
do
	local ANCHOR_POS = Vector3.new(-177, 454, -125)
	local ANCHOR_CFRAME = CFrame.new(ANCHOR_POS)
	local START_DELAY = 5.0

	if _G.__Anchor5s_Cleanup then
		pcall(_G.__Anchor5s_Cleanup)
	end

	local destroyed = false
	local lockConn = nil
	local anchorEnabled = false
	local respawnTask = nil

	local function getParts()
		local char = player.Character
		if not char then return nil, nil, nil end
		return char, char:FindFirstChildOfClass("Humanoid"), char:FindFirstChild("HumanoidRootPart")
	end

	local function updateAchVisuals()
		local tInfo = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		if not achToggleBtn or not achToggleBtn.Parent then return end
		achLabel.Text = "Ach"
		if anchorEnabled then
			TweenService:Create(achToggleBtn, tInfo, {
				BackgroundColor3 = Color3.fromRGB(160, 40, 35),
				BackgroundTransparency = 0.15,
			}):Play()
			TweenService:Create(achStroke, tInfo, {
				Color = Color3.fromRGB(255, 69, 58),
				Transparency = 0.15,
				Thickness = 1.5,
			}):Play()
		else
			TweenService:Create(achToggleBtn, tInfo, {
				BackgroundColor3 = Color3.fromRGB(36, 36, 38),
				BackgroundTransparency = 0.28,
			}):Play()
			TweenService:Create(achStroke, tInfo, {
				Color = Color3.fromRGB(72, 72, 78),
				Transparency = 0.45,
				Thickness = 1,
			}):Play()
		end
	end

	local function applyAnchorKeepRotation(root, hum)
		if not root or not root.Parent then return end
		pcall(function()
			if hum then
				hum.Sit = false
				hum.PlatformStand = false
				if hum.Health > 0 then
					hum.WalkSpeed = 0
					hum.JumpPower = 0
				end
			end
			local rotOnly = root.CFrame - root.Position
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			root.CFrame = rotOnly + ANCHOR_POS
		end)
	end

	local function releaseAnchorOnly()
		anchorEnabled = false
		_G.__Anchor5s_Active = false
		if lockConn then
			pcall(function() lockConn:Disconnect() end)
			lockConn = nil
		end
		local _, hum, root = getParts()
		if root and root.Parent then
			pcall(function()
				root.Anchored = false
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
			end)
		end
		if hum and hum.Parent and hum.Health > 0 then
			pcall(function()
				hum.Sit = false
				hum.PlatformStand = false
				if hum.UseJumpPower then
					hum.JumpPower = 50
				end
				hum.WalkSpeed = 16
			end)
		end
		updateAchVisuals()
	end

	local function startAnchorLock()
		if lockConn then return end
		anchorEnabled = true
		_G.__Anchor5s_Active = true
		_G.__Anchor5s_Pos = ANCHOR_POS
		updateAchVisuals()
		lockConn = RunService.Heartbeat:Connect(function()
			if destroyed or not anchorEnabled then return end
			local _, hum, root = getParts()
			if not root or not root.Parent then return end
			if root.Anchored then
				pcall(function() root.Anchored = false end)
			end
			if (root.Position - ANCHOR_POS).Magnitude > 0.05 then
				applyAnchorKeepRotation(root, hum)
			else
				pcall(function()
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
				end)
			end
		end)
	end

	local function moveToAnchorThenLock(targetChar, attempts)
		local count = attempts or 12
		local char = targetChar or player.Character
		if not char then return end
		local root = char:FindFirstChild("HumanoidRootPart") or char:WaitForChild("HumanoidRootPart", 8)
		local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 8)
		if not root or not hum then return end

		for _ = 1, count do
			if destroyed then return end
			if char ~= player.Character then break end
			pcall(function()
				hum.Sit = false
				hum.PlatformStand = false
				root.Anchored = false
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
				root.CFrame = ANCHOR_CFRAME
			end)
			task.wait(0.05)
			if (root.Position - ANCHOR_POS).Magnitude <= 1.0 then
				break
			end
		end

		if destroyed or char ~= player.Character then return end
		applyAnchorKeepRotation(root, hum)
		startAnchorLock()
	end

	track(achToggleBtn.MouseButton1Click:Connect(function()
		if anchorEnabled then
			if respawnTask then
				pcall(function() task.cancel(respawnTask) end)
				respawnTask = nil
			end
			releaseAnchorOnly()
		else
			task.spawn(function()
				moveToAnchorThenLock(player.Character, 6)
			end)
		end
	end))

	local charAddedConn = player.CharacterAdded:Connect(function(newChar)
		if destroyed or not anchorEnabled then return end
		if lockConn then
			pcall(function() lockConn:Disconnect() end)
			lockConn = nil
		end
		task.spawn(function()
			moveToAnchorThenLock(newChar, 12)
		end)
	end)

	local function forceRespawnCharacter(oldChar, oldHum)
		if oldHum then
			pcall(function()
				oldHum.Sit = false
				oldHum.PlatformStand = false
				oldHum:SetStateEnabled(Enum.HumanoidStateType.Dead, true)
				oldHum.Health = 0
				oldHum:ChangeState(Enum.HumanoidStateType.Dead)
			end)
		end
		if oldChar then
			pcall(function() oldChar:BreakJoints() end)
		end
	end

	respawnTask = task.spawn(function()
		task.wait(START_DELAY)
		if destroyed then return end

		local oldChar, oldHum = getParts()
		forceRespawnCharacter(oldChar, oldHum)

		local deadline = os.clock() + 10.0
		local newChar = nil
		while not destroyed and os.clock() < deadline do
			local cur = player.Character
			if cur and cur ~= oldChar then
				local h = cur:FindFirstChildOfClass("Humanoid")
				local r = cur:FindFirstChild("HumanoidRootPart")
				if h and r and h.Health > 0 then
					newChar = cur
					break
				end
			end
			task.wait(0.06)
		end

		if destroyed then return end
		if not newChar then
			newChar = player.Character
			if not newChar then return end
		end
		moveToAnchorThenLock(newChar, 12)
	end)

	updateAchVisuals()

	_G.__Anchor5s_Cleanup = function()
		destroyed = true
		releaseAnchorOnly()
		if respawnTask then
			pcall(function() task.cancel(respawnTask) end)
			respawnTask = nil
		end
		if charAddedConn then
			pcall(function() charAddedConn:Disconnect() end)
			charAddedConn = nil
		end
	end
end
