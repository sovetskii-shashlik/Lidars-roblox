--// Lidar Canvas: тот же скан, линии рисуются в одну картинку (EditableImage)
local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 3,
    HALF_FOV = math.rad(35),
    STEP = math.rad(2.2),
    BUDGET = 100,             -- лучей за тик
    MAX_DISTANCE = 15000,     -- максимум рэйкаста в Roblox
    MAX_EDGE_DIST = 10,
    STALE_TIME = 4,
    CLEANUP_INTERVAL = 1,
    LINE_COLOR = Color3.new(1, 1, 1),
    RESOLUTION = 1.6,         -- чёткость холста: меньше значение, меньше лагов
}

local env = getgenv and getgenv() or _G
if env.LidarCanvasStop then env.LidarCanvasStop() end

local points, adj, grid = {}, {}, {}
local size = math.floor((2 * CONFIG.HALF_FOV) / CONFIG.STEP)
local scanIndex, lastClean = 0, 0
local scanConn, renderConn

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local function touchPoint(pos)
    local c = CONFIG.CELL_SIZE
    local key = math.floor(pos.X / c + 0.5) .. "_"
        .. math.floor(pos.Y / c + 0.5) .. "_"
        .. math.floor(pos.Z / c + 0.5)
    if points[key] then
        points[key].t = os.clock()
    else
        points[key] = { pos = pos, t = os.clock() }
        adj[key] = {}
    end
    return key
end

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    -- вдали точки расходятся шире, поэтому порог растёт с расстоянием
    local far = (points[a].pos - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (points[a].pos - points[b].pos).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    adj[a][b] = true
    adj[b][a] = true
end

local function cleanup()
    local now = os.clock()
    for key, data in pairs(points) do
        if now - data.t > CONFIG.STALE_TIME then
            for n in pairs(adj[key]) do
                if adj[n] then adj[n][key] = nil end
            end
            adj[key], points[key] = nil, nil
        end
    end
end

local function scanTick()
    camera = workspace.CurrentCamera
    params.FilterDescendantsInstances = { player.Character }
    local base = camera.CFrame
    for _ = 1, CONFIG.BUDGET do
        local row, col = math.floor(scanIndex / size), scanIndex % size
        scanIndex = (scanIndex + 1) % (size * size)

        local rot = CFrame.Angles((row - size / 2) * CONFIG.STEP, (col - size / 2) * CONFIG.STEP, 0)
        local hit = workspace:Raycast(base.Position, (base * rot).LookVector * CONFIG.MAX_DISTANCE, params)
        local key = hit and touchPoint(hit.Position) or nil

        grid[row] = grid[row] or {}
        if key then
            if col > 0 then link(key, grid[row][col - 1]) end
            if grid[row - 1] then link(key, grid[row - 1][col]) end
        end
        grid[row][col] = key
    end

    if os.clock() - lastClean >= CONFIG.CLEANUP_INTERVAL then
        lastClean = os.clock()
        cleanup()
    end
end

local gui = Instance.new("ScreenGui")
gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.Enabled = true, false, false
pcall(function() gui.ScreenInsets = Enum.ScreenInsets.None end)
gui.Parent = player:WaitForChild("PlayerGui")

-- одна картинка не больше 1024 пикселей, поэтому экран собирается из плиток
local tiles, lastVp = {}, nil

local function removeTiles()
    for _, t in ipairs(tiles) do
        t.label:Destroy()
        t.image:Destroy()
    end
    table.clear(tiles)
    lastVp = nil
end

local function ensureTiles(vp)
    if vp == lastVp then return true end
    removeTiles()
    local w, h = vp.X * CONFIG.RESOLUTION, vp.Y * CONFIG.RESOLUTION
    local nx, ny = math.ceil(w / 1024), math.ceil(h / 1024)
    local tw, th = math.floor(w / nx), math.floor(h / ny)
    for ix = 0, nx - 1 do
        for iy = 0, ny - 1 do
            local image = game:GetService("AssetService"):CreateEditableImage({ Size = Vector2.new(tw, th) })
            if not image then
                removeTiles()
                warn("Lidar Canvas: не хватило памяти, уменьши RESOLUTION")
                return false
            end
            local label = Instance.new("ImageLabel")
            label.BackgroundTransparency = 1
            label.Size = UDim2.fromScale(1 / nx, 1 / ny)
            label.Position = UDim2.fromScale(ix / nx, iy / ny)
            label.ImageContent = Content.fromObject(image)
            label.Parent = gui
            table.insert(tiles, { image = image, label = label, x = ix * tw, y = iy * th, w = tw, h = th })
        end
    end
    lastVp = vp
    return true
end

-- обрезает отрезок по краям холста (алгоритм Лианга-Барски)
local function clip(x1, y1, x2, y2, maxX, maxY)
    local dx, dy = x2 - x1, y2 - y1
    local t0, t1 = 0, 1
    local p = { -dx, dx, -dy, dy }
    local q = { x1, maxX - x1, y1, maxY - y1 }
    for i = 1, 4 do
        if p[i] == 0 then
            if q[i] < 0 then return nil end
        else
            local t = q[i] / p[i]
            if p[i] < 0 then t0 = math.max(t0, t) else t1 = math.min(t1, t) end
            if t0 > t1 then return nil end
        end
    end
    local function point(t)
        return Vector2.new(math.clamp(x1 + t * dx, 0, maxX), math.clamp(y1 + t * dy, 0, maxY))
    end
    return point(t0), point(t1)
end

local function render()
    local cache = {}
    local function project(key)
        local p = cache[key]
        if not p then
            p = workspace.CurrentCamera:WorldToViewportPoint(points[key].pos)
            cache[key] = p
        end
        return p
    end
    camera = workspace.CurrentCamera
    local vp = camera.ViewportSize
    if not ensureTiles(vp) then return end
    local scale = CONFIG.RESOLUTION
    -- прозрачный прямоугольник в режиме Overwrite стирает прошлый кадр
    for _, t in ipairs(tiles) do
        t.image:DrawRectangle(Vector2.zero, t.image.Size, Color3.new(), 1, Enum.ImageCombineType.Overwrite)
    end
    for key in pairs(points) do
        for n in pairs(adj[key]) do
            if key < n and points[n] then
                local a = project(key)
                local b = project(n)
                if a.Z > 0 and b.Z > 0 then
                    local x1, y1, x2, y2 = a.X * scale, a.Y * scale, b.X * scale, b.Y * scale
                    for _, t in ipairs(tiles) do
                        local from, to = clip(x1 - t.x, y1 - t.y, x2 - t.x, y2 - t.y, t.w - 1, t.h - 1)
                        if from then
                            t.image:DrawLine(from, to, CONFIG.LINE_COLOR, 0, Enum.ImageCombineType.Overwrite)
                        end
                    end
                end
            end
        end
    end
end

local function start()
    if scanConn then return end
    gui.Enabled = true
    scanConn = RunService.Heartbeat:Connect(scanTick)
    renderConn = RunService.RenderStepped:Connect(render)
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    if renderConn then renderConn:Disconnect() renderConn = nil end
    gui.Enabled = false
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Canvas"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarCanvasStop = function()
    stop()
    respawn:Disconnect()
    removeTiles()
    gui:Destroy()
    tool:Destroy()
end
