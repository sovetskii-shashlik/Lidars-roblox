local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 1.8,
    STEP = math.rad(1.8),
    BUDGET = 250,
    MAX_EDGE_DIST = 10,
    DIAGONALS = true,
    STALE_TIME = 2,
    CLEANUP_INTERVAL = 0.0001,
    LINE_COLOR = Color3.fromRGB(0, 170, 140),
    WIDTH = 0.00025,
    CHUNK = 24,
    JOBS = 8,
}

local env = getgenv and getgenv() or _G
if env.LidarMeshStop then env.LidarMeshStop() end

local points, adj, grid = {}, {}, {}
local scanIndex, lastClean = 0, 0
local scanConn

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true


local function touchPoint(pos, normal)
    local c = CONFIG.CELL_SIZE
    local x = math.floor(pos.X / c + 0.5)
    local y = math.floor(pos.Y / c + 0.5)
    local z = math.floor(pos.Z / c + 0.5)
    local key = x .. "_" .. y .. "_" .. z
    local point = points[key]
    if not point then
        local center = Vector3.new(x, y, z) * c
        local snapped = center - normal * (center - pos):Dot(normal)
        if (snapped - pos).Magnitude > c then snapped = pos end
        point = { pos = snapped, normal = normal, x = x, y = y, z = z }
        points[key] = point
        adj[key] = {}
    end
    point.t = os.clock()
    return key
end

local chunks = {}
local run, jobs = 0, 0

local function draw(a, b)
    local from, to = points[a].pos, points[b].pos
    local n = CONFIG.CHUNK
    local mid = (from + to) / 2
    local id = math.floor(mid.X / n) .. "_" .. math.floor(mid.Y / n) .. "_" .. math.floor(mid.Z / n)
    local chunk = chunks[id]
    if not chunk then
        chunk = { edges = {} }
        chunks[id] = chunk
    end
    local edge = { from = from, to = to }
    function edge:Destroy()
        chunk.edges[self] = nil
        chunk.dirty = true
    end
    chunk.edges[edge] = true
    chunk.dirty = true
    return edge
end

local function removeMesh(chunk)
    if chunk.part then chunk.part:Destroy() chunk.part = nil end
    if chunk.mesh then chunk.mesh:Destroy() chunk.mesh = nil end
end

local function build(chunk)
    local eye = workspace.CurrentCamera.CFrame.Position
    local quads = {}
    local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
    for edge in pairs(chunk.edges) do
        local va, vb = edge.from - eye, edge.to - eye
        local la, lb = va.Magnitude, vb.Magnitude
        local side = (vb - va):Cross(va)
        if side.Magnitude > 1e-6 and #quads < 9900 then
            side = side.Unit * CONFIG.WIDTH
            local a = edge.from - va.Unit * (0.1 + la * 0.004)
            local b = edge.to - vb.Unit * (0.1 + lb * 0.004)
            local quad = { a - side * la, a + side * la, b + side * lb, b - side * lb }
            table.insert(quads, quad)
            for _, v in ipairs(quad) do
                low, high = low:Min(v), high:Max(v)
            end
        end
    end
    if #quads == 0 then return nil end

    local center = (low + high) / 2
    local service = game:GetService("AssetService")
    local newMesh = service:CreateEditableMesh()
    for _, q in ipairs(quads) do
        local v = {}
        for k = 1, 4 do v[k] = newMesh:AddVertex(q[k] - center) end
        newMesh:AddTriangle(v[1], v[2], v[3])
        newMesh:AddTriangle(v[1], v[3], v[4])
    end
    local newPart = service:CreateMeshPartAsync(Content.fromObject(newMesh))
    newPart.Anchored, newPart.CanCollide, newPart.CanQuery, newPart.CanTouch = true, false, false, false
    newPart.CastShadow, newPart.DoubleSided = false, true
    newPart.Material, newPart.Color = Enum.Material.Neon, CONFIG.LINE_COLOR
    newPart.Position = center
    return newPart, newMesh
end

local function update(id, chunk, myRun)
    chunk.dirty, chunk.busy = false, true
    jobs += 1
    local ok, newPart, newMesh = pcall(build, chunk)
    jobs -= 1
    chunk.busy = false
    if not ok then
        warn("Lidar Mesh:", newPart)
        chunk.dirty = true
        return
    end
    if myRun ~= run then
        if newPart then newPart:Destroy() newMesh:Destroy() end
        return
    end
    if newPart then newPart.Parent = workspace end
    removeMesh(chunk)
    chunk.part, chunk.mesh = newPart, newMesh
    if not next(chunk.edges) then
        removeMesh(chunk)
        chunks[id] = nil
    end
end

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    if adj[a][b] then return end
    local from, to = points[a].pos, points[b].pos
    local far = (from - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (from - to).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    local object = draw(a, b)
    adj[a][b] = object
    adj[b][a] = object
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

local function removePoint(key)
    for n, object in pairs(adj[key]) do
        if typeof(object) ~= "boolean" then object:Destroy() end
        if adj[n] then adj[n][key] = nil end
    end
    local att = points[key].att
    if att then att:Destroy() end
    adj[key], points[key] = nil, nil
end

local function cleanup()
    local now = os.clock()
    local cam = workspace.CurrentCamera
    local vp = cam.ViewportSize
    for key, data in pairs(points) do
        local p = cam:WorldToViewportPoint(data.pos)
        local outside = p.Z <= 0 or p.X < 0 or p.X > vp.X or p.Y < 0 or p.Y > vp.Y
        if outside or now - data.t > CONFIG.STALE_TIME then
            removePoint(key)
        end
    end
end

local function scanTick()
    camera = workspace.CurrentCamera
    params.FilterDescendantsInstances = { player.Character }
    local origin = camera.CFrame.Position
    local rx, ry = camera.CFrame:ToOrientation()
    local angle = CONFIG.STEP
    rx = math.floor(rx / angle + 0.5) * angle
    ry = math.floor(ry / angle + 0.5) * angle
    local vp = camera.ViewportSize
    local halfV = math.rad(camera.FieldOfView) / 2
    local halfH = math.atan(math.tan(halfV) * vp.X / vp.Y)
    local rows = math.ceil(2 * halfV / angle)
    local cols = math.ceil(2 * halfH / angle)
    for _ = 1, CONFIG.BUDGET do
        scanIndex = scanIndex % (rows * cols)
        local row, col = math.floor(scanIndex / cols), scanIndex % cols
        scanIndex += 1

        local dir = CFrame.fromOrientation(rx + (row - rows // 2) * angle, ry + (col - cols // 2) * angle, 0).LookVector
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

    if os.clock() - lastClean >= CONFIG.CLEANUP_INTERVAL then
        lastClean = os.clock()
        cleanup()
    end
end

local function start()
    if scanConn then return end
    scanConn = RunService.Heartbeat:Connect(scanTick)
    run += 1
    local myRun = run
    task.spawn(function()
        while myRun == run do
            for id, chunk in pairs(chunks) do
                if jobs >= CONFIG.JOBS then break end
                if chunk.dirty and not chunk.busy then
                    task.spawn(update, id, chunk, myRun)
                end
            end
            task.wait()
        end
    end)
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    run += 1
    for _, chunk in pairs(chunks) do removeMesh(chunk) end
    table.clear(chunks)
    for key in pairs(points) do removePoint(key) end
    table.clear(grid)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Mesh"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarMeshStop = function()
    stop()
    respawn:Disconnect()
    tool:Destroy()
end
