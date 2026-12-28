--// Lidar Suite GUI Loader (стиль FE Chat / IPv4 Checker)
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local WHITE = Color3.fromRGB(255, 255, 255)
local FRAME_BG = Color3.fromRGB(40, 40, 40)
local INPUT_BG = Color3.fromRGB(30, 30, 30)
local COLOR_OFF = Color3.fromRGB(60, 60, 60)
local COLOR_ON = Color3.fromRGB(80, 20, 20)
local COLOR_GOOD = Color3.fromRGB(40, 120, 70)
local COLOR_BAD = Color3.fromRGB(150, 40, 40)
local COLOR_WARN = Color3.fromRGB(150, 110, 20)
local COLOR_NOTIFY_INFO = Color3.fromRGB(120, 180, 255)
local COLOR_NOTIFY_GOOD = Color3.fromRGB(120, 255, 120)
local COLOR_NOTIFY_WARN = Color3.fromRGB(255, 180, 80)
local COLOR_NOTIFY_BAD = Color3.fromRGB(255, 100, 100)

local NOTIFY_TIME = 5

----------------------------------------------------------------
-- ЗАГОТОВКИ ССЫЛОК — ВСТАВЬ СВОИ URL СЮДА
----------------------------------------------------------------
local MODULES = {
    { key = "3d",     name = "Lidar 3D",         url = "https://example.com/lidar_3d.lua" },
    { key = "canvas", name = "Lidar Canvas",     url = "https://example.com/lidar_canvas.lua" },
    { key = "mesh",   name = "Lidar Mesh x10",   url = "https://example.com/lidar_mesh.lua" },
    { key = "draw",   name = "Lidar Draw",       url = "https://example.com/lidar_draw.lua" },
}
----------------------------------------------------------------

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
    return Color3.new(
        c1.R + (c2.R - c1.R) * a,
        c1.G + (c2.G - c1.G) * a,
        c1.B + (c2.B - c1.B) * a
    )
end

local function httpGet(url)
    local ok, res = pcall(function()
        return game:HttpGet(url)
    end)
    if not ok then return nil end
    return res
end

---------------------------------------------------------------- GUI
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "LidarLoader"
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 999
screenGui.Parent = playerGui

local old = screenGui:FindFirstChild("LidarFrame")
if old then old:Destroy() end

local frame = Instance.new("Frame")
frame.Name = "LidarFrame"
frame.Size = UDim2.new(0, 260, 0, 190)
frame.Position = UDim2.new(0, 10, 1, -220)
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
borderFrame.AnchorPoint = frame.AnchorPoint
borderFrame.ZIndex = frame.ZIndex - 1
borderFrame.Parent = screenGui

local borderCorner = frameCorner:Clone()
borderCorner.Parent = borderFrame

local borderStroke = Instance.new("UIStroke")
borderStroke.Thickness = 3
borderStroke.LineJoinMode = Enum.LineJoinMode.Round
borderStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
borderStroke.Parent = borderFrame

frame:GetPropertyChangedSignal("Position"):Connect(function()
    borderFrame.Position = frame.Position
end)
frame:GetPropertyChangedSignal("Size"):Connect(function()
    borderFrame.Size = frame.Size
end)
frameCorner:GetPropertyChangedSignal("CornerRadius"):Connect(function()
    borderCorner.CornerRadius = frameCorner.CornerRadius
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
title.TextYAlignment = Enum.TextYAlignment.Center
title.Parent = frame

local textGradient = Instance.new("UIGradient", title)
textGradient.Rotation = 90

task.spawn(function()
    local steps = 60
    local stepTime = 2 / steps
    local white = Color3.fromRGB(255, 255, 255)
    local black = Color3.fromRGB(0, 0, 0)
    while true do
        for _, pair in ipairs({ { white, black }, { black, white } }) do
            local from, to = pair[1], pair[2]
            for i = 0, steps do
                local a = i / steps
                textGradient.Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, lerpColor(from, to, a)),
                    ColorSequenceKeypoint.new(1, lerpColor(to, from, a)),
                })
                task.wait(stepTime)
            end
        end
    end
end)

local minimizeBtn = Instance.new("TextButton")
minimizeBtn.Size = UDim2.new(0, 20, 0, 20)
minimizeBtn.Position = UDim2.new(1, -51, 0, 5)
minimizeBtn.BackgroundColor3 = COLOR_OFF
minimizeBtn.BorderSizePixel = 0
minimizeBtn.Text = "-"
minimizeBtn.TextColor3 = WHITE
minimizeBtn.Font = Enum.Font.GothamBold
minimizeBtn.TextSize = 14
minimizeBtn.ZIndex = 2
minimizeBtn.Parent = frame
addCorner(minimizeBtn, 4)

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 20, 0, 20)
closeBtn.Position = UDim2.new(1, -26, 0, 5)
closeBtn.BackgroundColor3 = COLOR_BAD
closeBtn.BorderSizePixel = 0
closeBtn.Text = "X"
closeBtn.TextColor3 = WHITE
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 12
closeBtn.ZIndex = 2
closeBtn.Parent = frame
addCorner(closeBtn, 4)

local invisibleExpandBtn = Instance.new("TextButton")
invisibleExpandBtn.Size = UDim2.new(1, 0, 1, 0)
invisibleExpandBtn.Position = UDim2.new(0, 0, 0, 0)
invisibleExpandBtn.BackgroundTransparency = 1
invisibleExpandBtn.Text = ""
invisibleExpandBtn.TextTransparency = 1
invisibleExpandBtn.Visible = false
invisibleExpandBtn.Parent = frame

local contentBox = Instance.new("ScrollingFrame")
contentBox.Size = UDim2.new(1, -12, 0, 106)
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
statusLabel.RichText = true
statusLabel.Text = "Ready"
statusLabel.TextColor3 = WHITE
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 9
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextWrapped = true
statusLabel.Parent = frame

local notifyStack = Instance.new("Frame")
notifyStack.Name = "NotifyStack"
notifyStack.Size = UDim2.new(1, -12, 0, 0)
notifyStack.Position = UDim2.new(0, 6, 1, -30)
notifyStack.BackgroundTransparency = 1
notifyStack.ZIndex = 30
notifyStack.Parent = frame

local notifyLayout = Instance.new("UIListLayout")
notifyLayout.Padding = UDim.new(0, 2)
notifyLayout.SortOrder = Enum.SortOrder.LayoutOrder
notifyLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
notifyLayout.Parent = notifyStack

local hiddenNotifyStack = Instance.new("Frame")
hiddenNotifyStack.Name = "HiddenNotifyStack"
hiddenNotifyStack.Size = UDim2.new(0, 220, 0, 0)
hiddenNotifyStack.AnchorPoint = Vector2.new(0, 1)
hiddenNotifyStack.Position = UDim2.new(0, 0, 0, -4)
hiddenNotifyStack.BackgroundTransparency = 1
hiddenNotifyStack.ZIndex = 30
hiddenNotifyStack.Parent = frame

local hiddenNotifyLayout = Instance.new("UIListLayout")
hiddenNotifyLayout.Padding = UDim.new(0, 2)
hiddenNotifyLayout.SortOrder = Enum.SortOrder.LayoutOrder
hiddenNotifyLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
hiddenNotifyLayout.Parent = hiddenNotifyStack

local notifyCounter = 0
local function addNotify(text, color, hidden)
    local stack = hidden and hiddenNotifyStack or notifyStack
    notifyCounter = notifyCounter + 1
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
    lbl.Parent = stack
    task.delay(NOTIFY_TIME, function()
        if lbl.Parent then lbl:Destroy() end
    end)
end

local function setStatus(text, color)
    statusLabel.Text = text
    statusLabel.TextColor3 = color or WHITE
end

---------------------------------------------------------------- Модули
local buttons = {}
local loading = {}

local function setBtnState(key, state)
    local btn = buttons[key]
    if not btn then return end
    if state == "loading" then
        btn.BackgroundColor3 = COLOR_WARN
        btn.Text = "[...] " .. btn:GetAttribute("BaseName")
    elseif state == "done" then
        btn.BackgroundColor3 = COLOR_GOOD
        btn.Text = "[ON]  " .. btn:GetAttribute("BaseName")
    else
        btn.BackgroundColor3 = COLOR_OFF
        btn.Text = "[OFF] " .. btn:GetAttribute("BaseName")
    end
end

local function executeModule(mod)
    if loading[mod.key] then return end
    if _G["LidarLoader_" .. mod.key] then
        setBtnState(mod.key, "done")
        addNotify("[Loader] " .. mod.name .. " already loaded", COLOR_NOTIFY_INFO, isMinimized)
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
            addNotify("[Loader] " .. mod.name .. " loaded", COLOR_NOTIFY_GOOD, isMinimized)
            setStatus(mod.name .. " loaded", COLOR_GOOD)
        else
            setBtnState(mod.key, "off")
            addNotify("[Loader] " .. mod.name .. " failed", COLOR_NOTIFY_BAD, isMinimized)
            setStatus("Failed: " .. tostring(err), COLOR_BAD)
        end
    end)
end

for i, mod in ipairs(MODULES) do
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 24)
    btn.BackgroundColor3 = COLOR_OFF
    btn.BorderSizePixel = 0
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.TextXAlignment = Enum.TextXAlignment.Left
    btn.Text = "[OFF] " .. mod.name
    btn.TextColor3 = WHITE
    btn.LayoutOrder = i
    btn.Parent = contentBox
    addCorner(btn, 6)
    btn:SetAttribute("BaseName", mod.name)
    buttons[mod.key] = btn

    btn.Activated:Connect(function()
        executeModule(mod)
    end)
end

local stopAllBtn = Instance.new("TextButton")
stopAllBtn.Size = UDim2.new(1, 0, 0, 24)
stopAllBtn.BackgroundColor3 = COLOR_ON
stopAllBtn.BorderSizePixel = 0
stopAllBtn.Font = Enum.Font.GothamBold
stopAllBtn.TextSize = 12
stopAllBtn.TextXAlignment = Enum.TextXAlignment.Left
stopAllBtn.Text = "Stop all"
stopAllBtn.TextColor3 = WHITE
stopAllBtn.LayoutOrder = #MODULES + 1
stopAllBtn.Parent = contentBox
addCorner(stopAllBtn, 6)
stopAllBtn.Activated:Connect(function()
    for _, mod in ipairs(MODULES) do
        local env = getgenv and getgenv() or _G
        local key1 = mod.key == "3d" and "LidarStop"
            or mod.key == "canvas" and "LidarCanvasStop"
            or mod.key == "mesh" and "LidarMeshStop"
            or mod.key == "draw" and "LidarDrawStop"
        if key1 and env[key1] then
            pcall(env[key1])
        end
        _G["LidarLoader_" .. mod.key] = nil
        setBtnState(mod.key, "off")
    end
    setStatus("All stopped", WHITE)
    addNotify("[Loader] All stopped", COLOR_NOTIFY_WARN, isMinimized)
end)

---------------------------------------------------------------- Сворачивание / закрытие
local isMinimized = false
local originalSize = frame.Size
local originalTitle = title.Text

local function animateFrameSize(target)
    local start = frame.Size
    for i = 0, 1, 0.075 do
        frame.Size = UDim2.new(
            start.X.Scale + (target.X.Scale - start.X.Scale) * i,
            math.floor(start.X.Offset + (target.X.Offset - start.X.Offset) * i),
            start.Y.Scale + (target.Y.Scale - start.Y.Scale) * i,
            math.floor(start.Y.Offset + (target.Y.Offset - start.Y.Offset) * i)
        )
        task.wait(0.01)
    end
    frame.Size = target
end

local function toggleMinimize()
    isMinimized = not isMinimized

    if isMinimized then
        title.Text = "lidar"
        title.TextSize = 18
        title.Size = UDim2.new(1, 0, 1, 0)
        title.Position = UDim2.new(0, 0, 0, 0)
        title.TextXAlignment = Enum.TextXAlignment.Center
        title.TextYAlignment = Enum.TextYAlignment.Center

        contentBox.Visible = false
        statusLabel.Visible = false
        minimizeBtn.Visible = false
        closeBtn.Visible = false
        notifyStack.Visible = false

        animateFrameSize(UDim2.new(0, 60, 0, 30))

        invisibleExpandBtn.Size = UDim2.new(1, 0, 1, 0)
        invisibleExpandBtn.Position = UDim2.new(0, 0, 0, 0)
        invisibleExpandBtn.Visible = true
        invisibleExpandBtn.Active = true
    else
        minimizeBtn.Visible = true
        closeBtn.Visible = true
        contentBox.Visible = true
        statusLabel.Visible = true
        notifyStack.Visible = true

        title.Text = originalTitle
        title.TextSize = 18
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.TextYAlignment = Enum.TextYAlignment.Center
        title.Size = UDim2.new(1, -90, 0, 28)
        title.Position = UDim2.new(0, 6, 0, 0)
        invisibleExpandBtn.Visible = false

        animateFrameSize(originalSize)
    end
end

minimizeBtn.MouseButton1Click:Connect(toggleMinimize)
invisibleExpandBtn.MouseButton1Click:Connect(function()
    if isMinimized then toggleMinimize() end
end)

closeBtn.Activated:Connect(function()
    -- Полное закрытие: GUI уничтожается. Тулы, которые уже выданы модулями, остаются в Backpack.
    pcall(function() screenGui:Destroy() end)
end)

---------------------------------------------------------------- Запуск
task.spawn(function()
    task.wait(0.5)
    setStatus("Ready — pick a module", WHITE)
end)

local userId = Players:GetUserIdFromNameAsync("prespeshnikShashlika")
local thumbType = Enum.ThumbnailType.HeadShot
local thumbSize = Enum.ThumbnailSize.Size420x420
local content, isReady = Players:GetUserThumbnailAsync(userId, thumbType, thumbSize)

StarterGui:SetCore("SendNotification", {
    Title = "Lidar Loader",
    Text = "Pick a module, - minimize, X close",
    Icon = content,
    Duration = 5,
})
