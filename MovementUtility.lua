--!nonstrict
-- MovementUtility: LocalScript for StarterPlayer > StarterPlayerScripts
-- Runs in Studio, and for all players in the game set in MY_GAME_ID.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
print("[MovementUtility] starting")
if not player then
	warn("[MovementUtility] No LocalPlayer: this is running on the server. Use a LocalScript.")
	return
end

-- Everyone in YOUR game can use this. Put your game's ID here.
local MY_GAME_ID = 0

if not RunService:IsStudio() and game.GameId ~= MY_GAME_ID then
	warn(`[MovementUtility] Set MY_GAME_ID to {game.GameId} if this is your game`)
	return
end

local playerGui = player:WaitForChild("PlayerGui")

-- Close any earlier copy first
local old = playerGui:FindFirstChild("MovementUtility")
if old then
	local s = old:FindFirstChild("Shutdown")
	if s then s:Invoke() else old:Destroy() end
end

local state = { fly = false, noclip = false, flySpeed = 60, walk = nil, jump = nil }
local connections, character, humanoid, root = {}, nil, nil, nil
local defaults = {}
local flyConn, noclipConn, flyMover, flyGyro, flyAttach
local collisions = {}
local velocity = Vector3.zero
local held = {} -- on-screen up/down inputs

local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

local controls
task.spawn(function()
	local ok, result = pcall(function()
		return require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule")):GetControls()
	end)
	if ok then controls = result end
end)

---------------- UI helpers ----------------
local BG, CARD = Color3.fromRGB(22, 24, 33), Color3.fromRGB(34, 37, 50)
local ACCENT, OFF = Color3.fromRGB(80, 200, 140), Color3.fromRGB(85, 89, 108)
local WHITE = Color3.fromRGB(240, 242, 250)

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in props do o[k] = v end
	o.Parent = parent
	return o
end
local function round(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 10) }, o) end
local function tween(o, t, props)
	local tw = TweenService:Create(o, TweenInfo.new(t, Enum.EasingStyle.Quad), props)
	tw:Play()
	return tw
end
local function label(parent, text, pos, size, align)
	return new("TextLabel", {
		BackgroundTransparency = 1, Text = text, Position = pos, Size = size,
		Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = WHITE,
		TextXAlignment = align or Enum.TextXAlignment.Left,
	}, parent)
end
local function button(parent, text, pos, size, color)
	local b = new("TextButton", {
		Text = text, Position = pos, Size = size, BackgroundColor3 = color,
		Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = WHITE,
		AutoButtonColor = true, BorderSizePixel = 0,
	}, parent)
	round(b, 8)
	return b
end

local gui = new("ScreenGui", { Name = "MovementUtility", ResetOnSpawn = false, DisplayOrder = 20 }, playerGui)

local toasts = new("Frame", {
	BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(200, 120),
}, gui)
new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, toasts)

local toastCount = 0
local function notify(text)
	toastCount += 1
	local t = new("TextLabel", {
		Text = text, LayoutOrder = toastCount, Size = UDim2.new(1, 0, 0, 30),
		BackgroundColor3 = BG, BackgroundTransparency = 1, TextTransparency = 1,
		Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = WHITE,
	}, toasts)
	round(t, 8)
	tween(t, 0.2, { BackgroundTransparency = 0.15, TextTransparency = 0 })
	task.delay(1.8, function()
		if not t.Parent then return end
		tween(t, 0.3, { BackgroundTransparency = 1, TextTransparency = 1 }).Completed:Wait()
		t:Destroy()
	end)
end

---------------- Dragging (shared by window and sliders) ----------------
local activeInput, activeMove, activeEnd
local function isPress(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end
local function startDrag(input, onMove, onEnd)
	if activeInput then return end
	activeInput, activeMove, activeEnd = input, onMove, onEnd
end
connect(UIS.InputChanged, function(i)
	if not activeInput then return end
	if i == activeInput or (i.UserInputType == Enum.UserInputType.MouseMovement
		and activeInput.UserInputType == Enum.UserInputType.MouseButton1) then
		activeMove(i.Position)
	end
end)
connect(UIS.InputEnded, function(i)
	held[i] = nil
	if activeInput and (i == activeInput or (isPress(i) and i.UserInputType == activeInput.UserInputType
		and i.UserInputType == Enum.UserInputType.MouseButton1)) then
		local done = activeEnd
		activeInput, activeMove, activeEnd = nil, nil, nil
		if done then done() end
	end
end)

local function draggable(handle, target, onClick)
	connect(handle.InputBegan, function(input)
		if not isPress(input) then return end
		local from, origin, moved = input.Position, target.Position, false
		startDrag(input, function(p)
			local d = p - from
			if d.Magnitude > 6 then moved = true end
			target.Position = UDim2.new(origin.X.Scale, origin.X.Offset + d.X, origin.Y.Scale, origin.Y.Offset + d.Y)
		end, function()
			if not moved and onClick then onClick() end
		end)
	end)
end

---------------- Window ----------------
local W, H = 290, 392
local window = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(W, H), BackgroundColor3 = BG, Active = true,
}, gui)
round(window, 14)
local scale = new("UIScale", {}, window)
local function fitScale()
	local v = gui.AbsoluteSize
	return math.clamp(math.min((v.X - 16) / W, (v.Y - 16) / H), 0.5, 1)
end
scale.Scale = fitScale()

local header = new("Frame", { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Active = true }, window)
label(header, "Movement Utility", UDim2.fromOffset(14, 0), UDim2.new(1, -100, 1, 0))
local minBtn = button(header, "–", UDim2.new(1, -70, 0, 6), UDim2.fromOffset(28, 28), CARD)
local closeBtn = button(header, "X", UDim2.new(1, -36, 0, 6), UDim2.fromOffset(28, 28), Color3.fromRGB(190, 70, 80))
draggable(header, window)

local function card(y, height)
	local c = new("Frame", {
		Position = UDim2.fromOffset(10, y), Size = UDim2.new(1, -20, 0, height), BackgroundColor3 = CARD,
	}, window)
	round(c)
	return c
end

local function slider(parent, y, name, min, max, value, onChange)
	local text = label(parent, "", UDim2.fromOffset(10, y), UDim2.new(1, -80, 0, 20))
	local track = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
		Position = UDim2.fromOffset(16, y + 20), Size = UDim2.new(1, -32, 0, 26),
	}, parent)
	local bar = new("Frame", { Position = UDim2.new(0, 0, 0.5, -3), Size = UDim2.new(1, 0, 0, 6), BackgroundColor3 = OFF }, track)
	local fill = new("Frame", { BackgroundColor3 = ACCENT, Size = UDim2.fromScale(0, 1) }, bar)
	local knob = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(16, 16), BackgroundColor3 = WHITE }, bar)
	round(bar, 3); round(fill, 3); round(knob, 8)

	local function set(v)
		local f = math.clamp((v - min) / (max - min), 0, 1)
		text.Text = `{name}: {math.round(v * 10) / 10}`
		fill.Size = UDim2.fromScale(f, 1)
		knob.Position = UDim2.fromScale(f, 0.5)
	end
	set(value)
	connect(track.InputBegan, function(input)
		if not isPress(input) then return end
		local function move(p)
			local f = math.clamp((p.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
			local v = math.round(min + (max - min) * f)
			set(v)
			onChange(v)
		end
		startDrag(input, move)
		move(input.Position)
	end)
	return set
end

local function paintToggle(b, on)
	b.Text = on and "ON" or "OFF"
	tween(b, 0.2, { BackgroundColor3 = on and ACCENT or OFF })
end

---------------- Fly ----------------
local flyPad = new("Frame", {
	Visible = false, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -16, 0.4, 0), Size = UDim2.fromOffset(56, 120),
}, gui)
for _, info in { { "▲", 0, 1 }, { "▼", 64, -1 } } do
	local b = button(flyPad, info[1], UDim2.fromOffset(0, info[2]), UDim2.fromOffset(56, 56), BG)
	connect(b.InputBegan, function(i)
		if isPress(i) then held[i] = info[3] end
	end)
end

local function stopFly()
	if flyConn then flyConn:Disconnect(); flyConn = nil end
	for _, o in { flyMover, flyGyro, flyAttach } do o:Destroy() end
	flyMover, flyGyro, flyAttach = nil, nil, nil
	velocity = Vector3.zero
	table.clear(held)
	flyPad.Visible = false
	if humanoid then
		humanoid.PlatformStand = false
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
end

local function startFly()
	stopFly()
	if not (root and humanoid and humanoid.Health > 0) then return end
	flyAttach = new("Attachment", {}, root)
	flyMover = new("LinearVelocity", { Attachment0 = flyAttach, MaxForce = math.huge, VectorVelocity = Vector3.zero }, root)
	flyGyro = new("AlignOrientation", {
		Attachment0 = flyAttach, Mode = Enum.OrientationAlignmentMode.OneAttachment,
		MaxTorque = math.huge, Responsiveness = 25, CFrame = root.CFrame.Rotation,
	}, root)
	humanoid.PlatformStand = true
	flyPad.Visible = UIS.TouchEnabled

	flyConn = RunService.Heartbeat:Connect(function(dt)
		local cam = workspace.CurrentCamera
		if not cam or not flyMover then return end
		local dir
		if controls then
			dir = cam.CFrame:VectorToWorldSpace(controls:GetMoveVector())
		else
			dir = humanoid.MoveDirection
		end
		local up = 0
		if not UIS:GetFocusedTextBox() then
			if UIS:IsKeyDown(Enum.KeyCode.Space) then up += 1 end
			if UIS:IsKeyDown(Enum.KeyCode.LeftControl) or UIS:IsKeyDown(Enum.KeyCode.Q) then up -= 1 end
		end
		for _, v in held do up += v end
		dir += Vector3.yAxis * math.clamp(up, -1, 1)
		if dir.Magnitude > 1 then dir = dir.Unit end
		velocity = velocity:Lerp(dir * state.flySpeed, 1 - math.exp(-10 * dt))
		flyMover.VectorVelocity = velocity
		flyGyro.CFrame = cam.CFrame.Rotation
	end)
end

---------------- Noclip ----------------
local function stopNoclip()
	if noclipConn then noclipConn:Disconnect(); noclipConn = nil end
	for part in collisions do
		if part.Parent then part.CanCollide = true end
	end
	table.clear(collisions)
end

local function startNoclip()
	stopNoclip()
	noclipConn = RunService.Stepped:Connect(function()
		if not character then return end
		for _, p in character:GetDescendants() do
			if p:IsA("BasePart") and p.CanCollide then
				collisions[p] = true
				p.CanCollide = false
			end
		end
	end)
end

---------------- Walk / Jump ----------------
local function applyStats()
	if not humanoid then return end
	if state.walk then humanoid.WalkSpeed = state.walk end
	if state.jump then
		humanoid.UseJumpPower = true
		humanoid.JumpPower = state.jump
	end
end

---------------- Sections ----------------
local flyCard = card(42, 98)
label(flyCard, "Fly", UDim2.fromOffset(10, 8), UDim2.fromOffset(100, 28))
local flyBtn = button(flyCard, "OFF", UDim2.new(1, -74, 0, 8), UDim2.fromOffset(64, 28), OFF)
slider(flyCard, 44, "Flight speed", 10, 250, state.flySpeed, function(v) state.flySpeed = v end)

local noclipCard = card(148, 46)
label(noclipCard, "Noclip", UDim2.fromOffset(10, 9), UDim2.fromOffset(100, 28))
local noclipBtn = button(noclipCard, "OFF", UDim2.new(1, -74, 0, 9), UDim2.fromOffset(64, 28), OFF)

local walkCard = card(202, 86)
local setWalk = slider(walkCard, 22, "WalkSpeed", 0, 200, 16, function(v) state.walk = v; applyStats() end)
local walkReset = button(walkCard, "Reset", UDim2.new(1, -66, 0, 8), UDim2.fromOffset(56, 24), OFF)

local jumpCard = card(296, 86)
local setJump = slider(jumpCard, 22, "JumpPower", 0, 300, 50, function(v) state.jump = v; applyStats() end)
local jumpReset = button(jumpCard, "Reset", UDim2.new(1, -66, 0, 8), UDim2.fromOffset(56, 24), OFF)

connect(flyBtn.Activated, function()
	state.fly = not state.fly
	if state.fly then startFly() else stopFly() end
	paintToggle(flyBtn, state.fly)
	notify(state.fly and "Fly Enabled" or "Fly Disabled")
end)
connect(noclipBtn.Activated, function()
	state.noclip = not state.noclip
	if state.noclip then startNoclip() else stopNoclip() end
	paintToggle(noclipBtn, state.noclip)
	notify(state.noclip and "Noclip Enabled" or "Noclip Disabled")
end)

local function resetWalk()
	state.walk = nil
	if humanoid and defaults.walk then humanoid.WalkSpeed = defaults.walk end
	setWalk(defaults.walk or 16)
end
local function resetJump()
	state.jump = nil
	if humanoid and defaults.jump then
		humanoid.JumpPower = defaults.jump
		humanoid.JumpHeight = defaults.height
		humanoid.UseJumpPower = defaults.useJump
	end
	setJump(defaults.jump or 50)
end
connect(walkReset.Activated, function() resetWalk(); notify("WalkSpeed Reset") end)
connect(jumpReset.Activated, function() resetJump(); notify("JumpPower Reset") end)

---------------- Respawn ----------------
local function onCharacter(char)
	stopFly()
	table.clear(collisions)
	character, humanoid, root = char, nil, nil
	local h = char:WaitForChild("Humanoid", 10)
	local r = char:WaitForChild("HumanoidRootPart", 10)
	if character ~= char or not (h and r) or not gui.Parent then return end
	humanoid, root = h, r
	defaults = { walk = h.WalkSpeed, jump = h.JumpPower, height = h.JumpHeight, useJump = h.UseJumpPower }
	setWalk(state.walk or defaults.walk)
	setJump(state.jump or defaults.jump)
	applyStats()
	if state.fly then startFly() end
	connect(h.Died, stopFly)
end
connect(player.CharacterAdded, onCharacter)
if player.Character then task.spawn(onCharacter, player.Character) end

---------------- Minimize / close ----------------
local bubble = button(gui, "MU", UDim2.new(0, 40, 0.35, 0), UDim2.fromOffset(52, 52), ACCENT)
bubble.AnchorPoint = Vector2.new(0.5, 0.5)
bubble.Visible = false
round(bubble, 26)

connect(minBtn.Activated, function()
	tween(scale, 0.2, { Scale = 0 }).Completed:Wait()
	window.Visible = false
	bubble.Visible = true
end)
draggable(bubble, bubble, function()
	bubble.Visible = false
	window.Visible = true
	tween(scale, 0.2, { Scale = fitScale() })
end)
connect(gui:GetPropertyChangedSignal("AbsoluteSize"), function()
	if window.Visible then scale.Scale = fitScale() end
end)

local function cleanup()
	if not gui.Parent then return end
	stopFly()
	stopNoclip()
	if state.walk then resetWalk() end
	if state.jump then resetJump() end
	for _, c in connections do c:Disconnect() end
	gui:Destroy()
end
connect(closeBtn.Activated, cleanup)
print("[MovementUtility] GUI loaded")
new("BindableFunction", { Name = "Shutdown", OnInvoke = cleanup }, gui)
