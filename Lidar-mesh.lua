local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 2,
    NEAR_DIST = 4,
    HALF_FOV = math.rad(55),
    STEP = math.rad(1.5),
    BUDGET = 225,
    MAX_DISTANCE = 15000,
    MAX_EDGE_DIST = 10,
    STALE_TIME = 2,
    CLEANUP_INTERVAL = 0.0001,
    LINE_COLOR = Color3.fromRGB(0, 170, 140),
    WIDTH = 0.00025,
    REBUILD = 0.00001,
    LINE_THICKNESS = 1,
    SHIFT = Vector2.new(0, 0),
}

local env = getgenv and getgenv() or _G
if env.LidarMeshStop then env.LidarMeshStop() end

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
    local far = (points[a].pos - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (points[a].pos - points[b].pos).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    if adj[a][b] then return end
    adj[a][b] = true
    adj[b][a] = true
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

local function cleanup()
    local now = os.clock()
    local camera = workspace.CurrentCamera
    local vp = camera.ViewportSize
    for key, data in pairs(points) do
        local p = camera:WorldToViewportPoint(data.pos)
        local outside = p.Z <= 0 or p.X < 0 or p.X > vp.X or p.Y < 0 or p.Y > vp.Y
        if outside or now - data.t > CONFIG.STALE_TIME then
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

local part, mesh
local run = 0

local function removeMesh()
    if part then part:Destroy() part = nil end
    if mesh then mesh:Destroy() mesh = nil end
end

local function build()
    local eye = workspace.CurrentCamera.CFrame.Position
    local quads = {}
    local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
    for key, data in pairs(points) do
        for n in pairs(adj[key]) do
            local other = points[n]
            if other and key < n and #quads < 9900 then
                local va, vb = data.pos - eye, other.pos - eye
                local la, lb = va.Magnitude, vb.Magnitude
                local side = (vb - va):Cross(va)
                if la < 1000 and lb < 1000 and side.Magnitude > 1e-6 then
                    side = side.Unit * CONFIG.WIDTH
                    local a = data.pos - va.Unit * (0.1 + la * 0.004)
                    local b = other.pos - vb.Unit * (0.1 + lb * 0.004)
                    local quad = { a - side * la, a + side * la, b + side * lb, b - side * lb }
                    table.insert(quads, quad)
                    for _, v in ipairs(quad) do
                        low, high = low:Min(v), high:Max(v)
                    end
                end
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

local function start()
    if scanConn then return end
    scanConn = RunService.Heartbeat:Connect(scanTick)
    run += 1
    local id = run
    task.spawn(function()
        while id == run do
            local ok, newPart, newMesh = pcall(build)
            if not ok then
                warn("Lidar Mesh:", newPart)
                break
            end
            if id ~= run then
                if newPart then newPart:Destroy() newMesh:Destroy() end
                break
            end
            if newPart then newPart.Parent = workspace end
            removeMesh()
            part, mesh = newPart, newMesh
            task.wait(CONFIG.REBUILD)
        end
    end)
end

local function stop()
    run += 1
    if scanConn then scanConn:Disconnect() scanConn = nil end
    removeMesh()
    table.clear(points)
    table.clear(adj)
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