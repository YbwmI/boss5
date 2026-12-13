local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local oldGui = playerGui:FindFirstChild("AutoBossStrongboxGui")
if oldGui then
	oldGui:Destroy()
end

local state = {
	enabled = false,
	cycleIndex = 1, -- 1 = Krampus, 2 = North Star Titan
	phase = "IDLE", -- "ATTACK", "COLLECT", "IDLE"
	collectDeadline = 0,
	lastBossPos = nil,
	hitDelay = 0.08,
	attackOffset = 4,
	collectWaitSeconds = 3.0,
}

local bosses = {
	{ name = "Krampus", key = "KRAMPUS", boxWord = "strongbox" },
	{ name = "North Star Titan", key = "TITAN", boxWord = "vault" },
}

local function getMyParts()
	local char = player.Character
	if not char then return nil, nil, nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or not root or hum.Health <= 0 then
		return nil, nil, nil
	end
	return char, hum, root
end

local function setRootAnchor(anchored)
	local _, _, root = getMyParts()
	if root then
		pcall(function()
			root.Anchored = anchored
			if anchored then
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
			end
		end)
	end
end

local function getPunchTool()
	local char = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not char or not backpack then return nil end

	local equipped = char:FindFirstChildOfClass("Tool")
	if equipped and string.find(string.lower(equipped.Name), "punch") then
		return equipped
	end

	for _, item in ipairs(backpack:GetChildren()) do
		if item:IsA("Tool") and string.find(string.lower(item.Name), "punch") then
			item.Parent = char
			return item
		end
	end

	if equipped then return equipped end
	local fallback = backpack:FindFirstChildOfClass("Tool")
	if fallback then
		fallback.Parent = char
		return fallback
	end
	return nil
end

local function getMarker(bossKey)
	local gym = Workspace:FindFirstChild("ChristmasGym")
	local markers = gym and gym:FindFirstChild("Markers")
	if not markers then return nil end
	if bossKey == "KRAMPUS" then
		return markers:FindFirstChild("BossArena_T4_ArenaCentre") or markers:FindFirstChild("BossArena_T4_BossSpawn")
	elseif bossKey == "TITAN" then
		return markers:FindFirstChild("BossArena_T5_ArenaCentre") or markers:FindFirstChild("BossArena_T5_BossSpawn")
	end
	return nil
end

local function findBossHitbox(bossKey)
	local marker = getMarker(bossKey)

	for _, obj in ipairs(Workspace:GetDescendants()) do
		if obj:IsA("BasePart") and obj.Name == "BossDamageHitbox" then
			local model = obj:FindFirstAncestorOfClass("Model")
			local mName = model and string.lower(model.Name) or ""
			local pName = obj.Parent and string.lower(obj.Parent.Name) or ""

			if bossKey == "TITAN" then
				if string.find(mName, "titan") or string.find(mName, "northstar") or string.find(mName, "north star")
					or string.find(pName, "titan") or string.find(pName, "northstar") then
					return obj
				end
			elseif bossKey == "KRAMPUS" then
				local nearT4 = marker and (obj.Position - marker.Position).Magnitude <= 140
				local isTitan = string.find(mName, "titan") or string.find(mName, "northstar") or string.find(mName, "north star")
				if not isTitan and (nearT4 or string.find(mName, "krampus") or string.find(pName, "krampus") or string.find(mName, "t4")) then
					return obj
				end
			end
		end
	end

	return nil
end

-- Ищем сундук (Strongbox / Vault) по ProximityPrompt или по части рядом с ареной
local function findBossBox(boxWord, anchorPos)
	local bestPrompt = nil
	local bestPart = nil
	local bestDist = math.huge

	for _, obj in ipairs(Workspace:GetDescendants()) do
		if obj:IsA("ProximityPrompt") then
			local oText = string.lower(tostring(obj.ObjectText))
			local fullName = string.lower(obj:GetFullName())
			local matchesBox = string.find(oText, boxWord) or string.find(fullName, boxWord)
				or string.find(oText, "strongbox") or string.find(oText, "vault")

			if matchesBox then
				local part = obj.Parent
				if part and not part:IsA("BasePart") then
					part = part:FindFirstChildWhichIsA("BasePart", true)
				end
				if part then
					local dist = anchorPos and (part.Position - anchorPos).Magnitude or 0
					if dist <= 220 and dist < bestDist then
						bestDist = dist
						bestPrompt = obj
						bestPart = part
					end
				end
			end
		end
	end

	if bestPart then
		return bestPrompt, bestPart
	end

	-- Запасной поиск по имени модели/части сундука рядом с точкой босса
	for _, obj in ipairs(Workspace:GetDescendants()) do
		if obj:IsA("BasePart") then
			local n = string.lower(obj.Name)
			local p = obj.Parent and string.lower(obj.Parent.Name) or ""
			if string.find(n, boxWord) or string.find(p, boxWord) or string.find(n, "strongbox") or string.find(p, "strongbox") or string.find(n, "vault") or string.find(p, "vault") then
				local dist = anchorPos and (obj.Position - anchorPos).Magnitude or 0
				if dist <= 220 and dist < bestDist then
					bestDist = dist
					bestPart = obj
				end
			end
		end
	end

	return nil, bestPart
end

local function pressPrompt(prompt)
	if not prompt or not prompt.Parent then return end
	if type(fireproximityprompt) == "function" then
		pcall(fireproximityprompt, prompt)
	end
	pcall(function()
		prompt:InputHoldBegin()
		task.wait((prompt.HoldDuration and prompt.HoldDuration > 0) and (prompt.HoldDuration + 0.05) or 0.08)
		prompt:InputHoldEnd()
	end)
end

local function goNextBoss()
	setRootAnchor(false)
	state.cycleIndex = state.cycleIndex + 1
	if state.cycleIndex > #bosses then
		state.cycleIndex = 1
	end
	state.phase = "ATTACK"
	state.lastBossPos = nil
end

-- UI
local gui = Instance.new("ScreenGui")
gui.Name = "AutoBossStrongboxGui"
gui.ResetOnSpawn = false
gui.Parent = playerGui

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(245, 125)
main.Position = UDim2.new(0.5, -122, 0.18, 0)
main.BackgroundColor3 = Color3.fromRGB(22, 24, 34)
main.BorderSizePixel = 0
main.Active = true
main.Draggable = true
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)

local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 32)
header.BackgroundColor3 = Color3.fromRGB(36, 40, 56)
header.BorderSizePixel = 0
header.Parent = main
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 10)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -40, 1, 0)
title.Position = UDim2.fromOffset(10, 0)
title.BackgroundTransparency = 1
title.Text = "Auto Krampus <-> Titan"
title.TextColor3 = Color3.new(1, 1, 1)
title.TextXAlignment = Enum.TextXAlignment.Left
title.Font = Enum.Font.GothamBold
title.TextSize = 13
title.Parent = header

local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.fromOffset(26, 22)
minBtn.Position = UDim2.new(1, -32, 0, 5)
minBtn.BackgroundColor3 = Color3.fromRGB(65, 70, 95)
minBtn.Text = "-"
minBtn.TextColor3 = Color3.new(1, 1, 1)
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 15
minBtn.Parent = header
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, -16, 0, 24)
statusLbl.Position = UDim2.fromOffset(8, 36)
statusLbl.BackgroundTransparency = 1
statusLbl.Text = "Статус: выключено"
statusLbl.TextColor3 = Color3.fromRGB(170, 220, 255)
statusLbl.TextXAlignment = Enum.TextXAlignment.Left
statusLbl.Font = Enum.Font.Gotham
statusLbl.TextSize = 11
statusLbl.Parent = main

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(1, -16, 0, 42)
toggleBtn.Position = UDim2.fromOffset(8, 66)
toggleBtn.BackgroundColor3 = Color3.fromRGB(52, 52, 70)
toggleBtn.Text = "Авто-цикл: ВЫКЛ"
toggleBtn.TextColor3 = Color3.new(1, 1, 1)
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 13
toggleBtn.Parent = main
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 8)

toggleBtn.MouseButton1Click:Connect(function()
	state.enabled = not state.enabled
	if state.enabled then
		state.phase = "ATTACK"
		toggleBtn.BackgroundColor3 = Color3.fromRGB(50, 155, 85)
		toggleBtn.Text = "Авто-цикл: ВКЛ"
	else
		state.phase = "IDLE"
		setRootAnchor(false)
		toggleBtn.BackgroundColor3 = Color3.fromRGB(52, 52, 70)
		toggleBtn.Text = "Авто-цикл: ВЫКЛ"
		statusLbl.Text = "Статус: выключено"
	end
end)

local collapsed = false
minBtn.MouseButton1Click:Connect(function()
	collapsed = not collapsed
	statusLbl.Visible = not collapsed
	toggleBtn.Visible = not collapsed
	if collapsed then
		main.Size = UDim2.fromOffset(245, 32)
		minBtn.Text = "+"
	else
		main.Size = UDim2.fromOffset(245, 125)
		minBtn.Text = "-"
	end
end)

RunService.Heartbeat:Connect(function()
	if not state.enabled or state.phase ~= "ATTACK" then return end
	local _, _, myRoot = getMyParts()
	if not myRoot then return end

	local cur = bosses[state.cycleIndex]
	local hitbox = findBossHitbox(cur.key)
	if hitbox then
		state.lastBossPos = hitbox.Position
		local pos = hitbox.Position - (hitbox.CFrame.LookVector * state.attackOffset)
		myRoot.CFrame = CFrame.lookAt(pos, hitbox.Position)
	end
end)

task.spawn(function()
	while true do
		task.wait(state.hitDelay)
		if not state.enabled then continue end

		pcall(function()
			local char, _, myRoot = getMyParts()
			if not char or not myRoot then return end

			local cur = bosses[state.cycleIndex]

			if state.phase == "ATTACK" then
				setRootAnchor(false)
				local hitbox = findBossHitbox(cur.key)
				if hitbox then
					state.lastBossPos = hitbox.Position
					statusLbl.Text = "Бьём: " .. cur.name
					local tool = getPunchTool()
					if tool then
						tool:Activate()
						if type(firetouchinterest) == "function" then
							local handle = tool:FindFirstChild("Handle") or char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm") or myRoot
							if handle then
								firetouchinterest(handle, hitbox, 0)
								firetouchinterest(handle, hitbox, 1)
							end
						end
					end
				else
					state.phase = "COLLECT"
					state.collectDeadline = os.clock() + state.collectWaitSeconds
					setRootAnchor(true)
					statusLbl.Text = "Ищем сундук (" .. cur.name .. ")..."
				end

			elseif state.phase == "COLLECT" then
				local marker = getMarker(cur.key)
				local anchor = state.lastBossPos or (marker and marker.Position) or myRoot.Position

				local prompt, boxPart = findBossBox(cur.boxWord, anchor)
				if boxPart then
					statusLbl.Text = "Сундук найден -> жмём"
					-- Ставим чуть выше/сбоку сундука, чтобы не улететь под карту
					local standPos = boxPart.Position + Vector3.new(0, 4.5, 5)
					myRoot.CFrame = CFrame.lookAt(standPos, boxPart.Position)
					if prompt then
						pressPrompt(prompt)
					end
					task.wait(0.35)
					if not prompt or not prompt.Parent or not prompt.Enabled or os.clock() >= state.collectDeadline then
						goNextBoss()
					end
				elseif os.clock() >= state.collectDeadline then
					statusLbl.Text = "Сундук не найден -> смена"
					task.wait(0.3)
					goNextBoss()
				else
					statusLbl.Text = string.format("Ждём сундук: %.1fs", math.max(0, state.collectDeadline - os.clock()))
				end
			end
		end)
	end
end)
