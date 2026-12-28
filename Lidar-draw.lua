--// Lidar Draw: первичная система скана и отрисовки + авто-сдвиг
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
    LINE_THICKNESS = 1,
    SHIFT = Vector2.new(0, 0), -- добавка к авто-сдвигу
}

local env = getgenv and getgenv() or _G
if env.LidarDrawStop then env.LidarDrawStop() end

-- догадка: Drawing сдвинут вниз на верхнюю панель и влево на вырез экрана
local function autoShift()
    local inset = game:GetService("GuiService"):GetGuiInset()
    local left = 0
    pcall(function()
        local function probe(mode)
            local gui = Instance.new("ScreenGui")
            gui.ScreenInsets = mode
            local frame = Instance.new("Frame")
            frame.Size, frame.BackgroundTransparency = UDim2.fromScale(1, 1), 1
            frame.Parent = gui
            gui.Parent = player:WaitForChild("PlayerGui")
            return gui, frame
        end
        local g1, full = probe(Enum.ScreenInsets.None)
        local g2, safe = probe(Enum.ScreenInsets.DeviceSafeInsets)
        task.wait(0.2)
        left = safe.AbsolutePosition.X - full.AbsolutePosition.X
        g1:Destroy()
        g2:Destroy()
    end)
    return Vector2.new(left, -inset.Y)
end

-- замер: если Drawing сделан из GUI-объектов, находим пробные линии и читаем их место
local function measure()
    local roots = { player:WaitForChild("PlayerGui") }
    pcall(function() table.insert(roots, game:GetService("CoreGui")) end)
    pcall(function() table.insert(roots, gethui()) end)

    local ref = Instance.new("ScreenGui")
    ref.IgnoreGuiInset = true
    pcall(function() ref.ScreenInsets = Enum.ScreenInsets.None end)
    local origin = Instance.new("Frame")
    origin.BackgroundTransparency, origin.Size = 1, UDim2.fromScale(1, 1)
    origin.Parent = ref
    ref.Parent = roots[1]

    local vp = workspace.CurrentCamera.ViewportSize
    local LENGTH = 200

    local function probe(at)
        local added, conns = {}, {}
        for _, root in ipairs(roots) do
            pcall(function()
                table.insert(conns, root.DescendantAdded:Connect(function(obj)
                    table.insert(added, obj)
                end))
            end)
        end
        local line = Drawing.new("Line")
        line.Thickness, line.Color = 2, Color3.new(1, 0, 0)
        line.From = at - Vector2.new(LENGTH / 2, 0)
        line.To = at + Vector2.new(LENGTH / 2, 0)
        line.Visible = true
        task.wait(0.2)

        local result, size
        for _, obj in ipairs(added) do
            pcall(function()
                local s = obj.AbsoluteSize
                -- похоже на нашу линию: длинная и тонкая
                if obj:IsA("GuiObject") and s.X > LENGTH * 0.3 and s.X < LENGTH * 3 and s.Y < 10 then
                    result = obj.AbsolutePosition + s / 2 - origin.AbsolutePosition
                    size = s.X / LENGTH
                end
            end)
        end
        for _, c in ipairs(conns) do c:Disconnect() end
        line:Remove()
        return result, size
    end

    local a, b = vp * 0.25, vp * 0.75
    local seenA, kA = probe(a)
    local seenB, kB = probe(b)
    ref:Destroy()
    if not (seenA and seenB) then return nil end

    local scale = Vector2.new((seenB.X - seenA.X) / (b.X - a.X), (seenB.Y - seenA.Y) / (b.Y - a.Y))
    -- проверка на здравый смысл: масштаб по позициям и по длине должен сходиться
    if scale.X < 0.3 or scale.Y < 0.3 or math.abs(scale.X - (kA + kB) / 2) > 0.2 then return nil end
    return scale, seenA - a * scale
end

local ok, scale, offset = pcall(measure)
if ok and scale then
    print("Lidar Draw: замер удался, scale:", scale, "offset:", offset)
else
    scale, offset = Vector2.new(1, 1), -autoShift()
    print("Lidar Draw: замер не вышел, беру отступы экрана, offset:", offset)
end

local function fix(x, y)
    return (Vector2.new(x, y) - offset) / scale + CONFIG.SHIFT
end

local points, adj, grid, pool = {}, {}, {}, {}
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
    local vp, used = camera.ViewportSize, 0
    for key in pairs(points) do
        for n in pairs(adj[key]) do
            if key < n and points[n] then
                local a = project(key)
                local b = project(n)
                if a.Z > 0 and b.Z > 0
                    and ((a.X >= 0 and a.X <= vp.X and a.Y >= 0 and a.Y <= vp.Y)
                    or (b.X >= 0 and b.X <= vp.X and b.Y >= 0 and b.Y <= vp.Y)) then
                    used += 1
                    local line = pool[used]
                    if not line then
                        line = Drawing.new("Line")
                        line.Color = CONFIG.LINE_COLOR
                        line.Thickness = CONFIG.LINE_THICKNESS
                        pool[used] = line
                    end
                    line.From = fix(a.X, a.Y)
                    line.To = fix(b.X, b.Y)
                    line.Visible = true
                end
            end
        end
    end
    for i = used + 1, #pool do
        pool[i].Visible = false
    end
end

local function start()
    if scanConn then return end
    scanConn = RunService.Heartbeat:Connect(scanTick)
    RunService:BindToRenderStep("LidarDrawRender", Enum.RenderPriority.Camera.Value + 1, render)
    renderConn = true
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    if renderConn then RunService:UnbindFromRenderStep("LidarDrawRender") renderConn = nil end
    for _, line in ipairs(pool) do
        line.Visible = false
    end
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Draw"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarDrawStop = function()
    stop()
    respawn:Disconnect()
    for _, line in ipairs(pool) do line:Remove() end
    tool:Destroy()
end
