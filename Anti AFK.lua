--!strict
-- PvP Guard (UI Master Toggle + Anti-Slap + Strong Anti-Ice) - LocalScript
-- 위치: StarterPlayer > StarterPlayerScripts

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local MASTER_ENABLED = true

local KILL_KEYWORDS = {
	"kill", "killer", "lava", "acid", "void", "death", "dead",
	"spike", "spikes", "saw", "banana", "mine", "bomb", "tnt", "hazard",
}

local SLAP_FORCE_KEYWORDS = {
	"slap", "knock", "kb", "push", "yeet", "fling", "hit", "impulse", "launch",
}

local DEFAULT_WALKSPEED = 16
local DEFAULT_JUMPPOWER = 50
local MAX_KB_SPEED = 24
local MAX_SLAP_ANGULAR_SPEED = 6

local trackedParts: { [BasePart]: { canCollide: boolean, canTouch: boolean, customPhys: PhysicalProperties? } } = {}
local savedMotors: { [Motor6D]: boolean } = {}
local cachedParts: { BasePart } = {}
local cachedMotors: { Motor6D } = {}
local lastFloorMat: Enum.Material = Enum.Material.Air
local prevHorizVel = Vector3.zero
local scanAccum = 0

local refreshMasterUI: (() -> ())? = nil

local function rememberPart(part: BasePart)
	if trackedParts[part] then return end
	trackedParts[part] = {
		canCollide = part.CanCollide,
		canTouch = part.CanTouch,
		customPhys = part.CustomPhysicalProperties,
	}
end

local function restoreAll()
	for part, saved in pairs(trackedParts) do
		if part and part.Parent then
			pcall(function()
				part.CanCollide = saved.canCollide
				part.CanTouch = saved.canTouch
				part.CustomPhysicalProperties = saved.customPhys
			end)
		end
	end
	table.clear(trackedParts)

	for motor, wasEnabled in pairs(savedMotors) do
		if motor and motor.Parent then
			pcall(function()
				motor.Enabled = wasEnabled
			end)
		end
	end
	table.clear(savedMotors)
	prevHorizVel = Vector3.zero
end

local function rebuildCharCache(char: Model)
	table.clear(cachedParts)
	table.clear(cachedMotors)
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("BasePart") then
			table.insert(cachedParts, desc)
		elseif desc:IsA("Motor6D") then
			table.insert(cachedMotors, desc)
		end
	end
end

local function setMasterEnabled(enabled: boolean)
	MASTER_ENABLED = enabled
	if not MASTER_ENABLED then
		restoreAll()
	elseif player.Character then
		rebuildCharCache(player.Character)
	end
	if refreshMasterUI then
		refreshMasterUI()
	end
end

local function looksLikeKillbrick(part: BasePart): boolean
	local name = string.lower(part.Name)
	for _, kw in ipairs(KILL_KEYWORDS) do
		if string.find(name, kw, 1, true) then
			return true
		end
	end
	local parent = part.Parent
	if parent and parent:IsA("Model") then
		local pName = string.lower(parent.Name)
		for _, kw in ipairs(KILL_KEYWORDS) do
			if string.find(pName, kw, 1, true) then
				return true
			end
		end
	end
	return false
end

local function isSlapMover(inst: Instance): boolean
	if inst:IsA("BodyMover")
		or inst:IsA("LinearVelocity")
		or inst:IsA("VectorForce")
		or inst:IsA("AlignPosition")
		or inst:IsA("AngularVelocity")
		or inst:IsA("AlignOrientation") then
		return true
	end
	local lower = string.lower(inst.Name)
	for _, kw in ipairs(SLAP_FORCE_KEYWORDS) do
		if string.find(lower, kw, 1, true) then
			return true
		end
	end
	return false
end

local function isOtherPlayerPart(part: BasePart, myChar: Model): boolean
	for _, plr in ipairs(Players:GetPlayers()) do
		local c = plr.Character
		if plr ~= player and c and part:IsDescendantOf(c) and c ~= myChar then
			return true
		end
	end
	return false
end

local function killExternalForces(root: BasePart, char: Model)
	for _, inst in ipairs(root:GetChildren()) do
		if isSlapMover(inst) then
			inst:Destroy()
		end
	end
	for _, inst in ipairs(char:GetChildren()) do
		if isSlapMover(inst) then
			inst:Destroy()
		end
	end
end

local function applyAntiSlapAndKnockback(char: Model, hum: Humanoid, root: BasePart)
	killExternalForces(root, char)

	if root.AssemblyAngularVelocity.Magnitude > MAX_SLAP_ANGULAR_SPEED then
		root.AssemblyAngularVelocity = root.AssemblyAngularVelocity.Unit * MAX_SLAP_ANGULAR_SPEED
	end

	local vel = root.AssemblyLinearVelocity
	local horiz = Vector3.new(vel.X, 0, vel.Z)
	local moveDir = hum.MoveDirection
	local targetSpeed = (moveDir.Magnitude > 0.05) and math.max(hum.WalkSpeed, DEFAULT_WALKSPEED) or 0
	local expectedMax = math.max(MAX_KB_SPEED, hum.WalkSpeed * 1.3)

	-- 급격한 슬랩 델타(순간 넉백 킥) 감지
	local deltaFromPrev = (horiz - prevHorizVel).Magnitude
	local isSuddenSlap = (deltaFromPrev > 26 and horiz.Magnitude > expectedMax * 0.85)

	if horiz.Magnitude > expectedMax or isSuddenSlap then
		local desiredHoriz = (moveDir.Magnitude > 0.05)
			and (moveDir.Unit * math.min(horiz.Magnitude, math.max(targetSpeed, MAX_KB_SPEED)))
			or (horiz.Unit * math.min(horiz.Magnitude * 0.25, 6))
		local safeY = math.clamp(vel.Y, -65, hum.JumpPower > 0 and hum.JumpPower or 55)
		root.AssemblyLinearVelocity = Vector3.new(desiredHoriz.X, safeY, desiredHoriz.Z)
		root.AssemblyAngularVelocity = Vector3.zero
		horiz = Vector3.new(desiredHoriz.X, 0, desiredHoriz.Z)
	end

	prevHorizVel = horiz
end

local function applyRagdollAndStunGuard(hum: Humanoid)
	if hum.PlatformStand then
		hum.PlatformStand = false
	end
	if hum.Sit then
		hum.Sit = false
	end

	local st = hum:GetState()
	if st == Enum.HumanoidStateType.Ragdoll
		or st == Enum.HumanoidStateType.FallingDown
		or st == Enum.HumanoidStateType.Physics then
		hum:ChangeState(Enum.HumanoidStateType.GettingUp)
	end

	if hum.WalkSpeed <= 2 then
		hum.WalkSpeed = DEFAULT_WALKSPEED
	end
	if hum.UseJumpPower then
		if hum.JumpPower <= 2 then
			hum.JumpPower = DEFAULT_JUMPPOWER
		end
	elseif hum.JumpHeight <= 0.5 then
		hum.JumpHeight = 7.2
	end

	for _, motor in ipairs(cachedMotors) do
		if motor.Parent then
			if savedMotors[motor] == nil then
				savedMotors[motor] = motor.Enabled
			end
			if not motor.Enabled then
				motor.Enabled = true
			end
		end
	end
end

local function applyIceGuard(hum: Humanoid, root: BasePart, dt: number)
	local floorMat = hum.FloorMaterial
	local isIce = (floorMat == Enum.Material.Ice) or (floorMat == Enum.Material.Glacier)

	if floorMat ~= lastFloorMat then
		lastFloorMat = floorMat
		local highGrip = PhysicalProperties.new(2.0, 2.0, 0.0, 100, 100)
		for _, part in ipairs(cachedParts) do
			if part.Parent then
				rememberPart(part)
				if isIce then
					part.CustomPhysicalProperties = highGrip
				else
					local saved = trackedParts[part]
					part.CustomPhysicalProperties = saved and saved.customPhys or nil
				end
			end
		end
	end

	if isIce then
		local v = root.AssemblyLinearVelocity
		local horiz = Vector3.new(v.X, 0, v.Z)
		local moveDir = hum.MoveDirection
		local desiredSpeed = math.max(hum.WalkSpeed, DEFAULT_WALKSPEED)

		if moveDir.Magnitude < 0.05 then
			local damp = math.clamp(1 - dt * 14, 0, 1)
			root.AssemblyLinearVelocity = Vector3.new(horiz.X * damp, v.Y, horiz.Z * damp)
		else
			local desiredHoriz = moveDir.Unit * math.min(horiz.Magnitude, desiredSpeed)
			local blended = horiz:Lerp(desiredHoriz, math.clamp(dt * 12, 0, 1))
			if horiz.Magnitude > desiredSpeed * 1.15 then
				blended = moveDir.Unit * desiredSpeed
			end
			root.AssemblyLinearVelocity = Vector3.new(blended.X, v.Y, blended.Z)
		end
	end
end

local function scanNearby(char: Model, origin: Vector3)
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }

	local parts = workspace:GetPartBoundsInRadius(origin, 20, params)
	for _, part in ipairs(parts) do
		if not part:IsA("BasePart") then continue end
		if looksLikeKillbrick(part) then
			rememberPart(part)
			part.CanTouch = false
			part.CanCollide = false
		elseif isOtherPlayerPart(part, char) then
			rememberPart(part)
			part.CanCollide = false
		end
	end
end

local function buildMasterUI()
	local old = playerGui:FindFirstChild("PvPMasterUI")
	if old then old:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "PvPMasterUI"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	local panel = Instance.new("Frame")
	panel.Name = "MasterPanel"
	panel.Size = UDim2.fromOffset(196, 52)
	panel.Position = UDim2.new(0, 16, 0.5, -26)
	panel.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	panel.BackgroundTransparency = 0.08
	panel.BorderSizePixel = 0
	panel.Active = true
	panel.Parent = gui

	Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(70, 78, 96)
	stroke.Thickness = 1
	stroke.Parent = panel

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -12, 1, -12)
	btn.Position = UDim2.fromOffset(6, 6)
	btn.BorderSizePixel = 0
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 13
	btn.TextColor3 = Color3.fromRGB(245, 248, 255)
	btn.AutoButtonColor = true
	btn.Parent = panel

	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 7)

	local function refresh()
		btn.Text = MASTER_ENABLED and "MASTER GUARD : ON" or "MASTER GUARD : OFF"
		btn.BackgroundColor3 = MASTER_ENABLED and Color3.fromRGB(34, 122, 78) or Color3.fromRGB(76, 42, 46)
		stroke.Color = MASTER_ENABLED and Color3.fromRGB(64, 190, 125) or Color3.fromRGB(145, 76, 84)
	end
	refreshMasterUI = refresh

	local activeInput: InputObject? = nil
	local dragging = false
	local dragStart = Vector2.zero
	local startPos = panel.Position

	btn.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			activeInput = input
			dragging = false
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPos = panel.Position
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if activeInput and input == activeInput and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStart
			if delta.Magnitude > 6 then
				dragging = true
			end
			if dragging then
				panel.Position = UDim2.new(
					startPos.X.Scale,
					startPos.X.Offset + delta.X,
					startPos.Y.Scale,
					startPos.Y.Offset + delta.Y
				)
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if activeInput and input == activeInput then
			local wasDragging = dragging
			activeInput = nil
			dragging = false
			if not wasDragging then
				setMasterEnabled(not MASTER_ENABLED)
			end
		end
	end)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not gameProcessed and input.KeyCode == Enum.KeyCode.RightShift then
			gui.Enabled = not gui.Enabled
		end
	end)

	refresh()
end

local function onChar(char: Model)
	local hum = char:WaitForChild("Humanoid", 5) :: Humanoid?
	local root = char:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	if not hum or not root then return end

	DEFAULT_WALKSPEED = hum.WalkSpeed > 4 and hum.WalkSpeed or 16
	DEFAULT_JUMPPOWER = hum.JumpPower > 4 and hum.JumpPower or 50
	lastFloorMat = Enum.Material.Air
	prevHorizVel = Vector3.zero
	rebuildCharCache(char)

	char.DescendantAdded:Connect(function(desc)
		if desc:IsA("BasePart") then
			table.insert(cachedParts, desc)
		elseif desc:IsA("Motor6D") then
			table.insert(cachedMotors, desc)
		elseif MASTER_ENABLED and isSlapMover(desc) then
			task.defer(function()
				if desc and desc.Parent then
					desc:Destroy()
				end
			end)
		end
	end)
end

buildMasterUI()

if player.Character then
	task.spawn(onChar, player.Character)
end
player.CharacterAdded:Connect(function(char)
	restoreAll()
	task.spawn(onChar, char)
end)

RunService.RenderStepped:Connect(function(dt)
	if not MASTER_ENABLED then return end
	local char = player.Character
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not root or hum.Health <= 0 then return end

	applyRagdollAndStunGuard(hum)
	applyAntiSlapAndKnockback(char, hum, root)
	applyIceGuard(hum, root, dt)

	scanAccum += dt
	if scanAccum >= 0.3 then
		scanAccum = 0
		scanNearby(char, root.Position)
	end
end)
