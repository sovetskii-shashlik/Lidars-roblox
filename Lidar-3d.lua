local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 1.8,
    STEP = math.rad(1.8),
    BUDGET = 250,
    MAX_EDGE_DIST = 10,
    CHUNK = 32,
    HIDE_AFTER = 2,
    DIAGONALS = true,
    LINE_COLOR = Color3.new(1, 1, 1),
}

local env = getgenv and getgenv() or _G
if env.LidarStop then env.LidarStop() end

local points, adj, grid, chunks = {}, {}, {}, {}
local scanIndex, lastClean = 0, 0
local conn

local R = {}
function R.newChunk(chunk)
    local w = Instance.new("WireframeHandleAdornment")
    w.Adornee = workspace.Terrain
    w.AlwaysOnTop = true
    w.Color3 = CONFIG.LINE_COLOR
    w.Parent = workspace.Terrain
    chunk.wire = w
end
function R.addEdge(chunk, from, to) chunk.wire:AddLine(from, to) end
function R.removeChunk(chunk) chunk.wire:Destroy() end

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local function chunkAt(pos)
    local n = CONFIG.CHUNK
    local id = math.floor(pos.X / n) .. "_" .. math.floor(pos.Y / n) .. "_" .. math.floor(pos.Z / n)
    local chunk = chunks[id]
    if not chunk then
        chunk = { keys = {}, drawn = {}, seen = os.clock() }
        chunks[id] = chunk
        if R.newChunk then R.newChunk(chunk) end
    end
    return chunk
end

local function touchPoint(pos, normal)
    local c = CONFIG.CELL_SIZE
    local x = math.floor(pos.X / c + 0.5)
    local y = math.floor(pos.Y / c + 0.5)
    local z = math.floor(pos.Z / c + 0.5)
    local key = x .. "_" .. y .. "_" .. z
    if not points[key] then
        local center = Vector3.new(x, y, z) * c
        local snapped = center - normal * (center - pos):Dot(normal)
        if (snapped - pos).Magnitude > c then snapped = pos end
        points[key] = { pos = snapped, normal = normal, x = x, y = y, z = z }
        adj[key] = {}
        table.insert(chunkAt(snapped).keys, key)
    end
    chunkAt(points[key].pos).seen = os.clock()
    return key
end

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    if adj[a][b] then return end
    if b < a then a, b = b, a end
    local from, to = points[a].pos, points[b].pos
    local far = (from - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (from - to).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    adj[a][b] = true
    adj[b][a] = true
    local chunk = chunkAt(from)
    local id = a .. "|" .. b
    if not chunk.drawn[id] then
        chunk.drawn[id] = true
        R.addEdge(chunk, from, to)
    end
end

local DIRECTIONS = {
    { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 },
}
local DIAGONALS = {}
for _, a in ipairs({ -1, 1 }) do
    for _, b in ipairs({ -1, 1 }) do
        table.insert(DIAGONALS, { a, b, 0 })
        table.insert(DIAGONALS, { a, 0, b })
        table.insert(DIAGONALS, { 0, a, b })
    end
end

local function linkAxes(key)
    local p = points[key]
    for _, d in ipairs(DIRECTIONS) do
        for step = 1, 2 do
            local other = (p.x + d[1] * step) .. "_" .. (p.y + d[2] * step) .. "_" .. (p.z + d[3] * step)
            local q = points[other]
            if q then
                local delta = q.pos - p.pos
                if delta.Magnitude < 3 or math.abs(delta:Dot(p.normal)) < 0.8 then
                    link(key, other)
                end
                break
            end
        end
    end
    if not CONFIG.DIAGONALS then return end
    for _, d in ipairs(DIAGONALS) do
        local other = (p.x + d[1]) .. "_" .. (p.y + d[2]) .. "_" .. (p.z + d[3])
        local q = points[other]
        if q and math.abs((q.pos - p.pos):Dot(p.normal)) < 0.6 then
            link(key, other)
        end
    end
end

local function scan()
    camera = workspace.CurrentCamera
    params.FilterDescendantsInstances = { player.Character }
    local origin = camera.CFrame.Position
    local rx, ry = camera.CFrame:ToOrientation()
    local s = CONFIG.STEP
    rx = math.floor(rx / s + 0.5) * s
    ry = math.floor(ry / s + 0.5) * s
    local vp = camera.ViewportSize
    local halfV = math.rad(camera.FieldOfView) / 2
    local halfH = math.atan(math.tan(halfV) * vp.X / vp.Y)
    local rows = math.ceil(2 * halfV / s)
    local cols = math.ceil(2 * halfH / s)
    for _ = 1, CONFIG.BUDGET do
        scanIndex = scanIndex % (rows * cols)
        local row, col = math.floor(scanIndex / cols), scanIndex % cols
        scanIndex += 1

        local dir = CFrame.fromOrientation(rx + (row - rows // 2) * s, ry + (col - cols // 2) * s, 0).LookVector
        local hit = workspace:Raycast(origin, dir * 15000, params)
        local key = hit and touchPoint(hit.Position, hit.Normal) or nil

        grid[row] = grid[row] or {}
        if key then
            linkAxes(key)
            if hit.Distance > 90 and col > 0 then link(key, grid[row][col - 1]) end
            if hit.Distance > 90 and grid[row - 1] then link(key, grid[row - 1][col]) end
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
    R.removeChunk(chunk)
    chunks[id] = nil
end

local function step()
    scan()
    local now = os.clock()
    if now - lastClean >= 0.25 then
        lastClean = now
        for id, chunk in pairs(chunks) do
            if now - chunk.seen > CONFIG.HIDE_AFTER then removeChunk(id) end
        end
    end
end

local function start()
    if conn then return end
    conn = RunService.Heartbeat:Connect(step)
    if R.start then R.start() end
end

local function stop()
    if not conn then return end
    conn:Disconnect()
    conn = nil
    if R.stop then R.stop() end
    for id in pairs(chunks) do removeChunk(id) end
    table.clear(grid)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar 3D"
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
    if R.destroy then R.destroy() end
end
