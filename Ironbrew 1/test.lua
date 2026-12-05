print('hello')
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local TextService = game:GetService("TextService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local oldGui = playerGui:FindFirstChild("BasicDemoGui")
if oldGui then
    oldGui:Destroy()
end

local oldObjects = workspace:FindFirstChild("BasicDemoObjects")
if oldObjects then
    oldObjects:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "BasicDemoGui"
screenGui.ResetOnSpawn = false
screenGui.Parent = playerGui

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.fromOffset(320, 340)
mainFrame.Position = UDim2.fromScale(0.03, 0.18)
mainFrame.BackgroundColor3 = Color3.fromRGB(28, 30, 39)
mainFrame.BorderSizePixel = 0
mainFrame.Parent = screenGui

local frameCorner = Instance.new("UICorner")
frameCorner.CornerRadius = UDim.new(0, 12)
frameCorner.Parent = mainFrame

local frameStroke = Instance.new("UIStroke")
frameStroke.Color = Color3.fromRGB(80, 90, 120)
frameStroke.Thickness = 1
frameStroke.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -24, 0, 35)
titleLabel.Position = UDim2.fromOffset(12, 8)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "Roblox Demo"
titleLabel.TextColor3 = Color3.fromRGB(240, 240, 255)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 21
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = mainFrame

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -24, 0, 38)
statusLabel.Position = UDim2.fromOffset(12, 45)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = "Hello, " .. localPlayer.DisplayName
statusLabel.TextColor3 = Color3.fromRGB(170, 180, 205)
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 14
statusLabel.TextWrapped = true
statusLabel.Parent = mainFrame

local scoreLabel = Instance.new("TextLabel")
scoreLabel.Size = UDim2.new(1, -24, 0, 30)
scoreLabel.Position = UDim2.fromOffset(12, 85)
scoreLabel.BackgroundTransparency = 1
scoreLabel.TextColor3 = Color3.fromRGB(120, 230, 160)
scoreLabel.Font = Enum.Font.GothamBold
scoreLabel.TextSize = 17
scoreLabel.Parent = mainFrame

local score = 0
local clicks = 0
local multiplier = 1

local function updateLabels()
    scoreLabel.Text = "Score: " .. tostring(score)
    statusLabel.Text = "Clicks: " .. clicks .. " | Multiplier: " .. multiplier
end

updateLabels()

local function makeButton(text, yOffset, color)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -24, 0, 36)
    btn.Position = UDim2.fromOffset(12, yOffset)
    btn.BackgroundColor3 = color
    btn.TextColor3 = Color3.new(1, 1, 1)
    btn.Font = Enum.Font.GothamMedium
    btn.TextSize = 14
    btn.Text = text
    btn.AutoButtonColor = true
    btn.Parent = mainFrame

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 7)
    corner.Parent = btn

    return btn
end

local btnAdd = makeButton("Add points", 122, Color3.fromRGB(65, 110, 200))
local btnUpgrade = makeButton("Upgrade multiplier", 165, Color3.fromRGB(85, 100, 160))
local btnColors = makeButton("Change part colors", 208, Color3.fromRGB(115, 80, 160))
local btnReset = makeButton("Reset score", 251, Color3.fromRGB(155, 75, 85))

local progressBg = Instance.new("Frame")
progressBg.Size = UDim2.new(1, -24, 0, 12)
progressBg.Position = UDim2.fromOffset(12, 308)
progressBg.BackgroundColor3 = Color3.fromRGB(45, 50, 65)
progressBg.BorderSizePixel = 0
progressBg.ClipsDescendants = true
progressBg.Parent = mainFrame

local progressFill = Instance.new("Frame")
progressFill.Size = UDim2.fromScale(0, 1)
progressFill.BackgroundColor3 = Color3.fromRGB(95, 190, 135)
progressFill.BorderSizePixel = 0
progressFill.Parent = progressBg

local currentTween = nil
local function updateProgress()
    if currentTween then
        currentTween:Cancel()
    end
    local progress = math.clamp(score / 100, 0, 1)
    currentTween = TweenService:Create(progressFill, TweenInfo.new(0.2), {
        Size = UDim2.fromScale(progress, 1),
    })
    currentTween:Play()
end

btnAdd.Activated:Connect(function()
    clicks += 1
    score += 5 * multiplier
    updateLabels()
    updateProgress()
    print("Points added:", score)
end)

btnUpgrade.Activated:Connect(function()
    if score >= 20 then
        score -= 20
        multiplier += 1
        updateLabels()
        updateProgress()
    else
        statusLabel.Text = "You need 20 points to upgrade"
    end
end)

btnReset.Activated:Connect(function()
    score = 0
    clicks = 0
    multiplier = 1
    updateLabels()
    updateProgress()
end)

local objectsFolder = Instance.new("Folder")
objectsFolder.Name = "BasicDemoObjects"
objectsFolder.Parent = workspace

local hrp = localPlayer.Character:WaitForChild("HumanoidRootPart")

local colors = {
    Color3.fromRGB(255, 110, 100),
    Color3.fromRGB(100, 180, 255),
    Color3.fromRGB(130, 230, 150),
}
local parts = {}

local function makePart(name, size, pos, color)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.Position = pos
    part.Color = color
    part.Anchored = true
    part.CanCollide = false
    part.Material = Enum.Material.SmoothPlastic
    part.Parent = objectsFolder
    return part
end

for i = 1, 8 do
    local row = math.floor((i - 1) / 4)
    local offset = Vector3.new(((i - 1) % 4) * 4 - 6, 2, row * 4)
    local block = makePart(
        "Block_" .. i,
        Vector3.new(2, 2, 2),
        hrp.Position + hrp.CFrame.LookVector * 15 + offset,
        colors[(i - 1) % #colors + 1]
    )
    block:SetAttribute("Index", i)
    table.insert(parts, block)
end

local sphereBasePos = hrp.Position + hrp.CFrame.LookVector * 15 + Vector3.new(0, 5, 0)
local sphere = makePart("DemoSphere", Vector3.new(2, 2, 2), sphereBasePos, colors[2])
sphere.Shape = Enum.PartType.Ball
sphere.Material = Enum.Material.Neon

local pointLight = Instance.new("PointLight")
pointLight.Color = sphere.Color
pointLight.Brightness = 1.5
pointLight.Range = 10
pointLight.Parent = sphere

local billboard = Instance.new("BillboardGui")
billboard.Size = UDim2.fromOffset(120, 35)
billboard.StudsOffset = Vector3.new(0, 2, 0)
billboard.AlwaysOnTop = true
billboard.Parent = sphere

local billboardText = Instance.new("TextLabel")
billboardText.Size = UDim2.fromScale(1, 1)
billboardText.BackgroundTransparency = 1
billboardText.Text = "Demo sphere"
billboardText.TextColor3 = Color3.new(1, 1, 1)
billboardText.TextStrokeTransparency = 0.4
billboardText.Font = Enum.Font.GothamBold
billboardText.TextSize = 14
billboardText.Parent = billboard

local colorOffset = 0
btnColors.Activated:Connect(function()
    colorOffset += 1
    for i, part in ipairs(parts) do
        local c = colors[(i + colorOffset - 1) % #colors + 1]
        part.Color = c
    end
end)

local startTime = os.clock()
local heartbeatConn = RunService.Heartbeat:Connect(function()
    local elapsed = os.clock() - startTime
    local yBob = math.sin(elapsed * 2) * 0.7
    sphere.Position = sphereBasePos + Vector3.new(0, yBob, 0)
end)

local inputConn = UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then
        return
    end
    if input.KeyCode == Enum.KeyCode.M then
        mainFrame.Visible = not mainFrame.Visible
    end
end)

screenGui.Destroying:Connect(function()
    if heartbeatConn then
        heartbeatConn:Disconnect()
    end
    if inputConn then
        inputConn:Disconnect()
    end
    objectsFolder:Destroy()
end)

print("Player name:", localPlayer.Name)
print("User ID:", localPlayer.UserId)
print("Clock time:", Lighting.ClockTime)
print("Gravity:", workspace.Gravity)
print("Touch enabled:", UserInputService.TouchEnabled)
print("Keyboard enabled:", UserInputService.KeyboardEnabled)

print(125 + 34, 125 - 34, 125 * 34, 125 / 34)

local r1 = math.random(1, 1000)
local r2 = math.random(1, 100)
print(r1 + r2 - r1, r1 + r2 - r1 * 2)

local nums = { 12, 25, 8, 41, 16 }
local sum = 0
for _, n in ipairs(nums) do
    sum += n
end
print("Average:", sum / #nums)

local list = { 8, 4, 17, 3, 10 }
table.sort(list)
table.insert(list, 20)
local removed = table.remove(list, 1)
print("Removed:", removed)
print(table.concat(list, ", "))

local inventory = {
    Coins = 45,
    Gems = 12,
    Keys = 3,
}
inventory.Coins += 15
inventory.Gems -= 2
for k, v in pairs(inventory) do
    print(k, v)
end

local sUpper = string.upper("Roblox Engine")
local sLower = string.lower("Roblox Engine")
local sSub = string.sub("Roblox Engine", 1, 6)
local sGsub = string.gsub("Roblox Engine", "Engine", "Studio")
print(sUpper, sLower, sSub, sGsub)

print(math.floor(12.75), math.ceil(12.75), math.round(12.75), math.clamp(12.75, 0, 10))
print(8 * 5, 8 * 5 * 3, 2 * 8 + 5)

local vA = Vector3.new(2, 5, 8)
local vB = Vector3.new(1, 3, 4)
print(vA + vB, (vA - vB).Magnitude)

local v2A = Vector2.new(10, 20)
local v2B = Vector2.new(30, 40)
local v2Lerp = v2A:Lerp(v2B, 0.5)
print(v2Lerp, v2Lerp.Magnitude)

local cfA = CFrame.new(5, 10, 15)
local cfB = CFrame.Angles(0, math.rad(45), 0)
print((cfA * cfB).Position)
print((cfA * cfB).LookVector)

local cRed = Color3.fromRGB(255, 0, 0)
local cBlue = Color3.fromRGB(0, 0, 255)
local cMid = cRed:Lerp(cBlue, 0.5)
local h, s, v = cMid:ToHSV()
print(cMid, h, s, v)

local guiDim = UDim2.new(0.5, 20, 0, 100)
print("GUI dimensions:", guiDim.X.Scale, guiDim.Y.Offset)
print("Health is good")

local function calcDamage(atk, def)
    return math.max(atk - def, 0)
end
print("Damage:", calcDamage(35, 12))

local count = 0
while count < 5 do
    count += 1
    print("Count:", count)
end

local n = 8
repeat
    print(n)
    n /= 2
until n < 1

for i = 100, 100 do
    -- step loop check
end
print(110, 100)

local intVal = Instance.new("IntValue")
intVal.Name = "DemoNumber"
intVal.Value = 10
intVal.Parent = objectsFolder
intVal.Value += 15
print(intVal.Value)

local strVal = Instance.new("StringValue")
strVal.Name = "DemoMessage"
strVal.Value = "Ready"
strVal.Parent = objectsFolder
strVal.Value = "Finished"
print(strVal.Value)

local bindable = Instance.new("BindableEvent")
bindable.Parent = objectsFolder
bindable.Event:Connect(function(msg, val)
    print(msg, val * 2)
end)
bindable:Fire("Local event", 15)

local attrs = {
    Level = 4,
    Active = true,
    Owner = localPlayer.Name,
}
for k, val in pairs(attrs) do
    objectsFolder:SetAttribute(k, val)
end
print(objectsFolder:GetAttribute("Level"))

local humanoid = localPlayer.Character:FindFirstChildOfClass("Humanoid")
print("Walk speed:", humanoid.WalkSpeed)
print("Health:", humanoid.Health)
print("Rig type:", humanoid.RigType.Name)

for _, child in ipairs(objectsFolder:GetChildren()) do
    -- iterates children
end

local extraBlock = parts[1]:Clone()
extraBlock.Name = "ExtraBlock"
extraBlock.Position += Vector3.new(0, 4, 0)
extraBlock.Parent = objectsFolder
table.insert(parts, extraBlock)

local att = Instance.new("Attachment")
att.Name = "DemoAttachment"
att.Position = Vector3.new(0, 1, 0)
att.Parent = parts[1]
print(att.WorldPosition)

local hl = Instance.new("Highlight")
hl.Adornee = parts[2]
hl.FillColor = Color3.fromRGB(120, 170, 255)
hl.FillTransparency = 0.7
hl.OutlineTransparency = 0.2
hl.Parent = objectsFolder

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.FilterDescendantsInstances = { localPlayer.Character, objectsFolder }
local rayResult = workspace:Raycast(hrp.Position + Vector3.new(0, 10, 0), Vector3.new(0, -100, 0), rayParams)
if rayResult then
    print("Ground:", rayResult.Instance.Name, rayResult.Distance)
end

local screenPos, onScreen = workspace.CurrentCamera:WorldToViewportPoint(parts[1].Position)
print("Screen position:", screenPos.X, screenPos.Y, onScreen)
print("Field of view:", workspace.CurrentCamera.FieldOfView)

CollectionService:AddTag(parts[1], "BasicDemoPart")
local tagged = CollectionService:GetTagged("BasicDemoPart")
local hasTag = CollectionService:HasTag(parts[1], "BasicDemoPart")
print(#tagged, hasTag)

local textSize = TextService:GetTextSize(titleLabel.Text, titleLabel.TextSize, titleLabel.Font, Vector2.new(300, 100))
print("Title width:", textSize.X + 12 * 2)
mainFrame:SetAttribute("MeasuredWidth", textSize.X + 12 * 2)

local partNames = {}
for _, p in ipairs(parts) do
    table.insert(partNames, p.Name)
end
table.sort(partNames)
print("Created parts:", table.concat(partNames, ", "))
print("Total demo parts:", #parts)
print("Demo ready. Press M to toggle the GUI.")