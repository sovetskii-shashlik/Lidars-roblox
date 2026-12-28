--// Lidar: линии прямо в мире, без Drawing API
local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 2,
    STEP = math.rad(1.6),
    BUDGET = 250,         -- лучей за кадр
    MAX_EDGE_DIST = 10,   -- вдали этот порог растёт сам
    NEAR_DIST = 3.5,      -- все точки ближе этого соединяются между собой
    CHUNK = 32,           -- размер участка мира со своим слоем линий
    HIDE_AFTER = 1.5,     -- участок не видно столько секунд: убираем
    LINE_COLOR = Color3.new(1, 1, 1),
}

local env = getgenv and getgenv() or _G
if env.LidarStop then env.LidarStop() end

local points, adj, grid = {}, {}, {}
local scanIndex, lastClean = 0, 0
local conn

-- линии только дописываются; Clear не вызывается, поэтому мигать нечему
local chunks = {}

local function chunkAt(pos)
    local n = CONFIG.CHUNK
    local x, y, z = math.floor(pos.X / n), math.floor(pos.Y / n), math.floor(pos.Z / n)
    local id = x .. "_" .. y .. "_" .. z
    local chunk = chunks[id]
    if not chunk then
        local w = Instance.new("WireframeHandleAdornment")
        w.Adornee = workspace.Terrain
        w.AlwaysOnTop = true
        w.Color3 = CONFIG.LINE_COLOR
        w.Parent = workspace.Terrain
        chunk = { wire = w, keys = {}, seen = os.clock() }
        chunks[id] = chunk
    end
    return chunk
end

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local function touchPoint(pos)
    local c = CONFIG.CELL_SIZE
    local key = math.floor(pos.X / c + 0.5) .. "_"
        .. math.floor(pos.Y / c + 0.5) .. "_"
        .. math.floor(pos.Z / c + 0.5)
    if not points[key] then
        points[key] = { pos = pos }
        adj[key] = {}
        table.insert(chunkAt(pos).keys, key)
    end
    chunkAt(points[key].pos).seen = os.clock()
    return key
end

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    if adj[a][b] then return end
    local from, to = points[a].pos, points[b].pos
    local far = (from - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (from - to).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    adj[a][b] = true
    adj[b][a] = true
    local chunk = chunkAt(from)
    chunk.wire:AddLine(from, to)
end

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

local function scan()
    camera = workspace.CurrentCamera
    params.FilterDescendantsInstances = { player.Character }
    local origin = camera.CFrame.Position
    local rx, ry = camera.CFrame:ToOrientation()
    local step_ = CONFIG.STEP
    rx = math.floor(rx / step_ + 0.5) * step_
    ry = math.floor(ry / step_ + 0.5) * step_
    local vp = camera.ViewportSize
    local halfV = math.rad(camera.FieldOfView) / 2
    local halfH = math.atan(math.tan(halfV) * vp.X / vp.Y)
    local rows = math.ceil(2 * halfV / step_)
    local cols = math.ceil(2 * halfH / step_)
    for _ = 1, CONFIG.BUDGET do
        scanIndex = scanIndex % (rows * cols)
        local row, col = math.floor(scanIndex / cols), scanIndex % cols
        scanIndex += 1

        local dir = CFrame.fromOrientation(rx + (row - rows // 2) * step_, ry + (col - cols // 2) * step_, 0).LookVector
        local hit = workspace:Raycast(origin, dir * 15000, params)
        local key = hit and touchPoint(hit.Position) or nil

        grid[row] = grid[row] or {}
        if key then
            linkNear(key)
            if col > 0 then link(key, grid[row][col - 1]) end
            if grid[row - 1] then link(key, grid[row - 1][col]) end
        end
        grid[row][col] = key
    end
end

local function removeChunk(id)
    local chunk = chunks[id]
    for _, key in ipairs(chunk.keys) do
        for n in pairs(adj[key]) do
            if adj[n] then adj[n][key] = nil end
        end
        adj[key], points[key] = nil, nil
    end
    chunk.wire:Destroy()
    chunks[id] = nil
end

local function cleanup()
    local now = os.clock()
    for id, chunk in pairs(chunks) do
        if now - chunk.seen > CONFIG.HIDE_AFTER then removeChunk(id) end
    end
end

local function step()
    scan()
    local now = os.clock()
    if now - lastClean >= 0.25 then lastClean = now cleanup() end
end

local function start()
    if not conn then conn = RunService.Heartbeat:Connect(step) end
end

local function stop()
    if conn then conn:Disconnect() conn = nil end
    for id in pairs(chunks) do removeChunk(id) end
    table.clear(grid)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarStop = function()
    stop()
    respawn:Disconnect()
    tool:Destroy()
end
