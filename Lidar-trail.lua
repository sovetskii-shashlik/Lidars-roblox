--// Lidar Trail: линии из Trail (экспериментально)
local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 3.5,
    NEAR_DIST = 4.5,          -- все точки ближе этого соединяются
    HALF_FOV = math.rad(35),
    STEP = math.rad(2.2),
    BUDGET = 120,             -- лучей за тик
    MAX_DISTANCE = 15000,     -- максимум рэйкаста в Roblox
    MAX_EDGE_DIST = 10,
    STALE_TIME = 1.5,
    CLEANUP_INTERVAL = 0.1,
    WIDTH = 0.0025,           -- толщина луча, растёт с расстоянием
    NEAR_DIST = 3.5,          -- все точки ближе этого соединяются
    MAX_BEAMS = 2000,         -- больше объектов телефону тяжело
    NEAR_COLOR = Color3.fromRGB(255, 60, 60),
    FAR_COLOR = Color3.fromRGB(60, 140, 255),
    FAR_DIST = 100,           -- с этого расстояния луч полностью "дальнего" цвета
    LINE_THICKNESS = 1,
    SHIFT = Vector2.new(0, 0), -- добавка к авто-сдвигу
}

local env = getgenv and getgenv() or _G
if env.LidarTrailStop then env.LidarTrailStop() end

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

local beamCount = 0

-- одна точка крепления на точку, общая для всех её лучей
local function attachmentOf(data)
    if not data.att then
        local att = Instance.new("Attachment")
        att.Position = data.pos -- Terrain стоит в нуле, так что это мировые координаты
        att.Parent = workspace.Terrain
        data.att = att
    end
    return data.att
end

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    -- вдали точки расходятся шире, поэтому порог растёт с расстоянием
    local far = (points[a].pos - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (points[a].pos - points[b].pos).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    if adj[a][b] then return end
    if beamCount >= CONFIG.MAX_BEAMS then return end

    local dist = (points[a].pos - camera.CFrame.Position).Magnitude
    local from, to = points[a].pos, points[b].pos
    local width = math.clamp(dist * CONFIG.WIDTH, 0.04, 0.8)
    local length = (to - from).Magnitude + width -- внахлёст, чтобы на стыках не было щелей
    local color = CONFIG.NEAR_COLOR:Lerp(CONFIG.FAR_COLOR, math.min(dist / CONFIG.FAR_DIST, 1))
    local middle = CFrame.lookAt((from + to) / 2, to)
    -- след появляется, когда пара креплений "переезжает" из первой точки во вторую
    local half = Vector3.new(0, width / 2, 0)
    local top, bottom = Instance.new("Attachment"), Instance.new("Attachment")
    top.Position, bottom.Position = from + half, from - half
    top.Parent, bottom.Parent = workspace.Terrain, workspace.Terrain
    local trail = Instance.new("Trail")
    trail.Attachment0, trail.Attachment1 = top, bottom
    trail.Color = ColorSequence.new(color)
    trail.Transparency = NumberSequence.new(0)
    trail.LightEmission, trail.FaceCamera = 1, true
    trail.Lifetime, trail.MinLength = 20, 0.01
    trail.Parent = workspace.Terrain
    task.spawn(function()
        RunService.RenderStepped:Wait()
        RunService.RenderStepped:Wait()
        if trail.Parent then
            top.Position, bottom.Position = to + half, to - half
        end
    end)
    local beam = {
        Destroy = function()
            trail:Destroy()
            top:Destroy()
            bottom:Destroy()
        end,
    }

    adj[a][b] = beam
    adj[b][a] = beam
    beamCount += 1
end

-- как в 3D: новая точка соединяется со всеми соседними
local function linkNear(key)
    local p = points[key]
    if p.near then return end
    p.near = true
    local c = CONFIG.CELL_SIZE
    local x = math.floor(p.pos.X / c + 0.5)
    local y = math.floor(p.pos.Y / c + 0.5)
    local z = math.floor(p.pos.Z / c + 0.5)
    local r = math.ceil(CONFIG.NEAR_DIST / c)
    for dx = -r, r do
        for dy = -r, r do
            for dz = -r, r do
                local other = (x + dx) .. "_" .. (y + dy) .. "_" .. (z + dz)
                local q = points[other]
                if q and (q.pos - p.pos).Magnitude <= CONFIG.NEAR_DIST then
                    link(key, other)
                end
            end
        end
    end
end

local function cleanup()
    local now = os.clock()
    local camera = workspace.CurrentCamera
    local vp = camera.ViewportSize
    for key, data in pairs(points) do
        local p = camera:WorldToViewportPoint(data.pos)
        local outside = p.Z <= 0 or p.X < 0 or p.X > vp.X or p.Y < 0 or p.Y > vp.Y
        if outside or now - data.t > CONFIG.STALE_TIME then
            for n, beam in pairs(adj[key]) do
                beam:Destroy()
                beamCount -= 1
                if adj[n] then adj[n][key] = nil end
            end
            if data.att then data.att:Destroy() end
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
            linkNear(key)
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

local function start()
    if scanConn then return end
    scanConn = RunService.Heartbeat:Connect(scanTick)
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    for _, data in pairs(points) do
        -- вместе с точкой крепления убираем и её лучи
        if data.att then data.att:Destroy() end
    end
    for _, list in pairs(adj) do
        for _, beam in pairs(list) do beam:Destroy() end
    end
    beamCount = 0
    table.clear(points)
    table.clear(adj)
    table.clear(grid)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Trail"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarTrailStop = function()
    stop()
    respawn:Disconnect()
    tool:Destroy()
end
