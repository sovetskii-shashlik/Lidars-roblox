local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local WHITE = Color3.fromRGB(255, 255, 255)
local FRAME_BG = Color3.fromRGB(40, 40, 40)
local INPUT_BG = Color3.fromRGB(30, 30, 30)
local COLOR_OFF = Color3.fromRGB(60, 60, 60)
local COLOR_GOOD = Color3.fromRGB(40, 120, 70)
local COLOR_BAD = Color3.fromRGB(150, 40, 40)
local COLOR_WARN = Color3.fromRGB(150, 110, 20)
local COLOR_NOTIFY_INFO = Color3.fromRGB(120, 180, 255)
local COLOR_NOTIFY_GOOD = Color3.fromRGB(120, 255, 120)
local COLOR_NOTIFY_BAD = Color3.fromRGB(255, 100, 100)

local NOTIFY_TIME = 5

local BASE = "https://github.com/sovetskii-shashlik/Lidars-roblox/raw/main/"
local MODULES = {
    { key = "3d",     name = "Lidar 3D",     url = BASE .. "Lidar-3d.lua" },
    { key = "canvas", name = "Lidar Canvas", url = BASE .. "Lidar-canvas.lua" },
    { key = "draw",   name = "Lidar Draw",   url = BASE .. "Lidar-draw.lua" },
    { key = "path2d", name = "Lidar Path2D", url = BASE .. "Lidar-Path2D.lua" },
    { key = "mesh",   name = "Lidar Mesh",   url = BASE .. "Lidar-mesh.lua" },
    { key = "beam",   name = "Lidar Beam",   url = BASE .. "Lidar-beam.lua" },
    { key = "frame", name = "Lidar Frame", url = BASE .. "Lidar-Frame.lua" },
    { key = "cylinder", name = "Lidar Cylinder", url = BASE .. "Lidar-cylinder.lua" },
    { key = "box",      name = "Lidar Box",      url = BASE .. "Lidar-box.lua" },
    { key = "neon",     name = "Lidar Neon",     url = BASE .. "Lidar-neon.lua" },
    { key = "trail",    name = "Lidar Trail",    url = BASE .. "Lidar-trail.lua" },
    { key = "cone",    name = "Lidar Cone",    url = BASE .. "Lidar-cone.lua" },
    { key = "viewport", name = "Lidar Viewport", url = BASE .. "Lidar-viewport.lua" },
}

local isMinimized = false

local function addCorner(parent, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius)
    corner.Parent = parent
    return corner
end

local function addStroke(obj, thickness)
    local stroke = Instance.new("UIStroke")
    stroke.Thickness = thickness or 3
    stroke.LineJoinMode = Enum.LineJoinMode.Round
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
    stroke.Parent = obj
    return stroke
end

local function lerpColor(c1, c2, a)
    return c1:Lerp(c2, a)
end

local function httpGet(url)
    local ok, res = pcall(function()
        return game:HttpGet(url)
    end)
    if not ok then return nil end
    return res
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "LidarLoader"
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 999

-- повторный запуск не плодит второе окно
local old = playerGui:FindFirstChild("LidarLoader")
if old then old:Destroy() end
screenGui.Parent = playerGui

local frame = Instance.new("Frame")
frame.Name = "LidarFrame"
frame.Size = UDim2.new(0, 260, 0, 228)
frame.Position = UDim2.new(0, 10, 1, -258)
frame.BackgroundColor3 = FRAME_BG
frame.BackgroundTransparency = 0.3
frame.BorderSizePixel = 0
frame.Active = true
frame.Parent = screenGui
Instance.new("UIDragDetector", frame)

local frameCorner = addCorner(frame, 8)

local borderFrame = Instance.new("Frame")
borderFrame.Size = frame.Size
borderFrame.Position = frame.Position
borderFrame.BackgroundTransparency = 1
borderFrame.ZIndex = frame.ZIndex - 1
borderFrame.Parent = screenGui

local borderCorner = frameCorner:Clone()
borderCorner.Parent = borderFrame
addStroke(borderFrame, 3)

frame:GetPropertyChangedSignal("Position"):Connect(function()
    borderFrame.Position = frame.Position
end)
frame:GetPropertyChangedSignal("Size"):Connect(function()
    borderFrame.Size = frame.Size
end)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -90, 0, 28)
title.Position = UDim2.new(0, 6, 0, 0)
title.BackgroundTransparency = 1
title.Text = "Lidar Loader"
title.TextColor3 = WHITE
title.Font = Enum.Font.GothamBold
title.TextSize = 18
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = frame

local textGradient = Instance.new("UIGradient", title)
textGradient.Rotation = 90

task.spawn(function()
    local steps = 60
    local stepTime = 2 / steps
    local white = Color3.fromRGB(255, 255, 255)
    local black = Color3.fromRGB(0, 0, 0)
    while screenGui.Parent do
        for _, pair in ipairs({ { white, black }, { black, white } }) do
            local from, to = pair[1], pair[2]
            for i = 0, steps do
                local a = i / steps
                textGradient.Color = ColorSequence.new(lerpColor(from, to, a), lerpColor(to, from, a))
                task.wait(stepTime)
            end
        end
    end
end)

local function makeSmallButton(text, x, color, textSize)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 20, 0, 20)
    btn.Position = UDim2.new(1, x, 0, 5)
    btn.BackgroundColor3 = color
    btn.BorderSizePixel = 0
    btn.Text = text
    btn.TextColor3 = WHITE
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = textSize
    btn.ZIndex = 2
    btn.Parent = frame
    addCorner(btn, 4)
    return btn
end

local minimizeBtn = makeSmallButton("-", -51, COLOR_OFF, 14)
local closeBtn = makeSmallButton("X", -26, COLOR_BAD, 12)

local expandBtn = Instance.new("TextButton")
expandBtn.Size = UDim2.new(1, 0, 1, 0)
expandBtn.BackgroundTransparency = 1
expandBtn.Text = ""
expandBtn.Visible = false
expandBtn.Parent = frame

local contentBox = Instance.new("ScrollingFrame")
contentBox.Size = UDim2.new(1, -12, 0, 144)
contentBox.Position = UDim2.new(0, 6, 0, 30)
contentBox.BackgroundColor3 = INPUT_BG
contentBox.BackgroundTransparency = 0.4
contentBox.BorderSizePixel = 0
contentBox.ScrollBarThickness = 4
contentBox.AutomaticCanvasSize = Enum.AutomaticSize.Y
contentBox.CanvasSize = UDim2.new(0, 0, 0, 0)
contentBox.Parent = frame
addCorner(contentBox, 6)
addStroke(contentBox, 1.5)

local contentPadding = Instance.new("UIPadding")
contentPadding.PaddingTop = UDim.new(0, 6)
contentPadding.PaddingLeft = UDim.new(0, 6)
contentPadding.PaddingRight = UDim.new(0, 6)
contentPadding.PaddingBottom = UDim.new(0, 6)
contentPadding.Parent = contentBox

local contentLayout = Instance.new("UIListLayout")
contentLayout.Padding = UDim.new(0, 3)
contentLayout.SortOrder = Enum.SortOrder.LayoutOrder
contentLayout.Parent = contentBox

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -12, 0, 20)
statusLabel.Position = UDim2.new(0, 6, 1, -26)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = "Ready"
statusLabel.TextColor3 = WHITE
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 9
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextWrapped = true
statusLabel.Parent = frame

local function makeStack(size, position, anchor)
    local stack = Instance.new("Frame")
    stack.Size = size
    stack.Position = position
    stack.AnchorPoint = anchor
    stack.BackgroundTransparency = 1
    stack.ZIndex = 30
    stack.Parent = frame

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 2)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
    layout.Parent = stack
    return stack
end

local notifyStack = makeStack(UDim2.new(1, -12, 0, 0), UDim2.new(0, 6, 1, -30), Vector2.new(0, 0))
local hiddenNotifyStack = makeStack(UDim2.new(0, 220, 0, 0), UDim2.new(0, 0, 0, -4), Vector2.new(0, 1))

local notifyCounter = 0
local function addNotify(text, color)
    notifyCounter += 1
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, 0)
    lbl.AutomaticSize = Enum.AutomaticSize.Y
    lbl.BackgroundTransparency = 1
    lbl.Text = text
    lbl.TextColor3 = color or WHITE
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 11
    lbl.TextWrapped = true
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.LayoutOrder = notifyCounter
    lbl.ZIndex = 31
    lbl.Parent = isMinimized and hiddenNotifyStack or notifyStack
    task.delay(NOTIFY_TIME, function()
        if lbl.Parent then lbl:Destroy() end
    end)
end

local function setStatus(text, color)
    statusLabel.Text = text
    statusLabel.TextColor3 = color or WHITE
end

local buttons = {}
local loading = {}

local function setBtnState(key, state)
    local btn = buttons[key]
    if not btn then return end
    local name = btn:GetAttribute("BaseName")
    if state == "loading" then
        btn.BackgroundColor3 = COLOR_WARN
        btn.Text = "[...] " .. name
    elseif state == "done" then
        btn.BackgroundColor3 = COLOR_GOOD
        btn.Text = "[ON]  " .. name
    else
        btn.BackgroundColor3 = COLOR_OFF
        btn.Text = "[OFF] " .. name
    end
end

local function executeModule(mod)
    if loading[mod.key] then return end
    if _G["LidarLoader_" .. mod.key] then
        setBtnState(mod.key, "done")
        addNotify("[Loader] " .. mod.name .. " already loaded", COLOR_NOTIFY_INFO)
        return
    end
    loading[mod.key] = true
    setBtnState(mod.key, "loading")
    setStatus("Loading " .. mod.name .. "...", COLOR_WARN)

    task.spawn(function()
        local ok, err = pcall(function()
            local src = httpGet(mod.url)
            if not src or src == "" then
                error("empty source")
            end
            local fn, compileErr = loadstring(src)
            if not fn then
                error(compileErr)
            end
            fn()
        end)
        loading[mod.key] = nil
        if ok then
            _G["LidarLoader_" .. mod.key] = true
            setBtnState(mod.key, "done")
            addNotify("[Loader] " .. mod.name .. " loaded", COLOR_NOTIFY_GOOD)
            setStatus(mod.name .. " loaded", COLOR_GOOD)
        else
            setBtnState(mod.key, "off")
            addNotify("[Loader] " .. mod.name .. " failed", COLOR_NOTIFY_BAD)
            setStatus("Failed: " .. tostring(err), COLOR_BAD)
        end
    end)
end

for i, mod in ipairs(MODULES) do
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 24)
    btn.BorderSizePixel = 0
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.TextXAlignment = Enum.TextXAlignment.Left
    btn.TextColor3 = WHITE
    btn.LayoutOrder = i
    btn.Parent = contentBox
    addCorner(btn, 6)
    btn:SetAttribute("BaseName", mod.name)
    buttons[mod.key] = btn
    setBtnState(mod.key, _G["LidarLoader_" .. mod.key] and "done" or "off")

    btn.Activated:Connect(function()
        executeModule(mod)
    end)
end

local originalSize = frame.Size
local originalTitle = title.Text

local function animateFrameSize(target)
    local start = frame.Size
    for i = 0, 1, 0.075 do
        frame.Size = start:Lerp(target, i)
        task.wait(0.01)
    end
    frame.Size = target
end

local function toggleMinimize()
    isMinimized = not isMinimized
    local shown = not isMinimized

    contentBox.Visible = shown
    statusLabel.Visible = shown
    minimizeBtn.Visible = shown
    closeBtn.Visible = shown
    notifyStack.Visible = shown
    expandBtn.Visible = isMinimized

    if isMinimized then
        title.Text = "lidar"
        title.Size = UDim2.new(1, 0, 1, 0)
        title.Position = UDim2.new(0, 0, 0, 0)
        title.TextXAlignment = Enum.TextXAlignment.Center
        animateFrameSize(UDim2.new(0, 60, 0, 30))
    else
        title.Text = originalTitle
        title.Size = UDim2.new(1, -90, 0, 28)
        title.Position = UDim2.new(0, 6, 0, 0)
        title.TextXAlignment = Enum.TextXAlignment.Left
        animateFrameSize(originalSize)
    end
end

minimizeBtn.Activated:Connect(toggleMinimize)
expandBtn.Activated:Connect(function()
    if isMinimized then toggleMinimize() end
end)

closeBtn.Activated:Connect(function()
    screenGui:Destroy()
end)

task.delay(0.5, function()
    setStatus("Ready — pick a module", WHITE)
end)

-- аватарка для уведомления; если не загрузится, окно всё равно работает
local icon
pcall(function()
    local userId = Players:GetUserIdFromNameAsync("prespeshnikShashlika")
    icon = Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size420x420)
end)

pcall(function()
    StarterGui:SetCore("SendNotification", {
        Title = "Lidar Loader",
        Text = "Pick a module, - minimize, X close",
        Icon = icon,
        Duration = 5,
    })
end)
