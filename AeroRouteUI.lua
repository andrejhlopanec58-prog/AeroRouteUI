-- LocalScript: Aero Route + ProximityPrompt + Jump Recorder (Final Merged Build)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer
local SAVE_KEY = "AeroRouteSave_v1"

local Config = {
	SampleInterval = 0.05,
	PromptSearchRadius = 18,
	AutoSaveOnStop = true,
	LoopPlayback = false,
	InteractKey = Enum.KeyCode.E,
	MoveMode = "Lerp",
	PositionLerp = 0.35,
	RotationLerp = 0.25,
	MoveToRefresh = 0.15,
	JumpCooldown = 0.18,
	JumpBoostLock = 0.22,
}

local State = {
	Recording = false,
	Playing = false,
	StartTime = 0,
	LastSample = 0,
	LastJumpImpulseTime = 0,
	Frames = {},
	Prompts = {},
	Jumps = {},
	SavedRoutes = {},
	ActiveSlot = "Slot1",
}

local HasFileAPI = (typeof(writefile) == "function")
	and (typeof(readfile) == "function")
	and (typeof(isfile) == "function")

local function getPlayerGui()
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if not pg then pg = player:WaitForChild("PlayerGui", 10) end
	return pg
end

local function getRoot()
	local char = player.Character
	if not char then return nil end
	return char:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid()
	local char = player.Character
	if not char then return nil end
	return char:FindFirstChildOfClass("Humanoid")
end

local function serializeRoute(frames, prompts, jumps)
	local outFrames = table.create(#frames)
	for i, f in ipairs(frames) do
		outFrames[i] = { t = f.t, c = { f.cf:GetComponents() } }
	end
	local outPrompts = table.create(#prompts)
	for i, p in ipairs(prompts) do
		outPrompts[i] = { t = p.t, pos = { p.pos.X, p.pos.Y, p.pos.Z }, name = p.name }
	end
	local outJumps = table.create(#jumps)
	for i, j in ipairs(jumps) do
		outJumps[i] = { t = j.t, yVel = j.yVel }
	end
	return HttpService:JSONEncode({ frames = outFrames, prompts = outPrompts, jumps = outJumps })
end

local function deserializeRoute(raw)
	local ok, data = pcall(function() return HttpService:JSONDecode(raw) end)
	if not ok or type(data) ~= "table" then return nil end

	local frames = {}
	for _, item in ipairs(data.frames or {}) do
		if type(item.c) == "table" and #item.c == 12 then
			table.insert(frames, { t = tonumber(item.t) or 0, cf = CFrame.new(unpack(item.c)) })
		end
	end

	local prompts = {}
	for _, item in ipairs(data.prompts or {}) do
		local posTbl = item.pos or { 0, 0, 0 }
		table.insert(prompts, {
			t = tonumber(item.t) or 0,
			pos = Vector3.new(posTbl[1] or 0, posTbl[2] or 0, posTbl[3] or 0),
			name = tostring(item.name or ""),
		})
	end

	local jumps = {}
	for _, item in ipairs(data.jumps or {}) do
		table.insert(jumps, { t = tonumber(item.t) or 0, yVel = tonumber(item.yVel) or 45 })
	end

	return { frames = frames, prompts = prompts, jumps = jumps }
end

local function cloneCurrentRoute()
	local clonedFrames = table.create(#State.Frames)
	for i, f in ipairs(State.Frames) do clonedFrames[i] = { t = f.t, cf = f.cf } end
	local clonedPrompts = table.create(#State.Prompts)
	for i, p in ipairs(State.Prompts) do
		clonedPrompts[i] = { t = p.t, pos = p.pos, name = p.name, object = p.object }
	end
	local clonedJumps = table.create(#State.Jumps)
	for i, j in ipairs(State.Jumps) do clonedJumps[i] = { t = j.t, yVel = j.yVel } end
	return clonedFrames, clonedPrompts, clonedJumps
end

local function persistSlot(slotName)
	local clonedFrames, clonedPrompts, clonedJumps = cloneCurrentRoute()
	State.SavedRoutes[slotName] = { frames = clonedFrames, prompts = clonedPrompts, jumps = clonedJumps }
	if HasFileAPI then
		local path = SAVE_KEY .. "_" .. slotName .. ".json"
		pcall(writefile, path, serializeRoute(clonedFrames, clonedPrompts, clonedJumps))
	end
end

local function loadSlot(slotName)
	if HasFileAPI then
		local path = SAVE_KEY .. "_" .. slotName .. ".json"
		local exists = false
		pcall(function() exists = isfile(path) end)
		if exists then
			local ok, content = pcall(readfile, path)
			if ok and content then
				local decoded = deserializeRoute(content)
				if decoded and #decoded.frames > 0 then
					State.Frames = decoded.frames
					State.Prompts = decoded.prompts
					State.Jumps = decoded.jumps
					return true
				end
			end
		end
	end

	local mem = State.SavedRoutes[slotName]
	if mem and #mem.frames > 0 then
		State.Frames = table.clone(mem.frames)
		State.Prompts = table.clone(mem.prompts)
		State.Jumps = table.clone(mem.jumps or {})
		return true
	end
	return false
end

local ConfigManager = { FileName = "AeroRoute_SharedProfile.json" }

local function captureConfig()
	return {
		SampleInterval = Config.SampleInterval,
		PromptSearchRadius = Config.PromptSearchRadius,
		AutoSaveOnStop = Config.AutoSaveOnStop,
		LoopPlayback = Config.LoopPlayback,
		InteractKey = Config.InteractKey.Name,
		MoveMode = Config.MoveMode,
		PositionLerp = Config.PositionLerp,
		RotationLerp = Config.RotationLerp,
		MoveToRefresh = Config.MoveToRefresh,
		JumpCooldown = Config.JumpCooldown,
		JumpBoostLock = Config.JumpBoostLock,
	}
end

local function applyConfig(tbl)
	if type(tbl) ~= "table" then return end
	if type(tbl.SampleInterval) == "number" then Config.SampleInterval = math.clamp(tbl.SampleInterval, 0.01, 1) end
	if type(tbl.PromptSearchRadius) == "number" then Config.PromptSearchRadius = math.clamp(tbl.PromptSearchRadius, 1, 200) end
	if type(tbl.AutoSaveOnStop) == "boolean" then Config.AutoSaveOnStop = tbl.AutoSaveOnStop end
	if type(tbl.LoopPlayback) == "boolean" then Config.LoopPlayback = tbl.LoopPlayback end
	if type(tbl.MoveMode) == "string" and (tbl.MoveMode == "Lerp" or tbl.MoveMode == "MoveTo") then Config.MoveMode = tbl.MoveMode end
	if type(tbl.PositionLerp) == "number" then Config.PositionLerp = math.clamp(tbl.PositionLerp, 0.05, 1) end
	if type(tbl.RotationLerp) == "number" then Config.RotationLerp = math.clamp(tbl.RotationLerp, 0.05, 1) end
	if type(tbl.MoveToRefresh) == "number" then Config.MoveToRefresh = math.clamp(tbl.MoveToRefresh, 0.02, 2) end
	if type(tbl.JumpCooldown) == "number" then Config.JumpCooldown = math.clamp(tbl.JumpCooldown, 0.05, 2) end
	if type(tbl.JumpBoostLock) == "number" then Config.JumpBoostLock = math.clamp(tbl.JumpBoostLock, 0.05, 1) end
	if type(tbl.InteractKey) == "string" then
		local ok, key = pcall(function() return Enum.KeyCode[tbl.InteractKey] end)
		if ok and typeof(key) == "EnumItem" then Config.InteractKey = key end
	end
end

function ConfigManager:ExportJSON(includeRoute)
	local payload = { version = 2, activeSlot = State.ActiveSlot, config = captureConfig() }
	if includeRoute ~= false then
		local outFrames = table.create(#State.Frames)
		for i, f in ipairs(State.Frames) do outFrames[i] = { t = f.t, c = { f.cf:GetComponents() } } end
		local outPrompts = table.create(#State.Prompts)
		for i, p in ipairs(State.Prompts) do outPrompts[i] = { t = p.t, pos = { p.pos.X, p.pos.Y, p.pos.Z }, name = p.name } end
		local outJumps = table.create(#State.Jumps)
		for i, j in ipairs(State.Jumps) do outJumps[i] = { t = j.t, yVel = j.yVel } end
		payload.route = { frames = outFrames, prompts = outPrompts, jumps = outJumps }
	end
	return HttpService:JSONEncode(payload)
end

function ConfigManager:ImportJSON(rawJson)
	if type(rawJson) ~= "string" or rawJson == "" then return false, "empty" end
	local ok, data = pcall(function() return HttpService:JSONDecode(rawJson) end)
	if not ok or type(data) ~= "table" then return false, "invalid_json" end
	applyConfig(data.config)
	if type(data.activeSlot) == "string" and data.activeSlot ~= "" then State.ActiveSlot = data.activeSlot end

	if type(data.route) == "table" then
		local frames = {}
		for _, item in ipairs(data.route.frames or {}) do
			if type(item.c) == "table" and #item.c == 12 then
				table.insert(frames, { t = tonumber(item.t) or 0, cf = CFrame.new(unpack(item.c)) })
			end
		end
		local prompts = {}
		for _, item in ipairs(data.route.prompts or {}) do
			local posTbl = item.pos or { 0, 0, 0 }
			table.insert(prompts, {
				t = tonumber(item.t) or 0,
				pos = Vector3.new(posTbl[1] or 0, posTbl[2] or 0, posTbl[3] or 0),
				name = tostring(item.name or ""),
			})
		end
		local jumps = {}
		for _, item in ipairs(data.route.jumps or {}) do
			table.insert(jumps, { t = tonumber(item.t) or 0, yVel = tonumber(item.yVel) or 45 })
		end
		if #frames > 0 then State.Frames, State.Prompts, State.Jumps = frames, prompts, jumps end
	end
	return true, "ok"
end

function ConfigManager:SaveShared()
	local encoded = self:ExportJSON(true)
	State.SavedRoutes["_SHARED_CFG"] = encoded
	if HasFileAPI then pcall(writefile, self.FileName, encoded) end
	return encoded
end

function ConfigManager:LoadShared()
	if HasFileAPI then
		local exists = false
		pcall(function() exists = isfile(self.FileName) end)
		if exists then
			local ok, raw = pcall(readfile, self.FileName)
			if ok and raw then return self:ImportJSON(raw) end
		end
	end
	local cached = State.SavedRoutes["_SHARED_CFG"]
	if cached then return self:ImportJSON(cached) end
	return false, "not_found"
end

local function recordPromptEvent(prompt)
	if not State.Recording then return end
	local root = getRoot()
	local pos = root and root.Position or Vector3.zero
	if prompt and prompt:IsA("ProximityPrompt") and prompt.Parent and prompt.Parent:IsA("BasePart") then pos = prompt.Parent.Position end
	table.insert(State.Prompts, { t = os.clock() - State.StartTime, pos = pos, name = prompt and prompt.Name or "", object = prompt })
end

local function recordJumpEvent()
	if not State.Recording then return end
	local root = getRoot()
	local yVel = root and root.AssemblyLinearVelocity.Y or 50
	local t = os.clock() - State.StartTime
	local last = State.Jumps[#State.Jumps]
	if last and (t - last.t) < Config.JumpCooldown then return end
	table.insert(State.Jumps, { t = t, yVel = math.max(yVel, 35) })
end

local function safeTriggerJump(hum, root, jumpEntry)
	if not hum then return end
	pcall(function()
		hum.Jump = true
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
	end)
	if root then
		local v = root.AssemblyLinearVelocity
		local targetY = math.max(v.Y, (jumpEntry and jumpEntry.yVel) or 45)
		root.AssemblyLinearVelocity = Vector3.new(v.X, targetY, v.Z)
		State.LastJumpImpulseTime = os.clock()
	end
end

local function findBestPromptNear(pos, preferredName)
	local best, bestDist = nil, Config.PromptSearchRadius
	for _, desc in ipairs(workspace:GetDescendants()) do
		if desc:IsA("ProximityPrompt") and desc.Enabled then
			local parent = desc.Parent
			local pPos = (parent and parent:IsA("BasePart") and parent.Position) or nil
			if pPos then
				local dist = (pPos - pos).Magnitude
				if dist <= bestDist then
					if preferredName ~= "" and desc.Name == preferredName then return desc end
					bestDist = dist
					best = desc
				end
			end
		end
	end
	return best
end

local function safeFirePrompt(entry)
	local prompt = entry.object
	if not (prompt and prompt:IsDescendantOf(workspace) and prompt:IsA("ProximityPrompt")) then
		prompt = findBestPromptNear(entry.pos, entry.name)
	end
	if prompt and typeof(fireproximityprompt) == "function" then pcall(fireproximityprompt, prompt) end
end

local function sampleInterpolatedCFrame(frames, elapsed)
	local count = #frames
	if count == 0 then return nil end
	if elapsed <= frames[1].t then return frames[1].cf end
	if elapsed >= frames[count].t then return frames[count].cf end
	local lo, hi = 1, count
	while lo + 1 < hi do
		local mid = (lo + hi) // 2
		if frames[mid].t <= elapsed then lo = mid else hi = mid end
	end
	local a = frames[lo]
	local b = frames[hi]
	local span = math.max(b.t - a.t, 1e-4)
	local t = math.clamp((elapsed - a.t) / span, 0, 1)
	local pos = a.cf.Position:Lerp(b.cf.Position, t)
	local rot = a.cf.Rotation:Lerp(b.cf.Rotation, t)
	return CFrame.new(pos) * rot
end

local function buildUI()
	local pg = getPlayerGui()
	if not pg then
		warn("[AeroRouteUI] PlayerGui not found")
		return function() end
	end

	local old = pg:FindFirstChild("AeroRouteUI")
	if old then old:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "AeroRouteUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 9999
	gui.Enabled = true
	gui.Parent = pg

	local frame = Instance.new("Frame")
	frame.Name = "Main"
	frame.Size = UDim2.fromOffset(250, 250)
	frame.Position = UDim2.fromOffset(20, 120)
	frame.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
	frame.BorderSizePixel = 0
	frame.Active = true
	frame.Draggable = true
	frame.Visible = true
	frame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -20, 0, 28)
	title.Position = UDim2.fromOffset(10, 4)
	title.BackgroundTransparency = 1
	title.Text = "Route + Prompt Recorder"
	title.TextColor3 = Color3.fromRGB(235, 240, 250)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Font = Enum.Font.GothamBold
	title.TextSize = 13
	title.Parent = frame

	local status = Instance.new("TextLabel")
	status.Size = UDim2.new(1, -20, 0, 18)
	status.Position = UDim2.fromOffset(10, 30)
	status.BackgroundTransparency = 1
	status.Text = "IDLE | 0f | 0p | 0j"
	status.TextColor3 = Color3.fromRGB(155, 165, 185)
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Font = Enum.Font.Gotham
	status.TextSize = 11
	status.Parent = frame

	local function makeBtn(text, x, y, w, color)
		local b = Instance.new("TextButton")
		b.Size = UDim2.fromOffset(w, 30)
		b.Position = UDim2.fromOffset(x, y)
		b.BackgroundColor3 = color
		b.Text = text
		b.TextColor3 = Color3.fromRGB(255, 255, 255)
		b.Font = Enum.Font.GothamMedium
		b.TextSize = 12
		b.BorderSizePixel = 0
		b.Parent = frame
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = b
		return b
	end

	local recBtn = makeBtn("Record", 10, 56, 110, Color3.fromRGB(185, 55, 65))
	local playBtn = makeBtn("Play", 130, 56, 110, Color3.fromRGB(45, 135, 95))
	local saveBtn = makeBtn("Save Slot", 10, 94, 110, Color3.fromRGB(55, 75, 115))
	local loadBtn = makeBtn("Load Slot", 130, 94, 110, Color3.fromRGB(55, 75, 115))
	local loopBtn = makeBtn("Loop: OFF", 10, 132, 110, Color3.fromRGB(40, 44, 54))
	local clearBtn = makeBtn("Clear", 130, 132, 110, Color3.fromRGB(40, 44, 54))
	local modeBtn = makeBtn("Mode: " .. Config.MoveMode, 10, 170, 230, Color3.fromRGB(65, 60, 95))
	local copyCfgBtn = makeBtn("Copy CFG", 10, 208, 110, Color3.fromRGB(70, 95, 120))
	local pasteCfgBtn = makeBtn("Paste CFG", 130, 208, 110, Color3.fromRGB(70, 95, 120))

	local function refreshStatus()
		local mode = State.Recording and "REC" or (State.Playing and "PLAY" or "IDLE")
		status.Text = string.format("%s | %df | %dp | %dj", mode, #State.Frames, #State.Prompts, #State.Jumps)
	end

	local function stopAll()
		local wasRec = State.Recording
		State.Recording = false
		State.Playing = false
		recBtn.Text = "Record"
		playBtn.Text = "Play"
		if wasRec and Config.AutoSaveOnStop and #State.Frames > 0 then
			persistSlot(State.ActiveSlot)
			ConfigManager:SaveShared()
		end
		refreshStatus()
	end

	recBtn.MouseButton1Click:Connect(function()
		if State.Recording then
			stopAll()
			return
		end
		stopAll()
		State.Frames = {}
		State.Prompts = {}
		State.Jumps = {}
		State.StartTime = os.clock()
		State.LastSample = 0
		State.Recording = true
		recBtn.Text = "Stop"
		refreshStatus()
	end)

	playBtn.MouseButton1Click:Connect(function()
		if State.Playing then stopAll() return end
		if #State.Frames == 0 then
			ConfigManager:LoadShared()
			if #State.Frames == 0 then loadSlot(State.ActiveSlot) end
		end
		if #State.Frames == 0 then return end
		stopAll()
		State.Playing = true
		playBtn.Text = "Stop"
		refreshStatus()

		task.spawn(function()
			repeat
				local t0 = os.clock()
				local pIdx = 1
				local jIdx = 1
				local lastMoveTo = 0
				local totalT = State.Frames[#State.Frames].t

				while State.Playing and (os.clock() - t0) <= totalT do
					local elapsed = os.clock() - t0
					local root = getRoot()
					local hum = getHumanoid()
					local targetCF = sampleInterpolatedCFrame(State.Frames, elapsed)

					while jIdx <= #State.Jumps and State.Jumps[jIdx].t <= elapsed do
						safeTriggerJump(hum, root, State.Jumps[jIdx])
						jIdx += 1
					end

					if root and targetCF then
						if Config.MoveMode == "MoveTo" and hum then
							if (os.clock() - lastMoveTo) >= Config.MoveToRefresh then
								lastMoveTo = os.clock()
								hum:MoveTo(targetCF.Position)
							end
						else
							local current = root.CFrame
							local smoothPos = current.Position:Lerp(targetCF.Position, Config.PositionLerp)
							local smoothRot = current.Rotation:Lerp(targetCF.Rotation, Config.RotationLerp)
							local jumpLocked = (os.clock() - State.LastJumpImpulseTime) < Config.JumpBoostLock
							local vel = root.AssemblyLinearVelocity
							local targetY = jumpLocked and math.max(vel.Y, 35) or (vel.Y * 0.85)
							local nextY = jumpLocked and math.max(current.Position.Y, targetCF.Position.Y) or smoothPos.Y
							root.AssemblyLinearVelocity = Vector3.new(0, targetY, 0)
							root.CFrame = CFrame.new(smoothPos.X, nextY, smoothPos.Z) * smoothRot
						end
					end

					while pIdx <= #State.Prompts and State.Prompts[pIdx].t <= elapsed do
						safeFirePrompt(State.Prompts[pIdx])
						pIdx += 1
					end
					RunService.Heartbeat:Wait()
				end
			until not (State.Playing and Config.LoopPlayback)
			stopAll()
		end)
	end)

	saveBtn.MouseButton1Click:Connect(function()
		persistSlot(State.ActiveSlot)
		ConfigManager:SaveShared()
		refreshStatus()
	end)

	loadBtn.MouseButton1Click:Connect(function()
		if not ConfigManager:LoadShared() then loadSlot(State.ActiveSlot) end
		modeBtn.Text = "Mode: " .. Config.MoveMode
		loopBtn.Text = Config.LoopPlayback and "Loop: ON" or "Loop: OFF"
		refreshStatus()
	end)

	loopBtn.MouseButton1Click:Connect(function()
		Config.LoopPlayback = not Config.LoopPlayback
		loopBtn.Text = Config.LoopPlayback and "Loop: ON" or "Loop: OFF"
	end)

	clearBtn.MouseButton1Click:Connect(function()
		stopAll()
		State.Frames = {}
		State.Prompts = {}
		State.Jumps = {}
		refreshStatus()
	end)

	modeBtn.MouseButton1Click:Connect(function()
		Config.MoveMode = (Config.MoveMode == "Lerp") and "MoveTo" or "Lerp"
		modeBtn.Text = "Mode: " .. Config.MoveMode
	end)

	copyCfgBtn.MouseButton1Click:Connect(function()
		local raw = ConfigManager:SaveShared()
		if typeof(setclipboard) == "function" then
			pcall(setclipboard, raw)
			status.Text = "CFG copied to clipboard"
		else
			status.Text = "CFG saved to shared slot"
		end
	end)

	pasteCfgBtn.MouseButton1Click:Connect(function()
		if typeof(getclipboard) == "function" then
			local ok, raw = pcall(getclipboard)
			if ok and type(raw) == "string" and #raw > 0 then
				local imported = ConfigManager:ImportJSON(raw)
				if imported then
					ConfigManager:SaveShared()
					modeBtn.Text = "Mode: " .. Config.MoveMode
					loopBtn.Text = Config.LoopPlayback and "Loop: ON" or "Loop: OFF"
					refreshStatus()
					return
				end
			end
		end
		ConfigManager:LoadShared()
		modeBtn.Text = "Mode: " .. Config.MoveMode
		loopBtn.Text = Config.LoopPlayback and "Loop: ON" or "Loop: OFF"
		refreshStatus()
	end)

	return refreshStatus, modeBtn, loopBtn
end

local refreshStatus, modeBtn, loopBtn = buildUI()
ConfigManager:LoadShared()
if #State.Frames == 0 then loadSlot(State.ActiveSlot) end
if modeBtn then modeBtn.Text = "Mode: " .. Config.MoveMode end
if loopBtn then loopBtn.Text = Config.LoopPlayback and "Loop: ON" or "Loop: OFF" end
refreshStatus()

local jumpConn
local function bindCharacterJump(char)
	if jumpConn then jumpConn:Disconnect() jumpConn = nil end
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	jumpConn = hum.StateChanged:Connect(function(_, newState)
		if State.Recording and newState == Enum.HumanoidStateType.Jumping then
			recordJumpEvent()
			refreshStatus()
		end
	end)
end

if player.Character then bindCharacterJump(player.Character) end
player.CharacterAdded:Connect(bindCharacterJump)

UserInputService.JumpRequest:Connect(function()
	if State.Recording then recordJumpEvent() refreshStatus() end
end)

ProximityPromptService.PromptTriggered:Connect(function(prompt, who)
	if who == player then recordPromptEvent(prompt) refreshStatus() end
end)

UserInputService.InputBegan:Connect(function(input, gp)
	if gp or not State.Recording then return end
	if input.KeyCode == Config.InteractKey then
		local root = getRoot()
		local pos = root and root.Position or Vector3.zero
		local prompt = findBestPromptNear(pos, "")
		if prompt then recordPromptEvent(prompt) refreshStatus() end
	end
end)

RunService.Heartbeat:Connect(function()
	if not State.Recording then return end
	local now = os.clock()
	local elapsed = now - State.StartTime
	if (now - State.LastSample) < Config.SampleInterval then return end
	State.LastSample = now
	local root = getRoot()
	if not root then return end
	table.insert(State.Frames, { t = elapsed, cf = root.CFrame })
	if (#State.Frames % 10) == 0 then refreshStatus() end
end)
